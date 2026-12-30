package io.github.dexsium.novavpn;
import android.app.*;
import android.content.*;
import android.graphics.*;
import android.os.*;
import android.view.*;
import android.widget.*;
import org.json.*;
import java.io.*;
import java.util.concurrent.atomic.*;
import java.util.function.*;
import static io.github.dexsium.novavpn.Data.*;

public final class Smoke extends Instrumentation{
 MainActivity a;
 final AtomicInteger connectionLinks=new AtomicInteger();
 void check(boolean value,String what){if(!value)throw new AssertionError(what);}
 void ui(Runnable run){runOnMainSync(run);waitForIdleSync();}
 void waitFor(BooleanSupplier condition)throws Exception{
  long end=SystemClock.elapsedRealtime()+8000;
  while(!condition.getAsBoolean()&&SystemClock.elapsedRealtime()<end)SystemClock.sleep(30);
  check(condition.getAsBoolean(),"asynchronous action timed out");
 }
 TextView findText(View view,String text){
  if(view instanceof TextView&&((TextView)view).getText().toString().contains(text))return (TextView)view;
  if(view instanceof ViewGroup){ViewGroup g=(ViewGroup)view;for(int i=0;i<g.getChildCount();i++){TextView v=findText(g.getChildAt(i),text);if(v!=null)return v;}}
  return null;
 }
 <T extends View>T find(View root,Class<T> cls){
  if(cls.isInstance(root))return cls.cast(root);
  if(root instanceof ViewGroup){ViewGroup g=(ViewGroup)root;for(int i=0;i<g.getChildCount();i++){T v=find(g.getChildAt(i),cls);if(v!=null)return v;}}return null;
 }
 TextView exactButton(View root,String text){
  if(root instanceof TextView&&root.isClickable()&&((TextView)root).getText().toString().equals(text))return (TextView)root;
  if(root instanceof ViewGroup){ViewGroup group=(ViewGroup)root;for(int i=0;i<group.getChildCount();i++){TextView button=exactButton(group.getChildAt(i),text);if(button!=null)return button;}}return null;
 }
 void shot(String name)throws Exception{
  java.util.concurrent.CountDownLatch committed=new java.util.concurrent.CountDownLatch(1);
  ui(()->{View decor=a.getWindow().getDecorView();decor.getViewTreeObserver().registerFrameCommitCallback(committed::countDown);decor.invalidate();});
  check(committed.await(8,java.util.concurrent.TimeUnit.SECONDS),"screen frame committed");
  SystemClock.sleep(500);waitForIdleSync();Bitmap image=getUiAutomation().takeScreenshot();check(image!=null,"screenshot");
  File folder=new File(getTargetContext().getExternalFilesDir(null),"smoke");folder.mkdirs();
  try(FileOutputStream out=new FileOutputStream(new File(folder,name+".png"))){image.compress(Bitmap.CompressFormat.PNG,100,out);}
  if(name.equals("05-servers")){
   Look.Swipe row=find(a.root,Look.Swipe.class);check(row!=null,"selected row for pixel check");Rect bounds=new Rect();ui(()->row.content.getGlobalVisibleRect(bounds));
   int x=bounds.left+Math.max(1,a.dp(1));
   for(int y:new int[]{bounds.top+1,bounds.centerY(),bounds.bottom-2}){
    int color=image.getPixel(x,y);
    check(Color.green(color)>220&&Color.blue(color)>180&&Color.red(color)>70&&Color.red(color)<180,"selected mint stripe touches top, fill and bottom");
   }
  }
  if(name.equals("06-server-delete")||name.equals("07-server-favorite")){
   Look.Swipe row=find(a.root,Look.Swipe.class);Rect action=new Rect();View revealed=name.equals("06-server-delete")?row.rightAction:row.leftAction;ui(()->check(actionBounds(revealed,action),"swipe action occupies the exposed strip"));Rect icon=new Rect();ui(()->((ViewGroup)revealed).getChildAt(0).getGlobalVisibleRect(icon));check(Math.abs(icon.centerY()-action.centerY())<=2,"compact swipe icon stays vertically centered without a hidden caption gap");int minX=action.right,minY=action.bottom,maxX=action.left,maxY=action.top,white=0;for(int py=action.top+1;py<action.bottom-1;py++)for(int px=action.left+2;px<action.right-2;px++){int value=image.getPixel(px,py);if(Color.red(value)>230&&Color.green(value)>230&&Color.blue(value)>230){minX=Math.min(minX,px);maxX=Math.max(maxX,px);minY=Math.min(minY,py);maxY=Math.max(maxY,py);white++;}}check(white>60&&Math.abs((minX+maxX)/2f-action.exactCenterX())<=3&&Math.abs((minY+maxY)/2f-action.exactCenterY())<=3,"painted swipe symbol is optically centered, not just its container");int color=image.getPixel(action.centerX(),action.top+a.dp(2));
   check(Color.red(color)>240&&(name.equals("06-server-delete")?Color.green(color)<90:Color.green(color)>120&&Color.green(color)<180),"swipe action background is painted after a real drag");
  }
  if(name.equals("08-vpn-off")){
   Rect bounds=new Rect();ui(()->a.dashboard.orb.getGlobalVisibleRect(bounds));float w=bounds.width(),h=bounds.height(),diameter=Math.min(w*.49f,h*.84f),top=Math.min(w*.16f,Math.max(0,h-diameter)),mapH=Math.min(h,w*.46f),stackH=Math.max(mapH,diameter+top);
   int color=image.getPixel(bounds.centerX(),Math.round(bounds.top+(h-stackH)/2+top+diameter*.5f-diameter*.09f));
   check(Color.blue(color)>180&&Color.green(color)>150,"power glyph remains visible over the gradient and glow");
   for(TextView label:new TextView[]{a.dashboard.upCaption,a.dashboard.downCaption,a.dashboard.upSpeed,a.dashboard.downSpeed})check(label.getWidth()>=label.getPaint().measureText(label.getText().toString())-1,"traffic labels fit without clipping");
  }
  if(name.equals("19-journal")){Look.Swipe row=find(a.journalScreen.rows,Look.Swipe.class);Rect bounds=new Rect();ui(()->row.getGlobalVisibleRect(bounds));int color=image.getPixel(bounds.right-3,bounds.centerY());check(!(Color.red(color)>220&&Color.green(color)<140),"journal delete background is hidden before swiping");}
  image.recycle();
 }
 public void onCreate(Bundle args){super.onCreate(args);start();}
 public void onStart(){
  try{
   Intent intent=new Intent(Intent.ACTION_MAIN).setClassName("io.github.dexsium.novavpn","io.github.dexsium.novavpn.MainActivity").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
   a=(MainActivity)startActivitySync(intent);waitForIdleSync();
   // The hosted Pixel Launcher can ANR while initializing its own widgets.
   // Stop that unrelated background process only after Nova owns the screen.
   // Nova's crash, focus and pixel checks remain strict.
   try(InputStream shell=new ParcelFileDescriptor.AutoCloseInputStream(getUiAutomation().executeShellCommand("am force-stop com.google.android.apps.nexuslauncher"))){byte[] buffer=new byte[512];while(shell.read(buffer)!=-1){}}
   SystemClock.sleep(300);waitForIdleSync();check(a.hasWindowFocus(),"Nova owns the screen before UI checks");checkIcon();
   ui(()->{Cabinet.changed=null;a.foreground=false;});
   testLiveCabinet();
   ui(()->a.show(4));
   TextView login=findText(a.root,"Войти через Telegram");check(login!=null,"native Telegram sign-in is present");
   Rect loginBounds=new Rect();check(login.isShown()&&login.getHeight()>=a.dp(44)&&login.getGlobalVisibleRect(loginBounds)&&loginBounds.height()>=a.dp(44),"Telegram sign-in button is visible and tappable");
   shot("01-profile-login");
   ui(()->{a.show(0);a.settings();});check(findText(a.root,"Настройки VPN")!=null,"VPN settings title");shot("02-vpn-settings");
   ui(()->new SettingsScreen(a).profile());shot("03-profile-settings");
   ui(()->{a.show(0);a.pingSettings();});check(findText(a.root,"Режим (via Proxy)")!=null,"ping modes");shot("04-ping-settings");
   testNavigation();
   ui(()->{
    try{
     JSONArray nodes=Profiles.parse("vless://00000000-0000-4000-8000-000000000001@edge.example.org:443?security=tls&type=xhttp&path=%2Fstream&mode=auto#%F0%9F%87%A6%F0%9F%87%B9%20WIFI%20%7C%20%D0%90%D0%B2%D1%81%D1%82%D1%80%D0%B8%D1%8F\n"+
       "vless://00000000-0000-4000-8000-000000000002@edge2.example.org:443?security=tls&type=tcp#%F0%9F%87%AB%F0%9F%87%AE%20WIFI%20%7C%20%D0%A4%D0%B8%D0%BD%D0%BB%D1%8F%D0%BD%D0%B4%D0%B8%D1%8F\n"+
       "vless://00000000-0000-4000-8000-000000000003@edge3.example.org:443?security=tls&type=tcp#%F0%9F%87%B0%F0%9F%87%BF%20LTE%20%7C%20%D0%9A%D0%B0%D0%B7%D0%B0%D1%85%D1%81%D1%82%D0%B0%D0%BD\n"+
       "hysteria2://dummy@hy.example.org:443?sni=hy.example.org#WIFI%20%7C%20HY2%20fixture");
     set("telegram",obj("id","telegram","name","Доступ к Telegram","kind","vless"));
     Net.install(obj("name","Velora VPN","source","https://subscription.example.invalid/list","nodes",nodes,"download",8190000000L,"total",0),null);
     set("selected",nodes.getJSONObject(0).getString("id"));a.show(1);
    }catch(Exception e){throw new RuntimeException(e);}
   });
   check(findText(a.root,"WI-FI")!=null&&findText(a.root,"LTE")!=null,"server sections");
   check(findText(a.root,"HYSTERIA")!=null,"Hysteria remains visible beside VLESS in mixed subscriptions");
   check(findText(a.root,"edge.example.org")==null,"connection address is hidden");
   shot("05-servers");
   Look.Swipe row=find(a.root,Look.Swipe.class);check(row!=null,"swipe server row");
   check(((View)row.getParent()).getBackground() instanceof Look.SubscriptionCard,"subscription header, meter and servers share their card");
   swipe(row,-a.dp(120));waitFor(()->row.content.getTranslationX()<-a.dp(81));check(row.rightAction.isShown(),"left swipe reveals the delete action");shot("06-server-delete");ui(()->row.reset());waitFor(()->Math.abs(row.content.getTranslationX())<1);
   swipe(row,a.dp(120));waitFor(()->row.content.getTranslationX()>a.dp(81));check(row.leftAction.isShown(),"right swipe reveals the favorite action");check(row.leftAction.getContentDescription().toString().contains("Добавить"),"favorite icon has its native-style accessibility label");shot("07-server-favorite");
   tap(row.leftAction);waitFor(()->findText(a.root,"ИЗБРАННЫЕ")!=null);ui(()->{put(prefs,"stars",obj());save();a.servers();});
   testFullSwipes();testPingScroll();
   ui(()->a.show(0));shot("08-vpn-off");
   for(int state:new int[]{Cellular.ON,Cellular.OFF,Cellular.UNKNOWN}){
    ui(()->{a.cellular.state=state;a.cellular.local=state!=Cellular.UNKNOWN;a.cellular.external=state==Cellular.OFF;a.dashboard.badgeArea.setVisibility(View.VISIBLE);a.dashboard.badge.setVisibility(View.VISIBLE);a.dashboard.badgeValue.setText(a.cellular.value());a.dashboard.badgeValue.setBackground(a.bg(a.cellular.color(),0,4));});
    shot("09-bs-"+state);ui(()->a.cellular.details());shot("10-bs-dialog-"+state);ui(()->a.closeOverlay());
   }
   ui(()->a.show(1));ui(()->a.add());shot("11-add-subscription");pressBack();
   testSessionUpgrade();testProfileRecovery();testLogin();testJournal();testRoutingJournal();testSubscriptionDesign();
   Bundle result=new Bundle();result.putString("stream","NOVA_UI_PASS — native sign-in, session, server UI, settings, BS, profile, screenshots\n");
   finish(Activity.RESULT_OK,result);
  }catch(Throwable failure){
   failure.printStackTrace();Bundle result=new Bundle();result.putString("stream","NOVA_UI_FAILURE "+failure+"\n");finish(Activity.RESULT_CANCELED,result);
  }
 }

