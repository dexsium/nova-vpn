package io.github.dexsium.novavpn;

import org.json.*;
import static io.github.dexsium.novavpn.Data.*;
final class Subscriptions{
 static JSONObject map(String key){JSONObject value=prefs.optJSONObject(key);if(value==null){value=obj();put(prefs,key,value);}return value;}
 static String sourceKey(String source){try{return Profiles.digest(source);}catch(Exception e){throw new IllegalArgumentException(e);}}
 static boolean hidden(long owner,long membership,String source){
  if(map("hiddenShop").optBoolean(owner+"/"+membership))return true;
  return source!=null&&map("deletedSources").optBoolean(sourceKey(source));
 }
 static JSONObject find(String group){for(JSONObject sub:items(prefs.optJSONArray("subs")))if(group.equals(sub.optString("group")))return sub;return null;}
 static boolean contains(JSONObject sub,String node){
  if(sub==null||node==null)return false;
  for(JSONObject n:items(sub.optJSONArray("nodes")))if(node.equals(n.optString("id")))return true;
  return false;
 }
 static void restoreSource(String url){if(url!=null&&!url.isEmpty()){map("deletedSources").remove(sourceKey(url));save();}}
 static void restore(long owner,long membership,String source){map("hiddenShop").remove(owner+"/"+membership);restoreSource(source);save();}
 static boolean remove(String group){synchronized(Data.class){
  JSONObject sub=find(group);if(sub==null)return false;
  if(sub.has("source"))put(map("deletedSources"),sourceKey(sub.optString("source")),true);
  if(sub.has("owner")&&sub.has("membership"))put(map("hiddenShop"),sub.optLong("owner")+"/"+sub.optLong("membership"),true);
  for(JSONObject node:items(sub.optJSONArray("nodes"))){
   String id=node.optString("id");
   prefs.optJSONObject("stars").remove(id);
   if(id.equals(prefs.optString("selected")))prefs.remove("selected");
  }
  JSONArray list=prefs.optJSONArray("subs");
  for(int i=list.length()-1;i>=0;i--)if(group.equals(list.optJSONObject(i).optString("group")))list.remove(i);
  save();return true;}
 }
}
