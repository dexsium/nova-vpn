package io.github.dexsium.novavpn;

import android.app.*;
import android.content.*;
import android.os.*;
import org.json.*;
import static io.github.dexsium.novavpn.Data.*;

/** Exercises the release service, importer, policy and actual Android TUN. */
public final class VpnCase extends Instrumentation {
    Bundle args;
    public void onCreate(Bundle b){super.onCreate(b);args=b;start();}
    void check(boolean ok,String message){if(!ok)throw new AssertionError(message);}
    public void onStart(){
        Bundle result=new Bundle();
        try{
            Context c=getTargetContext();Net.initApp(c);Journal.init(c);
            if(args.getString("mode","").equals("stop")){
                c.startService(new Intent(c,Vpn.class).setAction("stop"));
                long end=SystemClock.elapsedRealtime()+8000;
                while(Vpn.state!=Vpn.OFF&&SystemClock.elapsedRealtime()<end)SystemClock.sleep(50);
                check(Vpn.state==Vpn.OFF,"service stopped");
            }else{
                String transport=args.getString("transport","tcp");
                int port=transport.equals("tcp")?18081:transport.equals("ws")?18082:transport.equals("reality")?18084:transport.equals("hysteria")?18085:18083;
                String params=transport.equals("reality")?"security=reality&type=tcp&flow=xtls-rprx-vision&sni=www.microsoft.com&fp=chrome&sid=0123456789abcdef&pbk="+args.getString("key"):"security=none&type="+transport+"&path=%2Fnova-vless&mode=packet-up";
                String link="vless://11111111-2222-4333-8444-555555555555@10.0.2.2:"+port+"?encryption=none&"+params+"#Fixture";
                if(transport.equals("hysteria"))link="hysteria2://nova-fixture-auth@10.0.2.2:18085?sni=nova-fixture.test&alpn=h3#Fixture";
                if(transport.equals("hysteria-obfs"))link="hy2://nova-fixture-auth@10.0.2.2:18086?sni=nova-fixture.test&alpn=h3&obfs=salamander&obfs-password=fixture-mask#Fixture";
                JSONObject node=Profiles.parse(link).getJSONObject(0);
                boolean dns=args.getString("shape","").equals("json-dns");
                if(dns){
                    JSONObject source=copy(node.getJSONObject("profile"));
                    source.getJSONArray("outbounds").put(obj("protocol","blackhole","tag","fixture-deny"));
                    put(source,"dns",obj("hosts",obj("full:nova-fixture.test","10.0.2.2"),"servers",new JSONArray().put("127.0.0.1"),"queryStrategy","UseIPv4"));
                    put(source,"routing",obj("rules",new JSONArray().put(obj("type","field","inboundTag",new JSONArray().put("dns-only"),"outboundTag","fixture-deny")).put(obj("type","field","domain",new JSONArray().put("full:nova-fixture.test").put("geosite:category-ru"),"outboundTag",node.getString("tag"))).put(obj("type","field","ip",new JSONArray().put("geoip:ru"),"outboundTag",node.getString("tag")))));
                    // Import -> serialize -> reload -> compile, the same path as a subscription.
                    node=Profiles.parse(source.toString()).getJSONObject(0);node=new JSONObject(node.toString());
                }
                if(transport.startsWith("hysteria")){
                    // Trust only this disposable fixture's public CA in this test
                    // profile. Verification stays enabled; production import is unchanged.
                    String root=txt(java.util.Base64.getDecoder().decode(args.getString("cert")));
                    JSONObject tls=node.getJSONObject("profile").getJSONArray("outbounds").getJSONObject(0).getJSONObject("streamSettings").getJSONObject("tlsSettings");
                    put(tls,"certificates",new JSONArray().put(obj("usage","verify","certificate",new JSONArray(java.util.Arrays.asList(root.split("\n"))))));
                }
                put(prefs,"subs",new JSONArray().put(obj("id","fixture","nodes",new JSONArray().put(node))));
                put(prefs,"selected",node.getString("id"));
                JSONObject rules=prefs.getJSONObject("rules");put(rules,"enabled",false);Data.save();
                put(prefs,"ping",obj("Method","GET","Mode","Default","URL","http://10.0.2.2:18090/nova","Timeout",7,"DisableMux",true));
                String beforePing=Net.ping(node);
                check(android.net.VpnService.prepare(c)==null,"VPN permission granted by emulator");
                c.startForegroundService(new Intent(c,Vpn.class).setAction("start"));
                long end=SystemClock.elapsedRealtime()+20000;
                while(Vpn.state!=Vpn.ON&&SystemClock.elapsedRealtime()<end)SystemClock.sleep(50);
                check(Vpn.state==Vpn.ON,"VPN interface established: "+Vpn.error);
                JSONObject diagnostic=new JSONObject(txt(Vpn.tunnel.fixtureCheck(node.getString("tag"),java.util.Base64.getDecoder().decode(args.getString("cert")))));
                // This JSON has classified stages/codes, never addresses or credentials.
                diagnostic.remove("Tag");
                String livePing=Net.ping(node);
                if(!"ok".equals(diagnostic.optString("Stage"))||!beforePing.endsWith(" мс")||!livePing.endsWith(" мс")){
                    String debug="";
                    for(int i=0;i<20;i++){debug=Vpn.tunnel.fixtureDebug(node.getString("tag"),java.util.Base64.getDecoder().decode(args.getString("cert")));if(debug.contains("fixture-only HTTP error"))break;}
                    put(diagnostic,"FixtureError",debug);
                }
                result.putString("diagnostic",diagnostic.toString());
                String probe;
                try(java.io.InputStream in=new ParcelFileDescriptor.AutoCloseInputStream(getUiAutomation().executeShellCommand(
                        "am instrument -w -e dns "+dns+" io.github.dexsium.novaprobe/io.github.dexsium.novaprobe.Probe"))){probe=txt(read(in,16384));}
                probe+=" STATE="+Vpn.state+" UP="+Vpn.up+" DOWN="+Vpn.down+" ERROR="+Vpn.error+" ROUTES="+(Vpn.tunnel==null?"none":txt(Vpn.tunnel.routeJournal(0)));
                result.putString("stream","NOVA_VPN_READY "+transport+" "+diagnostic.toString()+"\n"+probe);
                check(probe.contains("NOVA_TUN_DATA_PASS"),"separate-UID packet probe failed; control="+diagnostic.toString()+"; probe="+probe);
                check(beforePing.endsWith(" мс")&&livePing.endsWith(" мс")&&"ok".equals(diagnostic.optString("Stage")),"GET ping before="+beforePing+", live="+livePing+" control="+diagnostic);
                check(Vpn.up>0&&Vpn.down>0,"packet counters increased in both directions");
                c.startService(new Intent(c,Vpn.class).setAction("stop"));
                end=SystemClock.elapsedRealtime()+8000;
                while(Vpn.state!=Vpn.OFF&&SystemClock.elapsedRealtime()<end)SystemClock.sleep(50);
                check(Vpn.state==Vpn.OFF,"service stopped");
            }
            if(!result.containsKey("stream"))result.putString("stream","NOVA_VPN_STOPPED\n");
            finish(Activity.RESULT_OK,result);
        }catch(Throwable e){result.putString("stream","NOVA_VPN_FAIL "+e.toString()+"\n");finish(Activity.RESULT_CANCELED,result);}
    }
}
