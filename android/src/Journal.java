package io.github.dexsium.novavpn;
import android.content.Context;
import android.net.*;
import org.json.*;
import java.util.*;
import static io.github.dexsium.novavpn.Data.*;
final class Journal{
 static Context context;static volatile long revision;static String lastNetwork="";
 static void init(Context c){context=c.getApplicationContext();}
 static String network(){
  if(context==null)return "unknown";try{ConnectivityManager cm=context.getSystemService(ConnectivityManager.class);NetworkCapabilities cap=cm.getNetworkCapabilities(cm.getActiveNetwork());if(cap==null)return "offline";boolean wifi=cap.hasTransport(NetworkCapabilities.TRANSPORT_WIFI),cell=cap.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR),wired=cap.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET);if((wifi?1:0)+(cell?1:0)+(wired?1:0)!=1)return "unknown";return wifi?"wifi":cell?"cellular":"ethernet";}catch(Exception e){return "unknown";}
 }
 static String networkName(String type){return type.equals("wifi")?"Wi-Fi":type.equals("cellular")?"Сотовая сеть":type.equals("ethernet")?"Ethernet":type.equals("offline")?"Нет сетевого пути":"Сеть не определена";}
 static void pathChanged(){String now=network();synchronized(Data.class){if(now.equals(lastNetwork))return;lastNetwork=now;record("network.change","Сетевой путь обновлён","info",null,0,null);}}
 static String title(String stage){return stage.equals("account")?"Профиль":stage.equals("vpn.session")?"Подключение VPN":stage.equals("network.change")?"Смена сети":stage.equals("subscription")?"Подписка":stage.equals("ping.proxy")?"Пинг через прокси":stage.equals("ping.icmp")?"Пинг ICMP":stage.equals("ping")?"Пинг TCP":stage.equals("xray")?"Контроль HTTPS через Xray":"Событие";}
 static String alias(JSONObject node){try{byte[] hash=java.security.MessageDigest.getInstance("SHA-256").digest(bytes(node.optString("id")));StringBuilder s=new StringBuilder("Узел ");for(int i=0;i<5;i++)s.append(String.format(Locale.ROOT,"%02X",hash[i]&255));return s.toString();}catch(Exception e){return "Узел";}}
 static void record(String stage,String result,String state,JSONObject node,long duration,String attempt){
  JSONObject row=obj("id",id(),"ts",java.time.Instant.now().toString(),"stage",stage,"result",result,"state",state,"duration_ms",Math.max(0,duration),"network_type",network(),"app_version",Net.label());
  if(node!=null){put(row,"node",alias(node));put(row,"name",node.optString("name"));put(row,"address",node.optString("host")+":"+node.optInt("port"));put(row,"profile",node.optString("kind").toUpperCase(Locale.ROOT)+" · "+node.optString("net")+" · "+node.optString("security"));}
  if(attempt!=null)put(row,"attempt_id",attempt);
  synchronized(Data.class){JSONArray next=new JSONArray().put(row);JSONArray old=prefs.optJSONArray("journal");for(int i=0;old!=null&&i<old.length()&&i<499;i++)next.put(old.optJSONObject(i));put(prefs,"journal",next);save();revision++;}
 }
 static List<JSONObject> snapshot(){synchronized(Data.class){JSONArray a=prefs.optJSONArray("journal");List<JSONObject> result=new ArrayList<>();for(JSONObject row:items(a))result.add(copy(row));return result;}}
 static void remove(String id){synchronized(Data.class){JSONArray all=prefs.optJSONArray("journal");if(all!=null)for(int i=all.length()-1;i>=0;i--)if(all.optJSONObject(i).optString("id").equals(id))all.remove(i);save();revision++;}}
 static void clear(){synchronized(Data.class){put(prefs,"journal",new JSONArray());save();revision++;}}
 static List<JSONObject> filter(List<JSONObject> rows,String term,String network){
  List<JSONObject> result=new ArrayList<>();String q=term.trim().toLowerCase(new Locale("ru"));for(JSONObject row:rows){if(!network.isEmpty()&&!network.equals(row.optString("network_type")))continue;String text=title(row.optString("stage"))+" "+networkName(row.optString("network_type"))+" "+row.toString();if(q.isEmpty()||text.toLowerCase(new Locale("ru")).contains(q))result.add(row);}return result;
 }
 static String report(List<JSONObject> rows,boolean json){
  StringBuilder out=new StringBuilder();for(JSONObject row:rows){
   if(out.length()>0)out.append('\n');
   if(json){JSONObject safe=obj("schema",1);for(String key:new String[]{"id","ts","stage","result","state","duration_ms","network_type","app_version","node","attempt_id"})if(row.has(key))put(safe,key,row.opt(key));put(safe,"network",networkName(row.optString("network_type")));out.append(safe);}
   else{out.append(row.optString("ts"));if(!row.optString("attempt_id").isEmpty())out.append(" · №").append(row.optString("attempt_id").substring(0,Math.min(8,row.optString("attempt_id").length())));out.append(" · ").append(title(row.optString("stage"))).append(" · ").append(row.optString("app_version"));if(row.has("node"))out.append(" · ").append(row.optString("node"));out.append(" · ").append(networkName(row.optString("network_type"))).append(" · ").append(row.optString("result"));if(row.optLong("duration_ms")>0&&!row.optString("state").equals("started"))out.append(" · ").append(row.optLong("duration_ms")).append(" мс");}
  }return out.toString();
 }
}