 void swipe(View view,int delta)throws Exception{
  Rect bounds=new Rect();ui(()->check(view.getGlobalVisibleRect(bounds),"swipe row is visible"));float x=bounds.centerX(),y=bounds.centerY();long start=SystemClock.uptimeMillis();
  sendPointerSync(MotionEvent.obtain(start,start,MotionEvent.ACTION_DOWN,x,y,0));
  for(int i=1;i<=8;i++){SystemClock.sleep(20);sendPointerSync(MotionEvent.obtain(start,SystemClock.uptimeMillis(),MotionEvent.ACTION_MOVE,x+delta*i/8f,y,0));}
  sendPointerSync(MotionEvent.obtain(start,SystemClock.uptimeMillis(),MotionEvent.ACTION_UP,x+delta,y,0));waitForIdleSync();
 }
 boolean actionBounds(View view,Rect bounds){if(!view.getGlobalVisibleRect(bounds))return false;Rect clip=view.getClipBounds();if(clip!=null){int[] origin=new int[2];view.getLocationOnScreen(origin);clip.offset(origin[0],origin[1]);return bounds.intersect(clip);}return true;}
 void tap(View view)throws Exception{Rect bounds=new Rect();ui(()->check(actionBounds(view,bounds),"action is visible"));long now=SystemClock.uptimeMillis();sendPointerSync(MotionEvent.obtain(now,now,MotionEvent.ACTION_DOWN,bounds.centerX(),bounds.centerY(),0));sendPointerSync(MotionEvent.obtain(now,now+30,MotionEvent.ACTION_UP,bounds.centerX(),bounds.centerY(),0));waitForIdleSync();}
 void fullSwipe(View view,boolean leading)throws Exception{
  Rect bounds=new Rect();ui(()->check(view.getGlobalVisibleRect(bounds),"full-swipe row is visible"));float x=bounds.left+bounds.width()*(leading?.15f:.85f),y=bounds.centerY(),delta=bounds.width()*(leading?.8f:-.8f);long start=SystemClock.uptimeMillis();
  sendPointerSync(MotionEvent.obtain(start,start,MotionEvent.ACTION_DOWN,x,y,0));for(int i=1;i<=12;i++){SystemClock.sleep(20);sendPointerSync(MotionEvent.obtain(start,SystemClock.uptimeMillis(),MotionEvent.ACTION_MOVE,x+delta*i/12,y,0));}sendPointerSync(MotionEvent.obtain(start,SystemClock.uptimeMillis(),MotionEvent.ACTION_UP,x+delta,y,0));waitForIdleSync();
 }
 void testFullSwipes()throws Exception{
  JSONObject before=copy(prefs);String selected=before.optString("selected");
  try{
   ui(()->{JSONObject sub=items(prefs.optJSONArray("subs")).get(0);JSONArray old=sub.optJSONArray("nodes"),next=new JSONArray();JSONObject fixture=copy(old.optJSONObject(0));put(fixture,"id","swipe-full-fixture");put(fixture,"name","WIFI | Проверка жестов");next.put(fixture);for(JSONObject n:items(old))next.put(n);put(sub,"nodes",next);put(prefs,"stars",obj());a.show(1);});
   Look.Swipe first=find(a.root,Look.Swipe.class);check(first!=null,"full-swipe fixture is present");fullSwipe(first,true);waitFor(()->prefs.optJSONObject("stars").optBoolean("swipe-full-fixture"));ui(()->{});
   Look.Swipe favorite=find(a.root,Look.Swipe.class);check(favorite.leftAction.getContentDescription().toString().contains("Убрать"),"favorite uses the crossed-star action on the next swipe");
   ui(()->favorite.allowFullDelete=false);fullSwipe(favorite,false);waitFor(()->Math.abs(favorite.content.getTranslationX()+a.dp(82))<1);check(Subscriptions.contains(items(prefs.optJSONArray("subs")).get(0),"swipe-full-fixture"),"manual-style rows reveal delete without committing a full swipe");
   ui(()->favorite.reset());waitFor(()->Math.abs(favorite.content.getTranslationX())<1);ui(()->favorite.allowFullDelete=true);fullSwipe(favorite,false);waitFor(()->!Subscriptions.contains(items(prefs.optJSONArray("subs")).get(0),"swipe-full-fixture"));ui(()->{});check(!prefs.optJSONObject("stars").optBoolean("swipe-full-fixture")&&selected.equals(prefs.optString("selected")),"full delete removes only the swiped server and its favorite marker");
  }finally{ui(()->{Data.prefs=before;save();a.show(1);});}
 }
 void testLiveCabinet()throws Exception{
  Cabinet.Reply response=Cabinet.httpsRequest("auth/me","GET",null,null);
  check(response.code==401,"real Android HTTPS transport receives the account authentication status");
  System.out.println("NOVA_CABINET_HTTPS_PASS — anonymous request only, no account credentials");
 }
 void testPingScroll()throws Exception{
  JSONObject before=copy(prefs);Net.PingTransport original=Net.pingTransport;java.util.concurrent.CountDownLatch release=new java.util.concurrent.CountDownLatch(1);AtomicInteger entered=new AtomicInteger();
  try{
   ui(()->{JSONObject first=items(items(prefs.optJSONArray("subs")).get(0).optJSONArray("nodes")).get(0);JSONArray nodes=new JSONArray();for(int i=0;i<32;i++){JSONObject n=copy(first);put(n,"id","scroll-fixture-"+i);put(n,"name","WIFI | Проверка "+i);nodes.put(n);}put(prefs,"subs",new JSONArray().put(obj("name","Проверка прокрутки","group","scroll-fixture","nodes",nodes)));prefs.remove("telegram");put(prefs,"stars",obj());a.show(1);});
   waitFor(()->a.page.getHeight()>a.scroll.getHeight());// Position the list immediately, as after a finished user scroll. fullScroll()
   // animates and would still move the viewport while a ping is being started.
   ui(()->a.scroll.scrollTo(0,a.page.getHeight()));waitFor(()->a.scroll.getScrollY()>a.dp(500));
   ScrollView list=a.scroll;LinearLayout page=a.page;int offset=list.getScrollY();
   Net.pingTransport=(node,task)->{entered.incrementAndGet();release.await(6,java.util.concurrent.TimeUnit.SECONDS);return "123 мс";};
   ui(()->{a.serversScreen.pingButtons.get("scroll-fixture-31").get(0).performClick();a.serversScreen.pingButtons.get("scroll-fixture-30").get(0).performClick();});
   waitFor(()->entered.get()==2);check(a.page==page&&a.scroll==list&&list.getScrollY()==offset,"starting two independent pings preserves the scrolled view: page="+(a.page==page)+", list="+(a.scroll==list)+", before="+offset+", after="+list.getScrollY());release.countDown();
   waitFor(()->!a.pinging.contains("scroll-fixture-31")&&!a.pinging.contains("scroll-fixture-30"));ui(()->{});
   check(a.page==page&&a.scroll==list&&list.getScrollY()==offset,"ping completion updates only buttons and never jumps to the top: before="+offset+", after="+list.getScrollY());shot("27-ping-keeps-scroll");
  }finally{release.countDown();Net.pingTransport=original;ui(()->{Data.prefs=before;save();a.show(1);});}
 }
 void testSessionUpgrade()throws Exception{
  JSONObject before=copy(prefs);Cabinet.Transport transport=Cabinet.transport;JSONObject previousUser=Cabinet.user;JSONArray previousPlans=Cabinet.plans;AtomicInteger refreshes=new AtomicInteger(),reads=new AtomicInteger();
  try{
   ui(()->{Cabinet.user=null;Cabinet.plans=new JSONArray();prefs.remove("accountCache");put(prefs,"session",obj("access_token","expired-access-fixture","refresh_token","saved-refresh-fixture","expires_at",System.currentTimeMillis()-3600000));save();});disk.submit(()->{}).get(5,java.util.concurrent.TimeUnit.SECONDS);
   ui(()->{prefs=null;init(a);Cabinet.restore();});check(Cabinet.authorized()&&Cabinet.user==null,"old encrypted session restores independently of a profile cache");
   Cabinet.transport=(path,verb,body,token)->{
    if(path.equals("auth/refresh")){refreshes.incrementAndGet();check(body.optString("refresh_token").equals("saved-refresh-fixture"),"refresh uses the persisted session credential");return new Cabinet.Reply(200,obj("access_token","renewed-access-fixture","refresh_token","saved-refresh-fixture","expires_in",3600));}
    if(path.equals("auth/me")){reads.incrementAndGet();check("renewed-access-fixture".equals(token),"expired access is refreshed before the restored profile request");return new Cabinet.Reply(200,obj("id",880,"first_name","Восстановленный профиль"));}
    return new Cabinet.Reply(200,obj("subscriptions",new JSONArray()));
   };
   Cabinet.lastProfileAttempt=0;Cabinet.reload(true);waitFor(()->!Cabinet.busy&&Cabinet.user!=null);check(refreshes.get()==1&&reads.get()==1&&Cabinet.user.optLong("id")==880,"upgraded app loads a persisted account after one refresh");
   disk.submit(()->{}).get(5,java.util.concurrent.TimeUnit.SECONDS);Cabinet.user=null;ui(()->{prefs=null;init(a);Cabinet.restore();});check(Cabinet.user!=null&&Cabinet.authorized(),"renewed profile and session survive another process-style restart");
   check(Cabinet.decodeReply(401,bytes("<html>unauthorized</html>")).code==401,"HTTP authentication status survives a non-JSON error body");
   ui(()->{put(prefs,"session",obj("access_token","expired-access-fixture","refresh_token","revoked-refresh-fixture","expires_at",1));save();});Cabinet.transport=(p,v,b,t)->new Cabinet.Reply(401,obj());
   try{Cabinet.api("auth/me");throw new AssertionError("revoked session should require login");}catch(Cabinet.Failure expected){check(expected.code.equals("session"),"revoked session has an explicit recovery state");}
   check(!Cabinet.authorized()&&Cabinet.user==null,"invalid saved session returns to sign in instead of a broken profile");
  }finally{waitFor(()->!Cabinet.busy&&!Cabinet.syncing);ui(()->{Data.prefs=before;save();Cabinet.user=previousUser;Cabinet.plans=previousPlans;Cabinet.transport=transport;Cabinet.lastProfileAttempt=0;});}
 }
 void testSubscriptionDesign()throws Exception{
  JSONObject before=copy(prefs);
  try{
   ui(()->{try{
    String[] titles={"🇫🇮 Финляндия через РФ-1","🇬🇧 Великобритания через РФ-2","🇰🇷 Южная Корея","🇫🇮 Финляндия через РФ-2","🇺🇸 США через РФ-2"};
    JSONArray nodes=new JSONArray();
    for(int i=0;i<titles.length;i++)nodes.put(Profiles.build("vless","00000000-0000-4000-8000-000000000001","fixture.example.org",443,titles[i],obj("security","reality","sni","fixture.example.org","pbk","AQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQE","type","tcp")));
    put(prefs,"subs",new JSONArray());prefs.remove("telegram");put(prefs,"stars",obj());put(prefs,"selected","");
    Net.install(obj("name","trokl.space","source","https://subscription.example.invalid/sub/abcdefgh","nodes",nodes,"download",1772722387681L,"upload",0,"total",0,"expire",2000000000L),null);
    // Screenshot data only: never request this URL or connect these nodes.
    a.show(1);
   }catch(Exception e){throw new RuntimeException(e);}});
   shot("22-subscription-design");
  }finally{ui(()->{Data.prefs=before;save();});}
 }
 void pressBack(){getUiAutomation().performGlobalAction(android.accessibilityservice.AccessibilityService.GLOBAL_ACTION_BACK);SystemClock.sleep(150);}
 void testNavigation(){
  ui(()->{a.show(0);a.settings();a.routing();a.backPage();});
  check("settings".equals(a.screen)&&"Настройки VPN".equals(a.currentPage.title),"back returns to the parent settings page");
  ui(()->a.pingSettings());
  EditText url=find(a.page,EditText.class);check(url!=null,"ping URL is editable");
  ui(()->{url.requestFocus();url.setText("https://example.org/ping");a.backPage();});
  check("https://example.org/ping".equals(prefs.optJSONObject("ping").optString("URL")),"back commits a valid URL without losing it");
  ui(()->{put(prefs.optJSONObject("ping"),"URL","https://www.gstatic.com/generate_204");save();a.backPage();});
  check(a.tab==0&&a.screen.isEmpty()&&a.backStack.isEmpty(),"back returns to VPN root");
 }
 void testRemoval()throws Exception{
  AtomicReference<JSONObject> removed=new AtomicReference<>(),kept=new AtomicReference<>();
  AtomicReference<String> selected=new AtomicReference<>();
  ui(()->{
   try{
    removed.set(prefs.getJSONArray("subs").getJSONObject(0));
    put(removed.get(),"owner",123456);put(removed.get(),"membership",25);
    JSONObject second=obj("name","Вторая подписка","nodes",Profiles.parse("vless://00000000-0000-4000-8000-000000000004@other.example.org:443?security=tls&type=tcp#Other"));
    Net.install(second,null);kept.set(second);selected.set(second.getJSONArray("nodes").getJSONObject(0).getString("id"));set("selected",selected.get());a.show(1);
   }catch(Exception e){throw new RuntimeException(e);}
  });
  ui(()->a.confirmRemoveSubscription(removed.get()));shot("13-delete-subscription-confirm");
  android.view.accessibility.AccessibilityNodeInfo cancel=getUiAutomation().getRootInActiveWindow().findAccessibilityNodeInfosByText("Отмена").get(0);
  cancel.performAction(android.view.accessibility.AccessibilityNodeInfo.ACTION_CLICK);SystemClock.sleep(250);
  check(Subscriptions.find(removed.get().optString("group"))!=null,"cancel keeps subscription");
  ui(()->a.confirmRemoveSubscription(removed.get()));SystemClock.sleep(500);
  java.util.List<android.view.accessibility.AccessibilityNodeInfo> buttons=getUiAutomation().getRootInActiveWindow().findAccessibilityNodeInfosByText("Удалить с устройства");
  check(!buttons.isEmpty(),"subscription deletion is enabled");
  buttons.get(0).performAction(android.view.accessibility.AccessibilityNodeInfo.ACTION_CLICK);
  waitFor(()->Subscriptions.find(removed.get().optString("group"))==null);
  check(Subscriptions.find(kept.get().optString("group"))!=null,"other subscription preserved");
  check(selected.get().equals(prefs.optString("selected")),"other selected server preserved");
  check(Subscriptions.hidden(123456,25,null),"deleted store subscription cannot reappear automatically");
  Cabinet.reload(true);waitFor(()->!Cabinet.busy&&!Cabinet.syncing);
  check(Subscriptions.find(removed.get().optString("group"))==null,"profile reload cannot restore deleted subscription");
  check(connectionLinks.get()==0,"deleted subscription is skipped before requesting a connection link");
  ui(()->Subscriptions.restore(123456,25,null));
  check(!Subscriptions.hidden(123456,25,null),"explicit add can restore store subscription");
 }
 void testProfileRecovery()throws Exception{
  Cabinet.Transport original=Cabinet.transport;Cabinet.Changed changed=Cabinet.changed;JSONObject before=copy(prefs);JSONObject savedUser=Cabinet.user;JSONArray savedPlans=Cabinet.plans;AtomicInteger me=new AtomicInteger();
  JSONObject person=obj("id",771,"first_name","Проверка профиля","balance_kopeks",9900);
  try{
   ui(()->{Cabinet.user=null;Cabinet.plans=new JSONArray();Cabinet.lastProfileAttempt=0;Cabinet.note="";prefs.remove("accountCache");set("session",obj("access_token","recovery_test_access","refresh_token","recovery_test_refresh","expires_at",System.currentTimeMillis()+3600000));Cabinet.changed=()->a.runOnUiThread(()->{if(a.tab==4&&a.screen.isEmpty())a.profile();});Cabinet.transport=(path,verb,body,token)->{me.incrementAndGet();throw new java.net.SocketTimeoutException();};a.show(4);});
   waitFor(()->!Cabinet.busy&&me.get()>0);SystemClock.sleep(350);ui(()->{a.profile();a.profile();});
   check(me.get()==1&&Cabinet.authorized(),"failed profile render does not restart downloads or clear the session");check(findText(a.page,"Повторить")!=null,"profile failure offers an explicit retry");shot("23-profile-retry");
   Cabinet.transport=(path,verb,body,token)->{if(path.equals("auth/me")){me.incrementAndGet();return new Cabinet.Reply(200,person);}return new Cabinet.Reply(503,obj());};
   ui(()->exactButton(a.page,"Повторить").performClick());waitFor(()->!Cabinet.busy&&Cabinet.user!=null);
   check(findText(a.page,"Проверка профиля")!=null,"successful user details are shown even when memberships fail");check(Cabinet.authorized(),"partial profile failure keeps the session");shot("24-profile-partial");
   Cabinet.user=null;Cabinet.restore();check(Cabinet.user!=null&&Cabinet.user.optLong("id")==771,"profile survives a process restart from encrypted cache");
   Cabinet.transport=(path,verb,body,token)->new Cabinet.Reply(path.equals("auth/refresh")?503:401,obj());
   try{Cabinet.api("auth/me");throw new AssertionError("refresh should fail");}catch(IOException expected){}check(Cabinet.authorized(),"temporary refresh errors never log the user out");
  }finally{ui(()->{Data.prefs=before;save();Cabinet.user=savedUser;Cabinet.plans=savedPlans;Cabinet.transport=original;Cabinet.changed=changed;Cabinet.busy=false;Cabinet.lastProfileAttempt=0;});}
 }
 void testRoutingJournal()throws Exception{
  DiagnosticsScreen.Source original=DiagnosticsScreen.source;AtomicReference<JSONArray> events=new AtomicReference<>(new JSONArray().put(obj("id",1,"flow",7,"time",1798000000000L,"version",4,"enabled",true,"host","site.example","address","203.0.113.8","port",443,"link","cellular","transport","TCP","request","TLS","route","direct","reason","default","stage","read","failed",true,"detail","timeout")).put(obj("id",2,"flow",8,"time",1798000001000L,"version",4,"enabled",true,"host","courier.push.apple.com","service","courier","link","wifi","transport","DNS/UDP","request","A","route","vpn","reason","domain","stage","dns","failed",false)));
  DiagnosticsScreen.source=new DiagnosticsScreen.Source(){public boolean active(){return true;}public Object identity(){return this;}public JSONObject read(boolean full,int action){if(action==1)events.set(new JSONArray());JSONArray rows=new JSONArray();for(JSONObject e:items(events.get()))if(action!=2||e.optString("service").equals("courier"))rows.put(e);return obj("version",4,"enabled",true,"events",rows);}};
  try{
   ui(()->a.show(2));waitFor(()->a.diagnosticsScreen.snapshot!=null);check(findText(a.page,"Версия правил")!=null,"diagnostics shows the live routing summary");shot("25-diagnostics");
   ui(()->a.routingLog());waitFor(()->a.diagnosticsScreen.visible.size()==2);
   ui(()->{Rect title=new Rect(),back=new Rect();a.topBar.getChildAt(0).getGlobalVisibleRect(title);a.topBar.getChildAt(1).getGlobalVisibleRect(back);check(back.right<=title.left,"routing journal back control never overlaps the title");});check(a.diagnosticsScreen.report().contains("site.example")&&a.diagnosticsScreen.report().contains("203.0.113.8"),"routing report carries visible names and IP");shot("26-routing-journal");
   ui(()->a.diagnosticsScreen.filters.get(2).performClick());waitFor(()->a.diagnosticsScreen.visible.size()==1);check(a.diagnosticsScreen.report().contains("courier.push.apple.com"),"DNS filter and APNs metadata survive copying");
   ui(()->a.diagnosticsScreen.pause.performClick());check(a.diagnosticsScreen.paused,"routing screen refresh can be paused without stopping capture");
   ui(()->a.diagnosticsScreen.update(true,1));waitFor(()->a.diagnosticsScreen.visible.isEmpty());check(events.get().length()==0,"routing clear updates the core without clearing the main journal");
  }finally{DiagnosticsScreen.source=original;ui(()->a.show(0));}
 }
 void testLogin()throws Exception{
  // Exercise the real client state machine against synthetic replies. No bot or subscription is contacted.
  Cabinet.Transport original=Cabinet.transport;
  AtomicInteger poll=new AtomicInteger();
  JSONObject profile=obj("id",123456,"first_name","Александр","last_name",JSONObject.NULL,"username","nova_demo","balance_kopeks",27601);
  JSONObject plan=obj("id",25,"tariff_name","Максимальный","is_active",true,"hide_subscription_link",true,"days_left",24,"device_limit",2,"traffic_used_gb",8.19,"traffic_limit_gb",400,"end_date","2027-01-21T00:00:00Z");
  Cabinet.transport=(path,verb,body,bearer)->{
   if(path.equals("auth/deeplink/request"))return new Cabinet.Reply(200,obj("token","test_ticket_123","bot_username","NovaTestBot","expires_in",300));
   if(path.equals("auth/deeplink/poll")){
    if(poll.getAndIncrement()==0)return new Cabinet.Reply(202,obj());
    return new Cabinet.Reply(200,obj("access_token","test_only_access","refresh_token","test_only_refresh","expires_in",3600,"user",profile));
   }
   if(path.equals("auth/me"))return new Cabinet.Reply(200,profile);
   if(path.equals("subscriptions"))return new Cabinet.Reply(200,obj("subscriptions",new JSONArray().put(plan)));
   if(path.startsWith("subscription/connection-link")){connectionLinks.incrementAndGet();return new Cabinet.Reply(200,obj("subscription_url","https://not-called.example.invalid/test"));}
   if(path.equals("auth/logout"))return new Cabinet.Reply(200,obj());
   throw new IOException("unexpected test request");
  };
  try{
   AtomicReference<String> opened=new AtomicReference<>();
   Cabinet.start(opened::set);waitFor(()->!Cabinet.busy&&Cabinet.pending());
   check(opened.get().startsWith("https://t.me/NovaTestBot?start=webauth_"),"validated Telegram URL");
   Cabinet.nextPoll=0;Cabinet.poll();waitFor(()->!Cabinet.polling);check(Cabinet.pending()&&!Cabinet.authorized(),"202 preserves pending login");
   Cabinet.nextPoll=0;Cabinet.poll();waitFor(()->!Cabinet.polling);
   check(Cabinet.authorized()&&!Cabinet.pending()&&Cabinet.user!=null,"200 persists valid session and opens account");
   ui(()->a.show(4));check(findText(a.root,"Александр")!=null,"native profile after Telegram confirmation");
   shot("12-account");
   testPayment(profile);
   put(plan,"hide_subscription_link",false);testRemoval();
   ui(()->Cabinet.logout());check(!Cabinet.authorized()&&Cabinet.user==null,"logout clears session");
   // A reply received after cancellation cannot recreate the session.
   Cabinet.transport=(path,verb,body,bearer)->{
    if(path.equals("auth/deeplink/request")){Cabinet.cancel();return new Cabinet.Reply(200,obj("token","stale_test_ticket","bot_username","NovaTestBot","expires_in",300));}
    return new Cabinet.Reply(200,obj());
   };
   Cabinet.start(url->{throw new AssertionError("cancelled login opened Telegram");});
   SystemClock.sleep(250);check(!Cabinet.pending()&&!Cabinet.authorized(),"cancelled challenge ignored");
  }finally{Cabinet.transport=original;}
 }
 void testPayment(JSONObject profile)throws Exception{
  Cabinet.Transport original=Cabinet.transport;AtomicInteger created=new AtomicInteger();AtomicBoolean paid=new AtomicBoolean();
  JSONObject method=obj("id","sbp","name","СБП","is_available",true,"min_amount_kopeks",100,"max_amount_kopeks",100000000,"options",new JSONArray());
  Cabinet.transport=(path,verb,body,bearer)->{
   check("test_only_access".equals(bearer),"top-up uses the existing profile session");
   if(path.equals("balance/payment-methods"))return new Cabinet.Reply(200,obj("_array",new JSONArray().put(method)));
   if(path.equals("balance/topup")){check(verb.equals("POST")&&body.optLong("amount_kopeks")==1000,"invoice request body");created.incrementAndGet();return new Cabinet.Reply(200,obj("payment_id",42,"amount_kopeks",1000,"payment_url","https://payment.example.invalid/invoice"));}
   if(path.equals("balance/pending-payments/sbp/42"))return new Cabinet.Reply(200,obj("id",42,"user_id",123456,"method","sbp","amount_kopeks",1000,"status",paid.get()?"paid":"pending","is_paid",paid.get()));
   if(path.equals("auth/me")){JSONObject who=copy(profile);put(who,"balance_kopeks",28601);return new Cabinet.Reply(200,who);}
   throw new IOException("unexpected payment fixture request");
  };
  try{
   ui(()->{a.foreground=true;TextView top=exactButton(a.root,"+  Пополнить");check(top!=null,"profile top-up button");top.performClick();});
   waitFor(()->findText(a.root,"СБП")!=null);check(a.screen.equals("topup")&&Cabinet.authorized(),"top-up does not reopen sign-in");shot("14-payment-methods");
   ui(()->((View)findText(a.root,"СБП").getParent()).performClick());waitFor(()->a.screen.equals("invoice"));
   ui(()->find(a.page,EditText.class).setText("10"));shot("15-invoice-form");
   ui(()->exactButton(a.page,"Создать счёт").performClick());shot("16-invoice-confirm");
   ui(()->exactButton(a.modal,"Отмена").performClick());check(created.get()==0,"cancelling invoice has no POST");
   ui(()->{exactButton(a.page,"Создать счёт").performClick();exactButton(a.modal,"Создать счёт").performClick();});
   waitFor(()->a.topUp.bill!=null&&!a.topUp.checking&&!a.topUp.submitting);check(created.get()==1,"one confirmed invoice is created");shot("17-invoice-pending");
   paid.set(true);ui(()->a.topUp.resume());waitFor(()->a.topUp.bill.optString("state").equals("paid")&&!a.topUp.checking);check(created.get()==1,"payment check never creates another invoice");check(a.topUp.bill.optLong("balance")==28601,"paid invoice refreshes the same owner's balance");shot("18-invoice-paid");
  }finally{Cabinet.transport=original;ui(()->{a.foreground=false;a.show(4);});}
 }
 void checkIcon()throws Exception{
  Bitmap bitmap=Bitmap.createBitmap(256,256,Bitmap.Config.ARGB_8888);ui(()->{android.graphics.drawable.Drawable icon=a.getDrawable(R.drawable.nova);icon.setBounds(0,0,256,256);icon.draw(new Canvas(bitmap));});
  int star=bitmap.getPixel(191,63),mark=bitmap.getPixel(92,66);check(Color.green(star)>200&&Color.blue(star)>220&&Color.red(star)<100,"launcher icon uses the cyan iOS star");check(Color.red(mark)>240&&Color.green(mark)>240,"launcher icon uses the white iOS N");
  File folder=new File(getTargetContext().getExternalFilesDir(null),"smoke");folder.mkdirs();try(FileOutputStream out=new FileOutputStream(new File(folder,"21-app-icon.png"))){bitmap.compress(Bitmap.CompressFormat.PNG,100,out);}bitmap.recycle();
 }
 void testJournal()throws Exception{
  JSONObject node=obj("id","fixture-node","name","Тестовый сервер","host","edge.example.org","port",443,"kind","vless","net","xhttp","security","tls");
  ui(()->{Journal.clear();Journal.record("vpn.session","Туннель запущен","ok",node,52,"attempt-test");Journal.record("ping.proxy","Таймаут","timeout",node,7000,null);a.show(3);});shot("19-journal");
  check(findText(a.page,"Экспорт TXT или JSONL")!=null,"journal export is available");
  ui(()->find(a.page,EditText.class).setText("Таймаут"));check(a.journalScreen.visible().size()==1,"journal search filters events");
  ui(()->a.journalScreen.export(a.journalScreen.visible(),true));shot("20-journal-export");
  String report=Journal.report(Journal.snapshot(),true);check(!report.contains("edge.example.org")&&!report.contains("Тестовый сервер"),"shared report hides private node identity");
  ui(()->a.backPage());check(a.journalScreen.query.equals("Таймаут"),"journal filter survives export navigation");
  String alias=Journal.alias(node);String stored=Journal.snapshot().stream().filter(e->alias.equals(e.optString("node"))).findFirst().get().optString("id");disk.submit(()->{}).get(5,java.util.concurrent.TimeUnit.SECONDS);ui(()->{prefs=null;init(a);});check(Journal.snapshot().stream().anyMatch(e->stored.equals(e.optString("id"))),"journal survives reload from encrypted storage");
  ui(()->{Journal.remove(stored);a.journalScreen.update(true);});check(Journal.snapshot().stream().filter(e->alias.equals(e.optString("node"))).count()==1,"single journal entry can be removed");
 }
}
