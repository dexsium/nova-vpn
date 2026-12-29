package io.github.dexsium.novavpn;
import org.json.*;
import static io.github.dexsium.novavpn.Data.*;
public class Checks {
 static void require(boolean value,String label){if(!value)throw new AssertionError(label);}
 public static void main(String[] args)throws Exception{
  String uri="vless://00000000-0000-4000-8000-000000000001@edge.example.org:443?security=tls&sni=front.example.org&type=xhttp&path=%2Fstream&mode=packet-up&extra=%7B%22uplinkHTTPMethod%22%3A%22GET%22%2C%22uplinkDataPlacement%22%3A%22header%22%7D#Test";
  JSONObject n=Profiles.parse(uri).getJSONObject(0);
  require("https://example.org/sub/abcdefgh/json".equals(SourceFormat.jsonURL("https://example.org/sub/abcdefgh"))&&"https://example.org/abcdefgh/json".equals(SourceFormat.jsonURL("https://example.org/abcdefgh/")),"explicit JSON negotiation is provider-independent");
  require(SourceFormat.jsonURL("https://example.org/sub/abcdefgh/json")==null&&SourceFormat.jsonURL("https://example.org/api/subscribe?token=dummy")==null&&SourceFormat.jsonURL("http://example.org/abcdefgh")==null,"format negotiation never changes arbitrary API routes, query tokens or origin security");
  require(Profiles.unsupportedApp("App not supported")&&Profiles.unsupportedApp("Application is not supported")&&Profiles.unsupportedApp("Приложение не поддерживается")&&!Profiles.unsupportedApp("Supported server"),"format negotiation recognizes English and Russian provider markers");
  require(Profiles.deviceLimit("Превышен лимит устройств")&&Profiles.deviceLimit("Device limit exceeded"),"device-limit markers cannot become fake servers");
  JSONObject out=n.getJSONObject("profile").getJSONArray("outbounds").getJSONObject(0);
  JSONObject stream=out.getJSONObject("streamSettings");
  require("front.example.org".equals(stream.getJSONObject("tlsSettings").getString("serverName")),"TLS SNI");
  JSONObject x=stream.getJSONObject("xhttpSettings");
  require("packet-up".equals(x.getString("mode")),"XHTTP mode");
  require("/stream".equals(x.getString("path")),"XHTTP path");
  require("GET".equals(x.getJSONObject("extra").getString("uplinkHTTPMethod")),"XHTTP uplink");
  JSONObject raw=obj("remarks","Roundtrip","outbounds",new JSONArray().put(out),"dns",obj("servers",new JSONArray().put("1.1.1.1")),"routing",obj("rules",new JSONArray().put(obj("type","field","outboundTag",out.getString("tag"),"domain",new JSONArray().put("example.org")))));
  JSONObject restored=Profiles.parse(new JSONObject(raw.toString()).toString()).getJSONObject(0);
  JSONObject profile=restored.getJSONObject("profile");
  require(profile.getJSONObject("routing").getJSONArray("rules").getJSONObject(0).getString("outboundTag").equals(restored.getString("tag")),"routing primary tag");
  require(profile.has("dns"),"provider DNS");
  String detail=ConnectionCheck.summary(obj("Stage","node.reality","Code","timeout","Steps",new JSONArray().put(obj("Stage","tcp","Code","ok"))));
  require(detail.contains("REALITY")&&detail.contains("timeout")&&detail.contains("TCP"),"classified connection errors explain the failing stage");
  require(!ConnectionCheck.summary(obj("Stage","secret://credential","Code","private.example.org","Steps",new JSONArray().put(obj("Stage","secret://credential","Code","private.example.org")))).contains("private")&&!ConnectionCheck.summary(obj("Stage","secret://credential")).contains("secret"),"diagnostics never echo arbitrary engine strings");
  JSONObject scoped=new JSONObject(raw.toString());put(scoped,"inbounds",new JSONArray().put(obj("protocol","socks","tag","socks-in")));
  put(scoped.getJSONObject("routing"),"rules",new JSONArray().put(obj("type","field","inboundTag",new JSONArray().put("socks-in"),"outboundTag",out.getString("tag"))).put(obj("type","field","inboundTag",new JSONArray().put("dns-in"),"outboundTag",out.getString("tag"))));
  JSONArray scopedRules=Profiles.parse(scoped.toString()).getJSONObject(0).getJSONObject("profile").getJSONObject("routing").getJSONArray("rules");
  require(scopedRules.getJSONObject(0).getJSONArray("inboundTag").getString(0).equals("nova-packets")&&scopedRules.getJSONObject(1).getJSONArray("inboundTag").getString(0).equals("dns-in"),"import maps packet ingress and never widens DNS-only rules");
  JSONObject balanced=new JSONObject(raw.toString());put(balanced.getJSONObject("routing"),"balancers",new JSONArray().put(obj("tag","balance","selector",new JSONArray().put(out.getString("tag")),"fallbackTag",out.getString("tag"))));
  JSONObject balancedNode=Profiles.parse(balanced.toString()).getJSONObject(0),balance=balancedNode.getJSONObject("profile").getJSONObject("routing").getJSONArray("balancers").getJSONObject(0);
  require(balance.getString("fallbackTag").equals(balancedNode.getString("tag"))&&balance.getJSONArray("selector").toString().contains(balancedNode.getString("tag")),"provider balancers retain primary after tag remap");
  prefs=obj("rules",obj("enabled",false));
  JSONObject rendered=config(new JSONObject(restored.toString()),false);
  JSONArray handlers=rendered.getJSONArray("outbounds");
  require(handlers.length()==2&&"nova-profile-dns".equals(handlers.getJSONObject(1).getString("tag"))&&"dns".equals(handlers.getJSONObject(1).getString("protocol")),"provider DNS has a reachable packet-engine handler after reload");
  require(config(restored,false).getJSONArray("outbounds").length()==2&&restored.getJSONObject("profile").getJSONArray("outbounds").length()==1,"render does not mutate or duplicate stored handlers");
  require(!config(restored,true).has("dns")&&config(restored,true).getJSONArray("outbounds").length()==1,"ping remains pinned to selected proxy");
  put(prefs.getJSONObject("rules"),"enabled",true);require(!config(restored,false).has("dns"),"Nova whitelist retains DNS priority");
  put(prefs.getJSONObject("rules"),"enabled",false);put(restored,"providerRules",false);require(!config(restored,false).has("dns"),"provider DNS opt-out works");
  put(restored,"providerRules",true);
  require("GET".equals(profile.getJSONArray("outbounds").getJSONObject(0).getJSONObject("streamSettings").getJSONObject("xhttpSettings").getJSONObject("extra").getString("uplinkHTTPMethod")),"XHTTP persistence");
  boolean rejected=false;put(out.getJSONObject("streamSettings").getJSONObject("tlsSettings"),"allowInsecure",true);
  try{Profiles.parse(raw.toString());}catch(Exception e){rejected=true;}
  require(rejected,"insecure TLS rejected");
  require(Profiles.parse("hysteria2://dummy@edge.example.org:443?sni=edge.example.org#HY2").length()==1,"Hysteria2");
  require(Profiles.parse("hy2://dummy@edge.example.org:443/?sni=edge.example.org&obfs=none&insecure=0#HY2").length()==1,"Hysteria URI with explicit no-obfuscation");
  JSONObject hy=Profiles.parse("hysteria2://dummy@edge.example.org:443?sni=edge.example.org#HY2").getJSONObject(0).getJSONObject("profile").getJSONArray("outbounds").getJSONObject(0);
  put(hy,"protocol","hysteria2");put(hy.getJSONObject("streamSettings"),"network","hysteria2");
  JSONArray mixed=Profiles.parse(new JSONArray().put(Profiles.parse(uri).getJSONObject(0).getJSONObject("profile")).put(obj("remarks","HY2 JSON","outbounds",new JSONArray().put(hy))).toString());
  require(mixed.length()==2&&mixed.getJSONObject(1).optString("kind").equals("hysteria"),"Hysteria aliases survive mixed JSON subscriptions");
  JSONObject mask=obj("udp",new JSONArray().put(obj("type","salamander","settings",obj("password","fixture-mask"))),"quicParams",obj("congestion","bbr","maxIdleTimeout",60,"disablePathMTUDiscovery",true));
  put(hy,"protocol","hysteria");put(hy.getJSONObject("streamSettings"),"network","hysteria");put(hy.getJSONObject("streamSettings"),"finalmask",mask);
  JSONObject masked=Profiles.parse(obj("outbounds",new JSONArray().put(hy)).toString()).getJSONObject(0);JSONObject maskOut=masked.getJSONObject("profile").getJSONArray("outbounds").getJSONObject(0).getJSONObject("streamSettings").getJSONObject("finalmask");
  require(maskOut.getJSONArray("udp").getJSONObject(0).getJSONObject("settings").getString("password").equals("fixture-mask")&&maskOut.getJSONObject("quicParams").getLong("maxIdleTimeout")==60,"Salamander and QUIC survive full JSON import");
  require(Profiles.parse("hy2://dummy@edge.example.org:443?sni=edge.example.org&obfs=salamander&obfs-password=fixture-mask#H2").getJSONObject(0).getJSONObject("profile").getJSONArray("outbounds").getJSONObject(0).getJSONObject("streamSettings").has("finalmask"),"Hysteria share-link obfuscation is preserved");
  JSONObject unsafeMask=copy(hy);put(unsafeMask.getJSONObject("streamSettings").getJSONObject("finalmask"),"file","/tmp/not-allowed");
  rejected=false;try{Profiles.parse(obj("outbounds",new JSONArray().put(unsafeMask)).toString());}catch(Exception e){rejected=true;}require(rejected,"transport masks cannot bypass external-file audit");
  unsafeMask=copy(hy);put(unsafeMask.getJSONObject("streamSettings").getJSONObject("finalmask").getJSONArray("udp").getJSONObject(0),"type","unknown");
  rejected=false;try{Profiles.parse(obj("outbounds",new JSONArray().put(unsafeMask)).toString());}catch(Exception e){rejected=true;}require(rejected,"unknown transport masks are rejected rather than silently removed");
  rejected=false;try{Profiles.parse("vless://00000000-0000-4000-8000-000000000001@localhost:443#Unsafe");}catch(Exception e){rejected=true;}
  require(rejected,"loopback rejected");
  require(Cellular.classify(true,false,false,false)==Cellular.ON,"BS ON");
  require(Cellular.classify(false,false,true,false)==Cellular.OFF,"BS OFF with Google");
  require(Cellular.classify(false,false,false,true)==Cellular.OFF,"BS OFF with GitHub");
  require(Cellular.classify(false,false,false,false)==Cellular.UNKNOWN,"BS unavailable");
  require(ServersScreen.group(obj("name","🇦🇹 WIFI | Австрия")).equals("WI-FI"),"Wi-Fi grouping");
  require(ServersScreen.name(obj("name","🇦🇹 WIFI | Австрия")).equals("Австрия"),"server display title");
  require(AccountScreen.displayName(obj("first_name","Александр","last_name",JSONObject.NULL,"username",JSONObject.NULL)).equals("Александр"),"nullable Telegram fields");
  JSONObject method=obj("id","sbp","is_available",true,"min_amount_kopeks",101,"max_amount_kopeks",1000000);
  require(PaymentLogic.amount(method,"1")==-1&&PaymentLogic.amount(method,"2")==200,"payment rounds minimum up to whole rubles");
  require(PaymentLogic.amount(method,"1.5")==-1&&PaymentLogic.amount(method,"999999999")==-1,"payment integer limits");
  require(PaymentLogic.request(method,"10","","test@example.org").optLong("amount_kopeks")==1000,"invoice body amount in kopeks");
  JSONObject bill=obj("owner",5,"method","sbp","amount",1000,"reference","external-test"),row=obj("id",42,"user_id",5,"method","sbp","amount_kopeks",1000,"identifier","external-test","status","paid");
  require("paid".equals(PaymentLogic.state(row,bill,42)),"exact invoice confirmation");
  put(row,"is_paid",false);require("pending".equals(PaymentLogic.state(row,bill,42)),"explicit unpaid takes priority over status");
  put(row,"is_paid",true);put(row,"status","refunded");require("refunded".equals(PaymentLogic.state(row,bill,42)),"refund cannot count as paid");
  put(row,"status","paid");put(row,"user_id",6);require(PaymentLogic.state(row,bill,42)==null,"other owner cannot confirm invoice");put(row,"user_id",5);put(row,"identifier","other");require(PaymentLogic.state(row,bill,42)==null,"latest invoice alone is not proof");
  require(PaymentLogic.link(obj("payment_url","javascript:alert(1)")).isEmpty(),"reject unsafe payment URLs");
  JSONObject event=obj("id","event-id","ts","2026-12-29T00:00:00Z","stage","vpn.session","result","Туннель запущен","network_type","wifi","name","Private name","address","private.example.org:443","profile","Private subscription","node","Узел TEST","state","ok");
  java.util.List<JSONObject> events=java.util.Collections.singletonList(event);
  require(Journal.filter(events,"private.example.org","wifi").size()==1&&Journal.filter(events,"","cellular").isEmpty(),"journal local search and network filter");
  for(boolean json:new boolean[]{false,true}){String report=Journal.report(events,json);require(!report.contains("Private")&&!report.contains("private.example.org")&&report.contains("Узел TEST"),"journal report excludes server name and address");}
  System.out.println("PASS: import, routing, TLS, payment validation, invoice identity, journal filtering and private exports");
 }
}
