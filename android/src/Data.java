package io.github.dexsium.novavpn;

import android.content.Context;
import android.security.keystore.*;
import android.util.AtomicFile;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.security.*;
import java.util.*;
import java.util.concurrent.*;
import javax.crypto.*;
import javax.crypto.spec.GCMParameterSpec;
import org.json.*;

final class Data {
    static final ExecutorService work=Executors.newFixedThreadPool(6);
    static final ExecutorService disk=Executors.newSingleThreadExecutor();
    static final String KEY="nova.private.v1";
    static volatile JSONObject prefs;
    static volatile boolean failed;
    private static AtomicFile file;
    private static SecretKey secret;
    static JSONObject obj(Object... pairs) {
        JSONObject o=new JSONObject();
        for(int i=0;i<pairs.length;i+=2) put(o,(String)pairs[i],pairs[i+1]);
        return o;
    }
    static void put(JSONObject o,String k,Object v) {
        try {o.put(k,v);} catch(JSONException e){ throw new IllegalArgumentException("Invalid field"); }
    }
    static String id(){return UUID.randomUUID().toString().toUpperCase(Locale.ROOT);}
    static String txt(byte[] v){return new String(v,StandardCharsets.UTF_8);}
    static byte[] bytes(Object v){return v.toString().getBytes(StandardCharsets.UTF_8);}
    static byte[] read(InputStream is,int limit)throws IOException{
        if(is==null)throw new IOException();
        try(InputStream in=is; ByteArrayOutputStream out=new ByteArrayOutputStream()){
            byte[] buf=new byte[16384];int n;
            while((n=in.read(buf))!=-1) {
                if(n+out.size()>limit)throw new IOException("size");
                out.write(buf,0,n);
            }
            return out.toByteArray();
        }
    }
    static synchronized void init(Context c){
        if(prefs!=null)return;
        try {
            file=new AtomicFile(new File(c.getNoBackupFilesDir(),"settings.bin"));
            KeyStore store=KeyStore.getInstance("AndroidKeyStore");
            store.load(null);
            if(!store.containsAlias(KEY)){
                KeyGenerator gen=KeyGenerator.getInstance("AES","AndroidKeyStore");
                gen.init(new KeyGenParameterSpec.Builder(KEY,KeyProperties.PURPOSE_ENCRYPT|KeyProperties.PURPOSE_DECRYPT)
                    .setKeySize(256).setBlockModes("GCM").setEncryptionPaddings("NoPadding").build());
                gen.generateKey();
            }
            secret=(SecretKey)store.getKey(KEY,null);
            JSONObject root;
            if(file.getBaseFile().exists()){
                byte[] raw=file.readFully();
                Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");
                cipher.init(Cipher.DECRYPT_MODE,secret,new GCMParameterSpec(128,raw,0,12));
                root=new JSONObject(txt(cipher.doFinal(raw,12,raw.length-12)));
            } else {
                byte[] seed=new byte[32];new SecureRandom().nextBytes(seed);
                JSONObject rules=new JSONObject(txt(read(c.getAssets().open("routes.json"),2097152)));
                root=obj("seed",Base64.getEncoder().encodeToString(seed),"subs",new JSONArray(),
                    "stars",new JSONObject(),"hwid",new JSONObject(),"rules",rules,
                    "ping",obj("Method","GET","Mode","Default","URL","https://www.gstatic.com/generate_204","Timeout",7,"DisableMux",true));
            }
            prefs=root;
            save();
        }catch(Exception e){failed=true;prefs=obj();}
    }
    static synchronized void save(){
        if(failed)return;
        byte[] raw=bytes(prefs);
        disk.execute(()->{
            FileOutputStream out=null;
            try {
                Cipher c=Cipher.getInstance("AES/GCM/NoPadding");
                c.init(Cipher.ENCRYPT_MODE,secret);
                byte[] encrypted=c.doFinal(raw);
                out=file.startWrite();
                out.write(c.getIV());out.write(encrypted);file.finishWrite(out);
            }catch(Exception e){if(out!=null)file.failWrite(out);failed=true;}
        });
    }
    static synchronized void set(String key,Object value){put(prefs,key,value);save();}
    static synchronized String hwid(String authority){
        JSONObject ids=prefs.optJSONObject("hwid");
        if(ids==null){ids=obj();put(prefs,"hwid",ids);}
        if(!ids.has(authority)){put(ids,authority,id());save();}
        return ids.optString(authority);
    }
    static JSONObject copy(JSONObject o){
        try{return new JSONObject(o.toString());}catch(Exception e){throw new IllegalArgumentException();}
    }
    static List<JSONObject> items(JSONArray a){
        List<JSONObject> out=new ArrayList<>();
        if(a!=null)for(int i=0;i<a.length();i++)if(a.optJSONObject(i)!=null)out.add(a.optJSONObject(i));
        return out;
    }
    static JSONObject selected(){
        String sel=prefs.optString("selected");
        JSONObject tg=prefs.optJSONObject("telegram");
        if(tg!=null && sel.equals("telegram"))return tg;
        for(JSONObject sub:items(prefs.optJSONArray("subs")))
            for(JSONObject n:items(sub.optJSONArray("nodes")))if(sel.equals(n.optString("id")))return n;
        return null;
    }
    static void log(String text){Journal.record(text.startsWith("Серверов в подписке")?"subscription":"event",text,text.contains("не удалось")?"failed":"info",null,0,null);}
    static String history(){return Journal.report(Journal.snapshot(),false);}
    static JSONObject config(JSONObject node,boolean ping)throws Exception{
        JSONObject source=copy(node.getJSONObject("profile"));
        if(source.has("outbounds") && (ping||prefs.getJSONObject("rules").optBoolean("enabled")||!node.optBoolean("providerRules",true))){
            source.remove("routing");source.remove("dns");
            put(source,"outbounds",new JSONArray().put(source.getJSONArray("outbounds").get(0)));
        }else if(source.has("outbounds")&&source.has("dns")){
            // The packet engine sends Android's virtual resolver requests to this
            // handler, just as on iOS. Keeping DNS without its handler blackholes
            // every name lookup while the interface itself still looks connected.
            JSONArray outputs=source.getJSONArray("outbounds");
            for(JSONObject output:items(outputs))if("nova-profile-dns".equals(output.optString("tag")))throw new IllegalArgumentException("reserved DNS tag");
            outputs.put(obj("protocol","dns","tag","nova-profile-dns","settings",obj("nonIPQuery","reject")));
        }
        return source;
    }
}
