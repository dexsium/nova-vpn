package io.github.dexsium.novavpn;

import java.net.*;
import java.util.*;
import java.util.regex.*;
import org.json.*;
import static io.github.dexsium.novavpn.Data.*;

/** Provider-independent loading; one device identity is retained across format negotiation. */
final class SubscriptionLoader {
    interface Fetcher { Reply get(String url,Map<String,String> headers)throws Exception; }
    static final class Reply {
        final int status;final Map<String,String> headers;final String body;
        Reply(int status,Map<String,String> headers,String body){this.status=status;this.headers=headers;this.body=body;}
    }
    static Reply request(String input,Map<String,String> headers,Fetcher fetcher)throws Exception{
        URI origin=new URI(input),url=origin;
        for(int count=0;count<=4;count++){
            Reply reply=fetcher.get(url.toASCIIString(),headers);
            if(!Arrays.asList(301,302,303,307,308).contains(reply.status))return reply;
            String location=SubscriptionError.header(reply.headers,"location");
            if(location==null)throw new SubscriptionError("redirect",reply.status);
            URI next;try{next=url.resolve(location);}catch(Exception e){throw new SubscriptionError("redirect",reply.status);}
            if(!"https".equalsIgnoreCase(next.getScheme())||next.getUserInfo()!=null||next.getHost()==null||
                !origin.getHost().equalsIgnoreCase(next.getHost())||port(origin)!=port(next))throw new SubscriptionError("redirect",reply.status);
            url=next;
        }
        throw new SubscriptionError("redirect-loop");
    }
    static int port(URI uri){return uri.getPort()<0?443:uri.getPort();}
    static JSONObject load(String input,Map<String,String> identity,String agent,Fetcher fetcher)throws Exception{
        String explicit=SourceFormat.jsonURL(input);SubscriptionError optional=null;
        for(int pass=explicit==null?0:-1;pass<=1;pass++){
            Map<String,String> headers=new LinkedHashMap<>(identity);
            headers.put("User-Agent",agent+(pass==1?" (Android; compatible with INCY Xray JSON)":" (Android)"));
            headers.put("Accept",pass<0?"application/json":"*/*");
            Reply reply=request(pass<0?explicit:input,Collections.unmodifiableMap(headers),fetcher);
            SubscriptionError failure=SubscriptionError.response(reply.status,reply.headers,reply.body);
            if(failure!=null){
                if(failure.code.equals("device-limit")||failure.code.equals("traffic-limit")||failure.code.equals("expired")||failure.code.equals("disabled")||failure.code.equals("rate-limit"))throw failure;
                if(pass<0){optional=failure;continue;}
                if(pass==0&&(failure.code.equals("app-unsupported")||failure.code.equals("device-unsupported")))continue;
                throw failure;
            }
            if(pass<0&&!SourceFormat.json(reply.body))continue;
            JSONArray nodes;
            try{nodes=parse(reply.body);}catch(SubscriptionError e){
                if(pass<0){optional=e;continue;}
                throw e;
            }
            String title=SubscriptionError.header(reply.headers,"profile-title");if(title==null)title="";
            if(title.startsWith("base64:"))try{title=Profiles.base(title.substring(7));}catch(Exception e){title="";}
            title=Profiles.clean(title);
            JSONObject sub=obj("name",title.isEmpty()?"VPN-подписка":title,"source",input,"nodes",nodes);
            int received=SourceFormat.configs(reply.body);if(received>0)put(sub,"received",received);
            String info=SubscriptionError.header(reply.headers,"subscription-userinfo");
            if(info!=null){Matcher matcher=Pattern.compile("(?i)(upload|download|total|expire)\\s*=\\s*(\\d+)").matcher(info);
                while(matcher.find())try{put(sub,matcher.group(1).toLowerCase(Locale.ROOT),Long.parseLong(matcher.group(2)));}catch(Exception ignored){}
            }
            return sub;
        }
        throw optional==null?new SubscriptionError("empty"):optional;
    }
    static JSONArray parse(String body)throws SubscriptionError{
        if(body.trim().isEmpty())throw new SubscriptionError("empty");
        try{return Profiles.parse(body);}catch(Exception e){
            String value=body.replace("\uFEFF","").trim();
            if(!SourceFormat.json(value)&&!value.contains("://"))try{value=Profiles.base(value).trim();}catch(Exception ignored){}
            if(SourceFormat.json(value)){
                try{
                    Object parsed=new JSONTokener(value).nextValue();
                    if(parsed instanceof JSONArray&&((JSONArray)parsed).length()==0)throw new SubscriptionError("empty");
                    boolean configs=parsed instanceof JSONObject&&((JSONObject)parsed).has("outbounds");
                    if(parsed instanceof JSONArray)for(int i=0;i<((JSONArray)parsed).length();i++)if(((JSONArray)parsed).optJSONObject(i)!=null&&((JSONArray)parsed).optJSONObject(i).has("outbounds"))configs=true;
                    throw new SubscriptionError(configs?"unsupported-config":"format");
                }catch(SubscriptionError known){throw known;}catch(Exception invalid){throw new SubscriptionError("format");}
            }
            throw new SubscriptionError(value.matches("(?is).*(?:vless|vmess|trojan|ss|hy2|hysteria2|olcrtc)://.*")?"unsupported-config":"format");
        }
    }
}
