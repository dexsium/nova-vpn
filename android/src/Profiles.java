package io.github.dexsium.novavpn;

import org.json.*;
import java.util.*;
import java.net.*;
import java.security.*;
import java.util.regex.*;
import static io.github.dexsium.novavpn.Data.*;

final class Profiles {
    static boolean unsupportedApp(String value){return value.matches("(?isu).*(приложение не поддерживается|не поддерживает приложение|unsupported (?:app|application|client)|(?:app|application|client)(?: is)? not supported).*");}
    static boolean deviceLimit(String value){return value.matches("(?isu).*(лимит устройств (?:превышен|достигнут|исчерпан)|(?:превышен|достигнут|исчерпан) лимит устройств|device limit (?:exceeded|reached)|too many devices).*");}
    static String decode(String s)throws Exception{return URLDecoder.decode(s.replace("+","%2B"),"UTF-8");}
    static String base(String raw){return txt(Base64.getDecoder().decode(raw.replaceAll("\\s","").replace('-','+').replace('_','/')));}
    static String clean(String s){
        String name=s.replaceAll("[\\p{Cntrl}\\u202A-\\u202E\\u2066-\\u2069]"," ").trim();
        if(name.contains("://")||name.length()>140)return "";
        return name;
    }
    static void keys(JSONObject value,String allowed)throws Exception{
        Set<String> names=new HashSet<>(Arrays.asList(allowed.split("\\|")));
        for(Iterator<String> it=value.keys();it.hasNext();)if(!names.contains(it.next()))throw new IllegalArgumentException("unsupported transport field");
    }
    static JSONObject checkedMask(JSONObject stream)throws Exception{
        JSONObject mask=stream.getJSONObject("finalmask");keys(mask,"tcp|udp|quicParams");
        if(mask.has("tcp")&&mask.getJSONArray("tcp").length()!=0)throw new IllegalArgumentException("TCP mask unsupported");
        JSONArray udp=mask.optJSONArray("udp");
        if(mask.has("udp")&&udp==null)throw new IllegalArgumentException();
        if(udp!=null&&udp.length()>8)throw new IllegalArgumentException();
        boolean hysteria="hysteria".equals(stream.optString("network"));
        if(!hysteria&&((udp!=null&&udp.length()!=0)||mask.has("quicParams")))throw new IllegalArgumentException();
        for(JSONObject item:items(udp)){
            keys(item,"type|settings");if(!item.getString("type").equals("salamander"))throw new IllegalArgumentException("unsupported UDP mask");
            JSONObject settings=item.getJSONObject("settings");keys(settings,"password");
            Object pass=settings.get("password");if(!(pass instanceof String)||((String)pass).isEmpty()||((String)pass).length()>1024)throw new IllegalArgumentException();
        }
        if(udp!=null&&items(udp).size()!=udp.length())throw new IllegalArgumentException();
        if(mask.has("quicParams")){
            JSONObject q=mask.getJSONObject("quicParams");
            keys(q,"congestion|debug|brutalUp|brutalDown|udpHop|initStreamReceiveWindow|maxStreamReceiveWindow|initConnectionReceiveWindow|maxConnectionReceiveWindow|maxIdleTimeout|keepAlivePeriod|disablePathMTUDiscovery|maxIncomingStreams");
            if(q.optBoolean("debug"))throw new IllegalArgumentException("transport debug logging unsupported");
            if(q.has("congestion")&&!q.getString("congestion").matches("reno|bbr|brutal|force-brutal"))throw new IllegalArgumentException();
            for(String key:new String[]{"initStreamReceiveWindow","maxStreamReceiveWindow","initConnectionReceiveWindow","maxConnectionReceiveWindow","maxIdleTimeout","keepAlivePeriod","maxIncomingStreams"})if(q.has(key)){
                Object value=q.get(key);if(!(value instanceof Number))throw new IllegalArgumentException();
                double v=((Number)value).doubleValue();long n=((Number)value).longValue();if(!Double.isFinite(v)||v!=n||n<0||n>1073741824L)throw new IllegalArgumentException();put(q,key,n);
            }
            // These have no file/socket/global settings; the pinned core checks
            // bandwidth, port hopping and protocol-specific numeric ranges.
            audit(q,0);
        }
        return mask;
    }
    static String digest(String s)throws Exception{
        return Base64.getUrlEncoder().withoutPadding().encodeToString(MessageDigest.getInstance("SHA-256").digest(bytes(s)));
    }
    static JSONArray parse(String raw)throws Exception{
        String s=raw.replace("\uFEFF","").trim();
        if(!s.contains("://")&&!s.startsWith("{")&&!s.startsWith("["))s=base(s).trim();
        JSONArray nodes=new JSONArray();Set<String> seen=new HashSet<>();
        if(s.startsWith("{")||s.startsWith("[")){
            JSONArray configs=s.startsWith("[")?new JSONArray(s):new JSONArray().put(new JSONObject(s));
            for(JSONObject source:items(configs))try{insert(nodes,seen,fromJSON(source));}catch(Exception ignored){}
        }else for(String line:s.split("[\\r\\n]+")){
            if(nodes.length()>=512)break;
            try{insert(nodes,seen,link(line.trim()));}catch(Exception ignored){}
        }
        if(nodes.length()==0)throw new IllegalArgumentException("empty");
        return nodes;
    }
    static void insert(JSONArray nodes,Set<String> seen,JSONObject n){
        if(nodes.length()<512&&seen.add(n.optString("id")))nodes.put(n);
    }
    static JSONObject node(String name,String kind,String host,int port,String net,String security,JSONObject profile,String tag)throws Exception{
        name=clean(name);
        if(name.isEmpty())name=kind.toUpperCase(Locale.ROOT);
        host=host.replaceAll("^\\[|\\]$","");
        if(host.isEmpty()||host.length()>253||host.contains("/")||host.contains("@")||port<=0||port>65535||
            host.matches("(?i)localhost|127\\..*|0\\.0\\.0\\.0|::1|::")||
            unsupportedApp(name)||deviceLimit(name))throw new IllegalArgumentException();
        return obj("id",digest(kind+"|"+host+"|"+port+"|"+name+"|"+net+"|"+security),"tag",tag,"name",name,
            "kind",kind,"host",host,"port",port,"net",net,"security",security,"profile",profile);
    }
    // Never pass provider listeners, logging, API, local file references or socket options to Xray.
    static void audit(Object v,int depth)throws Exception{
        if(depth>32)throw new IllegalArgumentException();
        if(v instanceof JSONObject){
            JSONObject o=(JSONObject)v;
            for(Iterator<String> it=o.keys();it.hasNext();){
                String k=it.next();String norm=k.toLowerCase(Locale.ROOT);
                if(norm.matches(".*file|sockopt|proxysettings|dialerproxy|certificates|masterkeylog|keylog|finalmask|sendthrough|interface")||
                    (norm.matches("allowinsecure|insecure")&&o.optBoolean(k)))throw new IllegalArgumentException();
                audit(o.get(k),depth+1);
            }
        }else if(v instanceof JSONArray){
            JSONArray a=(JSONArray)v;for(int i=0;i<a.length();i++)audit(a.get(i),depth+1);
        }else if(v instanceof String && ((String)v).matches("(?i)^(ext:|ext-ip:|file:|unix:|/proc/).*"))throw new IllegalArgumentException();
    }
    static JSONObject fromJSON(JSONObject raw)throws Exception{
        String tag="nova-"+id(),old=null;
        JSONObject main=null;
        JSONArray outs=new JSONArray(),extras=new JSONArray();
        for(JSONObject original:items(raw.getJSONArray("outbounds"))){
            JSONObject ob=copy(original);
            String proto=ob.optString("protocol");
            if(proto.matches("hy2|hysteria2")){
                proto="hysteria";put(ob,"protocol",proto);
                JSONObject settings=ob.getJSONObject("settings"),stream=ob.optJSONObject("streamSettings");if(stream==null)stream=obj();
                if(!settings.has("address")||!settings.has("port"))throw new IllegalArgumentException();
                put(settings,"version",2);put(stream,"network","hysteria");put(stream,"security","tls");
                JSONObject hy=stream.optJSONObject("hysteriaSettings");if(hy==null)hy=obj();put(hy,"version",2);
                if(!hy.has("auth"))put(hy,"auth",settings.optString("auth",settings.optString("password")));
                if(hy.optString("auth").isEmpty())throw new IllegalArgumentException();
                put(stream,"hysteriaSettings",hy);
                if(!stream.has("tlsSettings"))put(stream,"tlsSettings",obj("serverName",settings.optString("address")));
                put(ob,"streamSettings",stream);
            }
            if(proto.matches("vless|vmess|trojan|shadowsocks|hysteria")){
                if(main!=null)throw new IllegalArgumentException();
                main=copy(ob);old=main.optString("tag");put(main,"tag",tag);
            }else if(proto.matches("freedom|blackhole|dns"))extras.put(ob);
            else throw new IllegalArgumentException();
        }
        if(main==null)throw new IllegalArgumentException();
        JSONObject primaryStream=main.optJSONObject("streamSettings"),mask=null;
        if(primaryStream!=null&&primaryStream.has("finalmask")){mask=checkedMask(primaryStream);primaryStream.remove("finalmask");}
        outs.put(main);for(JSONObject ob:items(extras))outs.put(ob);
        JSONObject profile=obj("log",obj("loglevel","none"),"outbounds",outs);
        if(raw.has("routing")){
            JSONObject r=copy(raw.getJSONObject("routing"));
            Set<String> sources=new HashSet<>();
            for(JSONObject inbound:items(raw.optJSONArray("inbounds")))if(inbound.optString("protocol").matches("socks|http|tun|mixed")&&!inbound.optString("tag").isEmpty())sources.add(inbound.optString("tag"));
            for(JSONObject rule:items(r.optJSONArray("rules"))){
                if(!old.isEmpty()&&old.equals(rule.optString("outboundTag")))put(rule,"outboundTag",tag);
                // Removing inboundTag widens a DNS-only/direct/block rule to all
                // applications. Translate client ingress tags and keep others.
                if(rule.has("inboundTag")){
                    JSONArray names=rule.optJSONArray("inboundTag");if(names==null)names=new JSONArray().put(rule.getString("inboundTag"));
                    JSONArray mapped=new JSONArray();boolean packetSource=false;
                    for(int i=0;i<names.length();i++){String name=names.getString(i);if(sources.contains(name))packetSource=true;else mapped.put(name);}
                    if(packetSource)mapped.put("nova-packets");put(rule,"inboundTag",mapped);
                }
            }
            for(JSONObject group:items(r.optJSONArray("balancers"))){
                if(old.isEmpty())continue;
                if(old.equals(group.optString("fallbackTag")))put(group,"fallbackTag",tag);
                JSONArray selectors=group.optJSONArray("selector");boolean selectsPrimary=false;
                for(int i=0;selectors!=null&&i<selectors.length();i++)if(old.startsWith(selectors.optString(i)))selectsPrimary=true;
                if(selectsPrimary)selectors.put(tag);
            }
            put(profile,"routing",r);
        }
        if(raw.has("dns"))put(profile,"dns",raw.getJSONObject("dns"));
        audit(profile,0);
        if(mask!=null)put(primaryStream,"finalmask",mask);
        JSONObject st=main.optJSONObject("streamSettings");if(st==null)st=obj();
        JSONObject server=main.getJSONObject("settings");
        for(String key:new String[]{"vnext","servers"})if(server.has(key))server=server.getJSONArray(key).getJSONObject(0);
        String kind=main.getString("protocol");
        return node(raw.optString("remarks",raw.optString("name",kind)),kind,server.getString("address"),
            server.getInt("port"),st.optString("network","tcp"),st.optString("security","none"),profile,tag);
    }
    static JSONObject rtc(String line)throws Exception{
        Matcher m=Pattern.compile("olcrtc://(dion|mtslink|jitsi|ktalk)\\?(vp8channel|datachannel)(?:<([^>]+)>)?@([^#]+)#([a-fA-F0-9]{64})(?:\\$(.*))?").matcher(line);
        if(!m.matches())throw new IllegalArgumentException();
        String p=m.group(1),room=m.group(4).replaceAll("/$",""),tag="nova-"+id();
        if(p.equals("dion")&&!room.contains("/"))room="https://dion.vc/event/"+room;
        if(p.equals("jitsi")&&!room.contains("://"))room="https://"+room;
        if(!room.startsWith("https://")||!m.group(2).equals(p.matches("dion|mtslink")?"vp8channel":"datachannel"))throw new IllegalArgumentException();
        JSONObject conf=obj("provider",p,"room",room,"key",m.group(5),"tag",tag);
        if(m.group(3)!=null)for(String pair:m.group(3).split("&")){
            String[] kv=pair.split("=");if(!kv[0].matches("vp8-(fps|batch)"))throw new IllegalArgumentException();
            put(conf,kv[0].substring(4),Integer.parseInt(kv[1]));
        }
        String label=p.toUpperCase(Locale.ROOT)+(m.group(6)==null?"":" · "+decode(m.group(6)));
        return node(label,"olcrtc",new URI(room).getHost(),443,m.group(2),"OLC2",obj("rtc",conf),tag);
    }
    static JSONObject link(String raw)throws Exception{
        if(raw.startsWith("olcrtc://"))return rtc(raw);
        if(raw.startsWith("vmess://")){
            JSONObject vm=new JSONObject(base(raw.substring(8)));
            return build("vmess",vm.getString("id"),vm.getString("add"),vm.getInt("port"),vm.optString("ps"),vm);
        }
        if(raw.startsWith("ss://")&&!raw.split("#")[0].contains("@")){
            String[] parts=raw.substring(5).split("#",2);raw="ss://"+base(parts[0])+(parts.length==2?"#"+parts[1]:"");
        }
        URI u=new URI(raw.replace(" ","%20"));
        String proto=u.getScheme().toLowerCase(Locale.ROOT);
        if(!proto.matches("vless|trojan|ss|hy2|hysteria2"))throw new IllegalArgumentException();
        String auth=decode(u.getRawUserInfo());
        JSONObject q=obj();
        if(u.getRawQuery()!=null)for(String pair:u.getRawQuery().split("&")){
            String[] kv=pair.split("=",2);if(kv.length==2)put(q,decode(kv[0]),decode(kv[1]));
        }
        return build(proto,auth,u.getHost(),u.getPort()<0?443:u.getPort(),u.getFragment()==null?"":u.getFragment(),q);
    }
    static JSONObject build(String proto,String auth,String host,int port,String label,JSONObject q)throws Exception{
        boolean hy=proto.matches("hy2|hysteria2");
        if(auth.isEmpty()||q.optString("insecure").matches("1|true")||q.optString("allowInsecure").matches("1|true")||q.has("plugin")||(q.has("obfs")&&!q.optString("obfs").matches(hy?"(?i)none|salamander|":"(?i)none|")))throw new IllegalArgumentException();
        String net=hy?"hysteria":proto.equals("vmess")?q.optString("net","tcp"):q.optString("type","tcp");
        String security=q.optString("security",hy||proto.equals("trojan")||"tls".equals(q.optString("tls"))?"tls":"none");
        String server=q.optString("sni",q.optString("serverName",""));if(server.isEmpty())server=q.optString("host","");if(server.isEmpty())server=host;
        JSONObject st=obj("network",net,"security",security);
        if(security.equals("tls")){
            JSONObject tls=obj("serverName",server);
            if(q.has("fp"))put(tls,"fingerprint",q.optString("fp"));
            if(!q.optString("alpn").isEmpty())put(tls,"alpn",new JSONArray(Arrays.asList(q.optString("alpn").split(","))));
            put(st,"tlsSettings",tls);
        }else if(security.equals("reality")){
            put(st,"realitySettings",obj("serverName",server,"publicKey",q.getString("pbk"),"fingerprint",q.optString("fp","chrome"),
                "shortId",q.optString("sid"),"spiderX",q.optString("spx")));
        }else if(!security.equals("none"))throw new IllegalArgumentException();
        String path=q.optString("path","/"),h=q.optString("host");
        switch(net){
            case "xhttp":case "splithttp":
                JSONObject x=obj("path",path,"host",h,"mode",q.optString("mode","auto"));
                JSONObject extra=q.has("extra")?new JSONObject(q.getString("extra")):obj();
                for(String k:new String[]{"uplinkHTTPMethod","uplinkDataPlacement","downloadSettings","noGRPCHeader","noSSEHeader","xPaddingBytes"})
                    if(q.has(k))put(extra,k,k.equals("downloadSettings")?new JSONObject(q.getString(k)):k.startsWith("no")?q.optBoolean(k):q.get(k));
                if(extra.length()>0)put(x,"extra",extra);put(st,"xhttpSettings",x);break;
            case "ws":put(st,"wsSettings",obj("path",path,"host",h));break;
            case "httpupgrade":put(st,"httpupgradeSettings",obj("path",path,"host",h));break;
            case "grpc":put(st,"grpcSettings",obj("serviceName",q.optString("serviceName",q.optString("path")),"authority",q.optString("authority"),"multiMode","multi".equals(q.optString("mode"))));break;
            case "tcp":case "raw":case "hysteria":break;
            default:throw new IllegalArgumentException();
        }
        JSONObject settings,peer=obj("address",host,"port",port);
        if(hy){
            proto="hysteria";settings=peer;put(settings,"version",2);put(st,"hysteriaSettings",obj("version",2,"auth",auth));
            if(q.optString("obfs").equalsIgnoreCase("salamander"))put(st,"finalmask",obj("udp",new JSONArray().put(obj("type","salamander","settings",obj("password",q.getString("obfs-password"))))));
        }else if(proto.equals("trojan")||proto.equals("ss")){
            if(proto.equals("ss")){
                proto="shadowsocks";if(!auth.contains(":"))auth=base(auth);
                String[] pair=auth.split(":",2);put(peer,"method",pair[0]);auth=pair[1];
            }
            put(peer,"password",auth);settings=obj("servers",new JSONArray().put(peer));
        }else {
            JSONObject user=proto.equals("vless")?obj("id",auth,"encryption",q.optString("encryption","none"),"flow",q.optString("flow")):
                obj("id",auth,"security",q.optString("scy","auto"),"alterId",q.optInt("aid"));
            put(peer,"users",new JSONArray().put(user));settings=obj("vnext",new JSONArray().put(peer));
        }
        JSONObject out=obj("protocol",proto,"settings",settings,"streamSettings",st);
        return fromJSON(obj("remarks",label,"outbounds",new JSONArray().put(out)));
    }
}
