package io.github.dexsium.novavpn;

import java.util.*;
import java.net.*;
import org.json.*;
import static io.github.dexsium.novavpn.Data.*;

public final class SubscriptionChecks {
    static void require(boolean value,String name){if(!value)throw new AssertionError(name);}
    static final String URL="https://provider.example/sub/abcdefgh";
    static final String LINK="vless://00000000-0000-4000-8000-000000000001@edge.example.org:443?security=tls&sni=edge.example.org#Fixture";
    static Map<String,String> headers(String... values){Map<String,String> r=new LinkedHashMap<>();for(int i=0;i<values.length;i+=2)r.put(values[i],values[i+1]);return r;}
    static SubscriptionLoader.Reply reply(int status,String body,String... fields){return new SubscriptionLoader.Reply(status,headers(fields),body);}
    interface Action {void run()throws Exception;}
    static SubscriptionError failure(String code,Action action)throws Exception{
        try{action.run();throw new AssertionError("Expected "+code);}catch(SubscriptionError e){require(code.equals(e.code),"Expected "+code+", got "+e.code);return e;}
    }
    public static void run()throws Exception{
        Map<String,String> identity=headers("x-hwid","fixed-test-device","x-device-os","Android");
        JSONObject profile=Profiles.parse(LINK).getJSONObject(0).getJSONObject("profile");
        String json=new JSONArray().put(profile).toString();
        int[] requests={0};
        JSONObject sub=SubscriptionLoader.load(URL,identity,"NovaVPN/test",(url,h)->{
            requests[0]++;require(url.endsWith("/json"),"explicit JSON requested first");
            require("fixed-test-device".equals(h.get("x-hwid")),"one stable HWID");
            return reply(200,json,"Profile-Title","base64:"+Base64.getEncoder().encodeToString(bytes("Test")),"Subscription-Userinfo","upload=2; download=3; total=50; expire=1900000000");
        });
        require(requests[0]==1&&sub.getJSONArray("nodes").length()==1&&sub.optString("name").equals("Test")&&sub.optLong("download")==3,"JSON and metadata import");
        requests[0]=0;
        sub=SubscriptionLoader.load(URL,identity,"NovaVPN/test",(url,h)->{
            requests[0]++;require("fixed-test-device".equals(h.get("x-hwid")),"negotiation never changes device");
            if(url.endsWith("/json"))return reply(404,"not found");
            if(!h.get("User-Agent").contains("INCY"))return reply(200,Base64.getEncoder().encodeToString(bytes(LINK.replace("Fixture","App%20not%20supported"))));
            return reply(200,Base64.getEncoder().encodeToString(bytes(LINK)));
        });
        require(requests[0]==3&&sub.getJSONArray("nodes").length()==1,"unsupported-client service record negotiates instead of becoming a server");
        SubscriptionError limit=SubscriptionError.response(200,headers("X-HWID-MAX-DEVICES-REACHED","true"),"");
        require(limit!=null&&limit.code.equals("device-limit"),"device limit header");
        SubscriptionError unsupported=SubscriptionError.response(200,headers("x-hwid-not-supported","true"),"");
        require(unsupported!=null&&unsupported.code.equals("device-unsupported")&&!SubscriptionError.message(unsupported).contains("достигнут лимит"),"HWID compatibility is not a full device quota");
        require(SubscriptionError.response(403,headers(),"{\"error\":{\"code\":\"HWID_DEVICE_LIMIT_REACHED\"}}").code.equals("device-limit"),"structured nested provider reason precedes HTTP denial");
        require(SubscriptionError.response(200,headers(),Base64.getEncoder().encodeToString(bytes(LINK.replace("Fixture","Device%20limit%20exceeded")))).code.equals("device-limit"),"base64 service record carries exact reason");
        require(SubscriptionError.response(403,headers(),"{\"detail\":\"Subscription expired\"}").code.equals("expired"),"expiry is not device limit");
        require(SubscriptionError.response(200,headers(),"{\"message\":\"traffic_limit_exceeded\"}").code.equals("traffic-limit"),"traffic quota differs from device quota");
        requests[0]=0;
        failure("device-limit",()->SubscriptionLoader.load(URL,identity,"NovaVPN/test",(url,h)->{requests[0]++;return reply(403,"{\"message\":\"Device limit exceeded\"}");}));
        require(requests[0]==1,"authoritative limit does not cause further requests");
        failure("http",()->SubscriptionLoader.load(URL,identity,"NovaVPN/test",(url,h)->reply(502,"<html>Bad gateway</html>")));
        failure("rate-limit",()->SubscriptionLoader.load(URL,identity,"NovaVPN/test",(url,h)->reply(429,"Busy")));
        require(SubscriptionError.message(new SubscriptionError("http",502)).contains("502"),"real HTTP status is shown");
        require(SubscriptionError.code(new SocketTimeoutException("private URL")).equals("timeout")&&SubscriptionError.message(new SocketTimeoutException("private URL")).contains("вовремя"),"timeout stays a timeout");
        require(SubscriptionError.code(new UnknownHostException("private.example")).equals("dns")&&!SubscriptionError.message(new UnknownHostException("private.example")).contains("private.example"),"DNS reason excludes raw host");
        SubscriptionError custom=SubscriptionError.response(400,headers(),"{\"message\":\"Payment required https://secret.example/private token=secretvalue secretvalue01234567890123456789\"}");
        String message=SubscriptionError.message(custom);
        require(message.contains("Payment required")&&!message.contains("secret.example")&&!message.contains("secretvalue"),"safe provider detail preserved without credentials or links");
        failure("format",()->SubscriptionLoader.parse("<html>unexpected page</html>"));
        failure("empty",()->SubscriptionLoader.parse("[]"));
        JSONObject unsafe=obj("outbounds",new JSONArray().put(obj("protocol","unsupported-fixture")));
        failure("unsupported-config",()->SubscriptionLoader.parse(unsafe.toString()));
        requests[0]=0;
        SubscriptionLoader.Reply redirected=SubscriptionLoader.request(URL,identity,(url,h)->{requests[0]++;return requests[0]==1?reply(302,"","Location","/sub/abcdefgh/"):reply(200,LINK);});
        require(redirected.status==200&&requests[0]==2,"relative same-provider redirect works");
        requests[0]=0;
        failure("redirect",()->SubscriptionLoader.request(URL,identity,(url,h)->{requests[0]++;return reply(302,"","Location","https://other.example/private");}));
        require(requests[0]==1,"device identity never forwarded to unrelated origin");
        failure("redirect",()->SubscriptionLoader.request(URL,identity,(url,h)->reply(301,"","Location","http://provider.example/sub/abcdefgh")));
        failure("redirect-loop",()->SubscriptionLoader.request(URL,identity,(url,h)->reply(302,"","Location",URL)));
        System.out.println("PASS: subscription negotiation, redirects, provider reasons, HTTP, DNS, timeout and private errors");
    }
    public static void main(String[] args)throws Exception{run();}
}
