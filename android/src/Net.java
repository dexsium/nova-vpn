package io.github.dexsium.novavpn;

import android.content.Context;
import android.net.Network;
import android.os.Build;
import android.os.SystemClock;
import java.util.*;
import java.util.concurrent.*;
import java.net.*;
import java.io.*;
import java.util.regex.*;
import javax.net.ssl.HttpsURLConnection;
import org.json.*;
import engine.*;
import control.*;
import static io.github.dexsium.novavpn.Data.*;

final class Net {
    static String home,directory,version;
    static Context application;
    static long build;
    static synchronized void initApp(Context c)throws Exception{
        Data.init(c);if(failed)throw new IOException();
        JSONObject meta=new JSONObject(txt(read(c.getAssets().open("config.json"),16384)));
        home=meta.getString("home");directory=meta.getString("directory");
        android.content.pm.PackageInfo f=c.getPackageManager().getPackageInfo(c.getPackageName(),0);
        version=f.versionName;build=f.getLongVersionCode();
        application=c.getApplicationContext();Cabinet.restore();
    }
    static String label(){return version+String.format(Locale.ROOT," · b%03d",build);}
    static HttpsURLConnection open(String path)throws Exception{
        URL u=new URL(path);
        if(!"https".equals(u.getProtocol())||u.getUserInfo()!=null||u.getHost().isEmpty())throw new IOException();
        Tunnel live=Vpn.tunnel;
        int port=Vpn.state==Vpn.ON&&live!=null&&live.telegramService(u.getHost().toLowerCase(Locale.ROOT))?(int)live.telegramProxyPort():0;
        HttpsURLConnection c=(HttpsURLConnection)(port>0?u.openConnection(new Proxy(Proxy.Type.HTTP,new InetSocketAddress("127.0.0.1",port))):u.openConnection());
        c.setConnectTimeout(12000);c.setReadTimeout(18000);
        c.setInstanceFollowRedirects(false);c.setUseCaches(false);
        c.setRequestProperty("User-Agent","NovaVPN/"+version+" (Android)");
        return c;
    }
    static JSONObject telegram()throws Exception{
        HttpsURLConnection c=open(directory);
        try{
            JSONObject document=new JSONObject(txt(read(c.getInputStream(),4096)));boolean v3=document.has("v3");JSONObject v=document.getJSONObject(v3?"v3":"v2");
            byte[] data=Base64.getDecoder().decode(v.getString("payload"));
            if(!Engine.verifyDirectory(data,Base64.getDecoder().decode(v.getString("signature"))))throw new IOException();
            JSONObject r=new JSONObject(txt(data));long rev=r.getLong("revision");String endpoint=r.getString("endpoint");
            if(rev<1||!(v3?"nova-telegram-v3":"nova-telegram-v2").equals(r.getString("service"))||!r.getString("title").equals("Доступ к Telegram")||
                !"Europe/Moscow".equals(r.getString("timezone"))||50000000!=r.getLong("limit")||
                !endpoint.matches("[a-zA-Z0-9.-]{1,253}\\|[a-zA-Z0-9.-]{1,253}"))throw new IOException();
            JSONArray services=r.optJSONArray("services");if(services==null)services=new JSONArray();
            if(!v3&&services.length()>0||services.length()>12)throw new IOException();
            Set<String> seen=new HashSet<>();for(int i=0;i<services.length();i++){String h=services.getString(i);if(h.length()>200||!h.matches("[a-z0-9](?:[a-z0-9-]*[a-z0-9])?(?:\\.[a-z0-9](?:[a-z0-9-]*[a-z0-9])?)+")||!h.matches(".*[a-z]$")||!seen.add(h))throw new IOException();}
            JSONObject old=prefs.optJSONObject("telegram");
            if(old!=null&&old.optInt("schema",2)> (v3?3:2))throw new IOException();
            if(old!=null&&rev<=old.optLong("revision"))return old;
            String tag="nova-"+id();
            return obj("id","telegram","kind","Telegram","name","Доступ к Telegram","net","CDN","tag",tag,"revision",rev,"schema",v3?3:2,
                "profile",obj("telegram",obj("tag",tag,"seed",prefs.getString("seed"),"endpoint",endpoint,"services",services)));
        }finally{c.disconnect();}
    }
    static JSONObject fetch(String input)throws Exception{
        if(!input.startsWith("https://")){
            JSONArray nodes=SubscriptionLoader.parse(input);
            return obj("name",nodes.length()==1?nodes.getJSONObject(0).getString("name"):"Импортированные серверы","nodes",nodes);
        }
        URL url;
        try{url=new URL(input);if(url.getHost().isEmpty()||url.getUserInfo()!=null)throw new IOException();}
        catch(Exception e){throw new SubscriptionError("link");}
        String origin=url.getHost().toLowerCase(Locale.ROOT)+":"+(url.getPort()<0?443:url.getPort());
        Map<String,String> headers=new LinkedHashMap<>();
        headers.put("x-hwid",hwid(origin));headers.put("x-device-os","Android");
        headers.put("x-device-model",Build.MODEL==null?"Android":Build.MODEL.replaceAll("[^ -~]",""));
        headers.put("x-ver-os",Build.VERSION.RELEASE==null?"":Build.VERSION.RELEASE);
        return SubscriptionLoader.load(input,headers,"NovaVPN/"+version,(endpoint,fields)->{
            HttpsURLConnection c=open(endpoint);
            try{
                for(Map.Entry<String,String> field:fields.entrySet())c.setRequestProperty(field.getKey(),field.getValue());
                int status=c.getResponseCode();Map<String,String> responseHeaders=new LinkedHashMap<>();
                for(Map.Entry<String,List<String>> field:c.getHeaderFields().entrySet())if(field.getKey()!=null&&field.getValue()!=null&&!field.getValue().isEmpty())responseHeaders.put(field.getKey(),field.getValue().get(0));
                InputStream stream=status>=300&&status<400?null:status>=400?c.getErrorStream():c.getInputStream();String body="";
                if(stream!=null)try{body=txt(read(stream,status==200?4194304:65536));}
                catch(IOException e){if(status==200){if("size".equals(e.getMessage()))throw new SubscriptionError("size",status);throw e;}}
                return new SubscriptionLoader.Reply(status,responseHeaders,body);
            }finally{c.disconnect();}
        });
    }
    static void install(JSONObject sub,JSONObject replace)throws Exception{
        try{
        synchronized(Data.class){
        if(failed)throw new SubscriptionError("storage");
        JSONArray list=prefs.getJSONArray("subs");
        int idx=-1;
        for(int i=0;i<list.length();i++){
            JSONObject prev=list.getJSONObject(i);
            if(prev==replace||(sub.has("source")&&prev.optString("source").equals(sub.optString("source")))){idx=i;replace=prev;break;}
        }
        if(replace!=null&&idx<0)return;
        String group=replace!=null?replace.getString("group"):id();
        boolean use=replace==null||replace.optBoolean("providerRules",true);
        put(sub,"group",group);put(sub,"providerRules",use);
        JSONArray nodes=sub.getJSONArray("nodes");
        for(JSONObject n:items(nodes)){put(n,"id",group+n.optString("id"));put(n,"providerRules",use);}
        if(idx<0)list.put(sub);else list.put(idx,sub);
        if(selected()==null)put(prefs,"selected",nodes.getJSONObject(0).getString("id"));
        save();log("Серверов в подписке · "+nodes.length()+(sub.optInt("received")>nodes.length()?" из "+sub.optInt("received")+" · часть параметров не поддерживается":""));
        }
        }catch(SubscriptionError e){throw e;}catch(Exception e){throw new SubscriptionError("storage");}
    }
    static final ExecutorService pings=Executors.newFixedThreadPool(4);
    static final class PingTask {
        final PingRun run=Control.newPingRun();
        volatile boolean cancelled;
        volatile Tunnel live,temporary;
        final String requestId=id();
        volatile Socket socket;
        void stop(){
            cancelled=true;run.stop();Tunnel t=live;if(t!=null)t.stopPing(requestId);
            t=temporary;if(t!=null)t.stop();
            Socket s=socket;if(s!=null)try{s.close();}catch(Exception ignored){}
        }
    }
    interface PingTransport{String measure(JSONObject node,PingTask task)throws Exception;}
    static volatile PingTransport pingTransport=Net::ping;
    static String ping(JSONObject n)throws Exception{return ping(n,new PingTask());}
    static String ping(JSONObject n,PingTask task)throws Exception{
        if(task.cancelled)return "Отменено";
        if(!n.optString("id").equals("telegram"))EngineAssets.prepare(application);
        JSONObject req=copy(prefs.getJSONObject("ping"));String method=req.getString("Method");
        String tag=n.getString("tag");put(req,"Tag",tag);
        if(n.optString("id").equals("telegram")){put(req,"Method","TELEGRAM");put(req,"URL","");}
        else if("TCP".equals(method)){
            if(n.optString("kind").equals("hysteria"))return "UDP";
            long start=SystemClock.elapsedRealtime();
            try(Socket s=new Socket()){
                task.socket=s;
                if(task.cancelled)return "Отменено";
                s.connect(new InetSocketAddress(n.getString("host"),n.getInt("port")),req.getInt("Timeout")*1000);
                return Math.max(1,SystemClock.elapsedRealtime()-start)+" мс";
            }
        }else if("ICMP".equals(method)){put(req,"Host",n.getString("host"));put(req,"Port",n.getInt("port"));}
        Tunnel live=Vpn.tunnel;JSONObject cur=Vpn.current;
        boolean active=live!=null&&Vpn.state==Vpn.ON&&cur!=null&&tag.equals(cur.optString("tag"));
        byte[] response;
        if(active&&req.optString("Method").matches("GET|HEAD")){
            task.live=live;if(task.cancelled)return "Отменено";
            response=live.serverPing(task.requestId,bytes(req));
        }
        else if(n.optString("kind").equals("olcrtc")&&method.matches("GET|HEAD")){
            Tunnel t=Engine.start(bytes(config(n,true)));
            task.temporary=t;
            try{if(task.cancelled)return "Отменено";response=t.serverPing(task.requestId,bytes(req));}finally{t.stop();}
        }else response=task.run.measure(bytes(req),bytes(config(n,true)));
        JSONObject out=new JSONObject(txt(response));
        if(!"ok".equals(out.optString("Code")))log("Пинг · "+n.optString("kind")+" · "+out.optString("Code"));
        return PingResult.response(out);
    }

    static boolean check(Network network,String url){
        HttpsURLConnection c=null;
        try{
            c=(HttpsURLConnection)network.openConnection(new URL(url));
            c.setRequestMethod("HEAD");c.setUseCaches(false);c.setInstanceFollowRedirects(false);
            c.setConnectTimeout(4500);c.setReadTimeout(4500);
            int code=c.getResponseCode();return code>=200&&code<400;
        }catch(Exception e){return false;}finally{if(c!=null)c.disconnect();}
    }
}
