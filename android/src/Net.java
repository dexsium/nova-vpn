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
            JSONArray nodes=Profiles.parse(input);
            return obj("name",nodes.length()==1?nodes.getJSONObject(0).getString("name"):"Импортированные серверы","nodes",nodes);
        }
        URL url=new URL(input);
        String origin=url.getHost().toLowerCase(Locale.ROOT)+":"+(url.getPort()<0?443:url.getPort());
        String hw=hwid(origin);
        String fullJSON=SourceFormat.jsonURL(input);
        for(int pass=fullJSON==null?0:-1;pass<=1;pass++){
            HttpsURLConnection c=open(pass<0?fullJSON:input);
            try{
                if(pass==1){
                    c.setRequestProperty("User-Agent","NovaVPN/"+version+" (Android; compatible with INCY Xray JSON)");
                    c.setRequestProperty("Accept","*/*");
                }
                c.setRequestProperty("x-hwid",hw);c.setRequestProperty("x-device-os","Android");
                c.setRequestProperty("x-device-model",Build.MODEL.replaceAll("[^ -~]",""));
                c.setRequestProperty("x-ver-os",Build.VERSION.RELEASE);
                int status=c.getResponseCode();
                for(String header:new String[]{"x-hwid-max-devices-reached","x-hwid-limit","x-hwid-not-supported"})
                    if(String.valueOf(c.getHeaderField(header)).matches("(?i)1|true|yes"))throw new IOException("limit");
                if(status!=200){if(pass<0)continue;throw new IOException("http");}
                String body=txt(read(c.getInputStream(),4194304));
                if(pass<0&&!SourceFormat.json(body))continue;
                JSONArray nodes;
                try{nodes=Profiles.parse(body);}catch(Exception e){
                    if(pass<0)continue;
                    String msg=body;
                    try{msg=Profiles.base(body);}catch(Exception ignored){}
                    try{msg=Profiles.decode(msg);}catch(Exception ignored){}
                    if(pass==0&&Profiles.unsupportedApp(msg))continue;
                    throw new IOException("empty");
                }
                String title=c.getHeaderField("profile-title");
                if(title==null)title="";
                if(title.startsWith("base64:"))try{title=Profiles.base(title.substring(7));}catch(Exception e){title="";}
                title=Profiles.clean(title);
                JSONObject sub=obj("name",title.isEmpty()?"VPN-подписка":title,"source",input,"nodes",nodes);
                int received=SourceFormat.configs(body);if(received>0)put(sub,"received",received);
                String info=c.getHeaderField("subscription-userinfo");
                if(info!=null){
                    Matcher m=Pattern.compile("(?i)(upload|download|total|expire)\\s*=\\s*(\\d+)").matcher(info);
                    while(m.find())try{put(sub,m.group(1).toLowerCase(Locale.ROOT),Long.parseLong(m.group(2)));}catch(Exception ignored){}
                }
                return sub;
            }catch(Exception e){if(pass>=0)throw e;}finally{c.disconnect();}
        }
        throw new IOException("empty");
    }
    static void install(JSONObject sub,JSONObject replace)throws Exception{
        synchronized(Data.class){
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
