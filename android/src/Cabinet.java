package io.github.dexsium.novavpn;

import org.json.*;
import java.util.concurrent.*;
import javax.net.ssl.HttpsURLConnection;
import java.io.*;
import static io.github.dexsium.novavpn.Data.*;
final class Cabinet {
 static final ExecutorService queue=Executors.newSingleThreadExecutor();
 static final ExecutorService imports=Executors.newSingleThreadExecutor();
 static final Object refreshLock=new Object();
 static volatile boolean syncing;
 static volatile long lastProfileAttempt;
 static volatile JSONObject user;
 static volatile JSONArray plans=new JSONArray();
 static volatile boolean busy,polling;
 static volatile String note="",loginStatus="";
 static volatile long generation;
 static long nextPoll,lastReload;
 interface Changed{void run();}
 static volatile Changed changed;
 static void signal(){Changed c=changed;if(c!=null)c.run();}
 static boolean authorized(){JSONObject s=prefs.optJSONObject("session");return s!=null&&!s.optString("access_token").isEmpty();}
 static void restore(){
  if(!authorized()||user!=null)return;
  JSONObject cache=prefs.optJSONObject("accountCache");
  if(cache!=null&&cache.optJSONObject("user")!=null){user=copy(cache.optJSONObject("user"));JSONArray saved=cache.optJSONArray("plans");if(saved!=null)plans=saved;}
 }
 static void cache(){synchronized(Data.class){if(user!=null&&authorized()){put(prefs,"accountCache",obj("user",user,"plans",plans));save();}}}
 static boolean pending(){return prefs.optJSONObject("login")!=null;}
 static final class Reply{
  final int code;final JSONObject data;
  Reply(int code,JSONObject data){this.code=code;this.data=data;}
 }
 static Reply request(String path,String verb,JSONObject body,String bearer)throws Exception{
  return transport.request(path,verb,body,bearer);
 }
 interface Transport{Reply request(String path,String verb,JSONObject body,String bearer)throws Exception;}
 static volatile Transport transport=Cabinet::httpsRequest;
 static final class Failure extends IOException{final String code;Failure(String code){super(code);this.code=code;}}
 static String failureCode(Throwable e){
  if(e instanceof Failure)return ((Failure)e).code;
  if(e instanceof java.net.SocketTimeoutException)return "timeout";
  if(e instanceof java.net.UnknownHostException)return "DNS";
  if(e instanceof javax.net.ssl.SSLException)return "TLS";
  if(e instanceof java.net.ConnectException)return "connect";
  if(e instanceof EOFException)return "EOF";
  if(e instanceof org.json.JSONException)return "format";
  if(e instanceof java.net.SocketException)return "connection";
  return "network";
 }
 static String failureMessage(Throwable e){
  String code=failureCode(e);
  if(code.equals("session"))return "Сеанс истёк. Войдите в профиль ещё раз.";
  if(code.equals("timeout"))return "Магазин не ответил вовремя. Повторите загрузку профиля.";
  if(code.equals("DNS"))return "Не удалось определить адрес магазина. Проверьте сеть и повторите.";
  if(code.matches("TLS|x509|hostname|untrusted|TLS .*"))return "Не удалось проверить защищённое соединение с магазином. Код: TLS.";
  if(code.equals("format"))return "Магазин вернул неожиданный ответ. Код: формат профиля.";
  if(code.startsWith("http"))return "Не удалось загрузить профиль. Сервер ответил HTTP "+code.substring(4)+".";
  return "Не удалось связаться с магазином. Код: "+code+". Повторите загрузку профиля.";
 }
 static Reply decodeReply(int status,byte[] raw)throws Exception{
  // HTTP status must reach the session state machine even if a proxy returned HTML.
  if(status>=300)return new Reply(status,obj());
  Object parsed=raw.length==0?obj():new JSONTokener(txt(raw)).nextValue();JSONObject value=parsed instanceof JSONArray?obj("_array",parsed):parsed instanceof JSONObject?(JSONObject)parsed:null;
  if(value==null)throw new Failure("format");return new Reply(status,value);
 }
 static Reply httpsRequest(String path,String verb,JSONObject body,String bearer)throws Exception{
  if(!path.matches("[A-Za-z0-9_/?=&.%-]+")||path.contains(".."))throw new Failure("invalid");
  String url=Net.home+"/api/cabinet/"+path;
  engine.Tunnel live=Vpn.tunnel;JSONObject running=Vpn.current;
  if(Vpn.state==Vpn.ON&&live!=null&&running!=null&&!running.optString("id").equals("telegram")){
   JSONObject headers=obj("Accept","application/json","User-Agent","NovaVPN/"+Net.version+" (Android)");
   if(bearer!=null)put(headers,"Authorization","Bearer "+bearer);if(body!=null)put(headers,"Content-Type","application/json");
   JSONObject request=obj("URL",url,"Method",verb,"Tag",running.optString("tag"),"Headers",headers);
   if(body!=null)put(request,"Body",java.util.Base64.getEncoder().encodeToString(bytes(body)));
   JSONObject response=new JSONObject(txt(live.accountHTTP(bytes(request))));String error=response.optString("Error");
   if(!error.isEmpty())throw new Failure(error);
   return decodeReply(response.getInt("Status"),java.util.Base64.getDecoder().decode(response.optString("Body")));
  }
  HttpsURLConnection c=Net.open(url);
  try{
   c.setRequestMethod(verb);c.setRequestProperty("Accept","application/json");c.setRequestProperty("Connection","close");
   if(bearer!=null)c.setRequestProperty("Authorization","Bearer "+bearer);
   if(body!=null){c.setDoOutput(true);c.setRequestProperty("Content-Type","application/json");byte[] b=bytes(body);c.setFixedLengthStreamingMode(b.length);try(OutputStream out=c.getOutputStream()){out.write(b);}}
   int status=c.getResponseCode();if(status>=300)return new Reply(status,obj());
   return decodeReply(status,read(c.getInputStream(),4194304));
  }finally{c.disconnect();}
 }
 static JSONObject session(JSONObject value)throws Exception{
  if(value.optString("access_token").isEmpty()||value.optString("refresh_token").isEmpty()||value.optInt("expires_in")<=0)throw new IOException();
  JSONObject out=obj("access_token",value.getString("access_token"),"refresh_token",value.getString("refresh_token"),"expires_at",System.currentTimeMillis()+1000L*value.getInt("expires_in"));
  set("session",out);return out;
 }
 static JSONObject api(String path)throws Exception{return api(path,"GET",null);}
 static JSONObject renew(JSONObject old,long gen)throws Exception{
  synchronized(refreshLock){
   if(gen!=generation||!authorized())throw new Failure("cancelled");
   JSONObject latest=prefs.optJSONObject("session");
   if(latest!=null&&!latest.optString("access_token").equals(old.optString("access_token")))return latest;
   Reply fresh=request("auth/refresh","POST",obj("refresh_token",old.getString("refresh_token")),null);
   if(gen!=generation)throw new Failure("cancelled");
   if(fresh.code!=200){
    if(fresh.code==401){prefs.remove("session");prefs.remove("accountCache");user=null;plans=new JSONArray();save();throw new Failure("session");}
    throw new Failure("http"+fresh.code);
   }
   return session(fresh.data);
  }
 }
 static JSONObject api(String path,String verb,JSONObject body)throws Exception{
  long gen=generation;JSONObject s=prefs.optJSONObject("session");if(s==null)throw new Failure("session");
  // Stored sessions must refresh before their first account request on relaunch.
  // Do not wait for an expired access token to enter Android's HTTP auth handler.
  if(s.optLong("expires_at")>0&&s.optLong("expires_at")<=System.currentTimeMillis()+30000)s=renew(s,gen);
  Reply r=request(path,verb,body,s.getString("access_token"));
  if(gen!=generation)throw new Failure("cancelled");
  if(r.code==401){s=renew(s,gen);r=request(path,verb,body,s.getString("access_token"));if(gen!=generation)throw new Failure("cancelled");}
  if(r.code!=200&&r.code!=201)throw new Failure("http"+r.code);
  return r.data;
 }
 static void start(java.util.function.Consumer<String> open){
  if(busy)return;busy=true;note="";long gen=++generation;signal();
  queue.execute(()->{
   try{
    Reply r=request("auth/deeplink/request","POST",obj(),null);
    if(r.code!=200&&r.code!=201)throw new IOException();
    String token=r.data.getString("token"),bot=r.data.getString("bot_username");int expiry=r.data.getInt("expires_in");
    if(!token.matches("[A-Za-z0-9_-]{6,56}")||!bot.matches("[A-Za-z0-9_]{3,48}")||expiry<=0)throw new IOException();
    if(gen!=generation)return;
    set("login",obj("token",token,"deadline",System.currentTimeMillis()+(Math.min(expiry,300)+120)*1000L));
    loginStatus="Подтвердите вход в боте и вернитесь в приложение.";nextPoll=0;
    open.accept("https://t.me/"+bot+"?start=webauth_"+token);
   }catch(Exception e){if(gen==generation)note="Не удалось связаться с магазином. Повторите попытку.";}
   finally{if(gen==generation){busy=false;signal();}}
  });
 }
 static synchronized void poll(){
  JSONObject p=prefs.optJSONObject("login");
  if(p==null||polling||busy||System.currentTimeMillis()<nextPoll)return;
  if(System.currentTimeMillis()>p.optLong("deadline")){cancel();note="Время подтверждения истекло. Начните вход снова.";signal();return;}
  polling=true;long gen=generation;String token=p.optString("token");
  queue.execute(()->{
   try{
    Reply r=request("auth/deeplink/poll","POST",obj("token",token),null);
    if(gen!=generation||!pending())return;
    if(r.code==200){
     prefs.remove("accountCache");session(r.data);prefs.remove("login");save();user=r.data.optJSONObject("user");loginStatus="";note="";
     reloadInner(gen,true);
    }else if(r.code==202)loginStatus="Ожидаем подтверждение в Telegram…";
    else if(r.code==429){nextPoll=System.currentTimeMillis()+60000;loginStatus="Повторим проверку через минуту.";}
    else if(r.code==410){cancel();note="Время подтверждения истекло. Начните вход снова.";}
    else if(r.code>=500||r.code==408)loginStatus="Сервер пока не ответил. Повторим проверку.";
    else{cancel();note="Вход не подтверждён. Попробуйте ещё раз.";}
   }catch(Exception e){if(gen==generation)loginStatus="Проверяем соединение с магазином…";}
   finally{polling=false;nextPoll=Math.max(nextPoll,System.currentTimeMillis()+2000);signal();}
  });
 }
 static synchronized void cancel(){generation++;prefs.remove("login");save();busy=false;loginStatus="";}
 static void reload(boolean force){
  if(!authorized()||busy)return;
  long now=System.currentTimeMillis();if(!force&&now-lastProfileAttempt<30000)return;
  lastProfileAttempt=now;busy=true;note="";long gen=generation;signal();
  queue.execute(()->{try{reloadInner(gen,force);}catch(Exception e){if(gen==generation){note=failureMessage(e);Journal.record("account",note,"failed",null,0,null);}}finally{busy=false;signal();}});
 }
 static void reloadInner(long gen,boolean force)throws Exception{
  JSONObject person=api("auth/me");
  if(gen!=generation)return;
  user=person;cache();signal();
  JSONObject memberships;
  try{
   try{memberships=api("subscriptions");}catch(IOException e){if(!"http404".equals(e.getMessage()))throw e;memberships=api("subscription");}
  }catch(Exception e){if(gen==generation)note="Профиль загружен. Сведения о подписках пока недоступны. Повторите обновление.";return;}
  if(gen!=generation)return;
  JSONArray all=memberships.optJSONArray("subscriptions");if(all==null)all=memberships.optJSONArray("_array");
  if(all==null){all=new JSONArray();JSONObject one=memberships.optJSONObject("subscription");if(one!=null)all.put(one);}
  plans=all;cache();signal();syncSubscriptions(gen,force,person,all);
 }
 static void syncSubscriptions(long gen,boolean force,JSONObject person,JSONArray all){
  if(syncing||!(force||System.currentTimeMillis()-lastReload>900000))return;
  syncing=true;
  imports.execute(()->{
   try{
   for(JSONObject plan:items(all)){
    if(gen!=generation)return;
    if(Subscriptions.hidden(person.optLong("id"),plan.optLong("id"),null))continue;
    String status=plan.optString("status");
    if(!plan.optBoolean("is_active",status.matches("(?i)active|trial"))||plan.optBoolean("is_expired")||plan.optBoolean("is_limited")||plan.optBoolean("hide_subscription_link"))continue;
    try{
     JSONObject link=api("subscription/connection-link?subscription_id="+plan.getInt("id"));
     if(link.optBoolean("hide_link"))continue;
     String url=link.optString("subscription_url");
     if(!url.startsWith("https://"))continue;
     if(Subscriptions.hidden(person.optLong("id"),plan.optLong("id"),url))continue;
     JSONObject old=null;for(JSONObject sub:items(prefs.optJSONArray("subs")))if(url.equals(sub.optString("source"))){old=sub;break;}
     if(old!=null&&!force)continue;
     JSONObject sub=Net.fetch(url);
     if(gen!=generation)return;
     if(Subscriptions.hidden(person.optLong("id"),plan.optLong("id"),url))continue;
     // Keep manually imported subscriptions when the user signs out.
     if(old==null||old.has("owner")){put(sub,"owner",person.getLong("id"));put(sub,"membership",plan.getLong("id"));}
     Net.install(sub,old);
    }catch(Exception e){if(gen==generation)note="Профиль открыт. Не все серверы удалось обновить — повторите обновление.";}
   }
   if(gen==generation)lastReload=System.currentTimeMillis();
   }finally{syncing=false;if(gen==generation)signal();}
  });
 }
 static void add(JSONObject plan){
  if(!authorized()||busy||user==null)return;
  busy=true;note="";long gen=generation,owner=user.optLong("id");signal();
  queue.execute(()->{
   try{
    JSONObject reply=api("subscription/connection-link?subscription_id="+plan.getInt("id"));
    String url=reply.optString("subscription_url");
    if(reply.optBoolean("hide_link")||!url.startsWith("https://"))throw new IOException();
    JSONObject old=null;for(JSONObject s:items(prefs.optJSONArray("subs")))if(url.equals(s.optString("source"))){old=s;break;}
    JSONObject sub=Net.fetch(url);
    if(gen!=generation)return;
    if(old==null||old.has("owner")){put(sub,"owner",owner);put(sub,"membership",plan.optLong("id"));}
    Net.install(sub,old);Subscriptions.restore(owner,plan.optLong("id"),url);
   }catch(Exception e){if(gen==generation)note="Не удалось добавить серверы подписки. Повторите попытку.";}
   finally{busy=false;signal();}
  });
 }
 static void logout(){
  JSONObject old=prefs.optJSONObject("session");long owner=user==null?-1:user.optLong("id",-1);
  cancel();prefs.remove("session");prefs.remove("accountCache");user=null;plans=new JSONArray();lastReload=0;lastProfileAttempt=0;note="";
  JSONArray a=prefs.optJSONArray("subs");
  for(int i=a.length()-1;i>=0;i--)if(a.optJSONObject(i).optLong("owner",-2)==owner)a.remove(i);
  save();signal();
  if(old!=null)queue.execute(()->{try{request("auth/logout","POST",obj("refresh_token",old.optString("refresh_token")),old.optString("access_token"));}catch(Exception ignored){}});
 }
}
