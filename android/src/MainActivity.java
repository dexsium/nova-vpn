package io.github.dexsium.novavpn;

import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.*;
import android.net.*;
import android.os.*;
import android.view.*;
import android.widget.*;
import android.webkit.*;
import android.text.*;
import org.json.*;
import java.util.*;
import static io.github.dexsium.novavpn.Data.*;
import static io.github.dexsium.novavpn.Art.*;

public final class MainActivity extends Activity {
 FrameLayout root,body; LinearLayout shell,nav,page; Art sky; int tab; String screen="";
 final Handler clock=new Handler(Looper.getMainLooper());
 Dashboard dashboard; Cellular cellular;
 TopUpScreen topUp;JournalScreen journalScreen;DiagnosticsScreen diagnosticsScreen;ServersScreen serversScreen;
 ConnectivityManager.NetworkCallback pathObserver;
 boolean foreground,profileUnlocked,prompting;
 FrameLayout modal,topBar;Look.Swipe openSwipe;
 ScrollView scroll;
 View topFade;
 TextView largeHeading,compactHeading;
 static final class Page{final String title;final Runnable draw;int offset;Page(String title,Runnable draw){this.title=title;this.draw=draw;}}
 final ArrayDeque<Page> backStack=new ArrayDeque<>();
 Page currentPage;

 final Set<String> refreshing=new HashSet<>(),deleting=new HashSet<>();
 final Map<String,Net.PingTask> pingTasks=new HashMap<>();
 final Set<String> pinging=new HashSet<>(); final Map<String,String> results=new HashMap<>();
 Runnable tick=new Runnable(){public void run(){if(foreground){if(screen.isEmpty()&&tab==0)refreshHome();if(screen.isEmpty()&&tab==3&&journalScreen!=null)journalScreen.update(false);if(tab==4&&screen.isEmpty()&&Cabinet.pending())Cabinet.poll();if(diagnosticsScreen!=null)diagnosticsScreen.tick();}clock.postDelayed(this,1000);}};
 int dp(float v){return (int)(v*getResources().getDisplayMetrics().density+.5f);}
 @Override public void onCreate(Bundle b){
  super.onCreate(b);getWindow().setStatusBarColor(0xff050b20);getWindow().setNavigationBarColor(0xff050b20);
  try{Net.initApp(this);}catch(Exception e){new AlertDialog.Builder(this).setMessage("Не удалось открыть защищённые данные Nova").setPositiveButton("Закрыть",(d,w)->finish()).show();return;}
  Journal.init(this);root=new FrameLayout(this);sky=new Art(this,"sky",0);root.addView(sky,new FrameLayout.LayoutParams(-1,-1));
  shell=new LinearLayout(this);shell.setOrientation(1);root.addView(shell,new FrameLayout.LayoutParams(-1,-1));
  root.setOnApplyWindowInsetsListener((v,in)->{v.setPadding(in.getSystemWindowInsetLeft(),in.getSystemWindowInsetTop(),in.getSystemWindowInsetRight(),in.getSystemWindowInsetBottom());return in;});
  body=new FrameLayout(this);shell.addView(body,new LinearLayout.LayoutParams(-1,0,1));
  nav=new LinearLayout(this);shell.addView(nav,new LinearLayout.LayoutParams(-1,dp(72)));setContentView(root);
  cellular=new Cellular(this);pathObserver=new ConnectivityManager.NetworkCallback(){@Override public void onAvailable(Network n){Journal.pathChanged();}@Override public void onLost(Network n){Journal.pathChanged();}@Override public void onCapabilitiesChanged(Network n,NetworkCapabilities cap){Journal.pathChanged();}};getSystemService(ConnectivityManager.class).registerDefaultNetworkCallback(pathObserver);
  Cabinet.changed=()->runOnUiThread(()->{if(!isFinishing()&&foreground&&tab==4&&screen.isEmpty())profile();});
  show(0);clock.post(tick);
  if(prefs.optBoolean("autoConnect")&&selected()!=null&&Vpn.state==Vpn.OFF&&VpnService.prepare(this)==null)startVpn();
  work.execute(()->{try{JSONObject n=Net.telegram();set("telegram",n);runOnUiThread(()->{if(tab==1&&screen.isEmpty())servers();});}catch(Exception e){log("Сервер Telegram · не удалось обновить");}});
  if(Build.VERSION.SDK_INT>=33&&checkSelfPermission("android.permission.POST_NOTIFICATIONS")!=PackageManager.PERMISSION_GRANTED)
   requestPermissions(new String[]{"android.permission.POST_NOTIFICATIONS"},41);
 }
 @Override protected void onResume(){super.onResume();foreground=true;if(cellular!=null&&tab==0&&screen.isEmpty())refreshHome();if(tab==4){if(Cabinet.authorized()&&prefs.optBoolean("profileProtected")&&!profileUnlocked||screen.isEmpty())profile();if(screen.isEmpty()&&Cabinet.authorized()&&(!prefs.optBoolean("profileProtected")||profileUnlocked))Cabinet.reload(false);if(topUp!=null)topUp.resume();}}
 @Override protected void onPause(){foreground=false;closeOverlay();if(cellular!=null)cellular.stop();if(tab==4&&Cabinet.authorized()&&prefs.optBoolean("profileProtected")){profileUnlocked=false;body.removeAllViews();TextView lock=text("Профиль защищён",20,GRAY);lock.setGravity(Gravity.CENTER);body.addView(lock);}super.onPause();}
 @Override public void onDestroy(){clock.removeCallbacksAndMessages(null);Cabinet.changed=null;if(cellular!=null)cellular.stop();if(pathObserver!=null)try{getSystemService(ConnectivityManager.class).unregisterNetworkCallback(pathObserver);}catch(Exception ignored){}super.onDestroy();}
 TextView text(String s,float size,int color){
  TextView v=new TextView(this);v.setIncludeFontPadding(false);v.setText(s);v.setTextSize(size);v.setTextColor(color);v.setGravity(Gravity.CENTER_VERTICAL);return v;
 }
 TextView strong(String s,float size){TextView v=text(s,size,WHITE);v.setTypeface(null,Typeface.BOLD);return v;}
 GradientDrawable bg(int fill,int line,int radius){
  GradientDrawable d=new GradientDrawable(GradientDrawable.Orientation.TL_BR,new int[]{fill,fill==0x00202d54?0x00202d54:fill});
  d.setCornerRadius(dp(radius));if(line!=0)d.setStroke(dp(.7f),line);return d;
 }
 LinearLayout vertical(){LinearLayout v=new LinearLayout(this);v.setOrientation(1);return v;}
 void gap(LinearLayout v,int h){v.addView(new View(this),new LinearLayout.LayoutParams(1,dp(h)));}
 TextView button(String s,Runnable action){
  TextView b=text(s,16,BLUE);b.setGravity(Gravity.CENTER);b.setPadding(dp(13),dp(12),dp(13),dp(12));
  b.setBackground(bg(0x30202d54,0xff7484bb,12));b.setOnClickListener(v->action.run());return b;
 }
 LinearLayout card(LinearLayout parent){
  LinearLayout c=vertical();c.setPadding(dp(16),dp(14),dp(16),dp(14));c.setBackground(new Visuals.Glass(this,dp(17),0));
  LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-1,-2);lp.bottomMargin=dp(12);parent.addView(c,lp);return c;
 }
 void heading(String name,boolean back){
  TextView h=strong(name,screen.startsWith("account-")||screen.equals("invoice")?28:34);h.setPadding(dp(screen.equals("ping")?6:tab==4&&screen.isEmpty()?0:4),dp(6),0,dp(14));h.setMinHeight(dp(58));h.setMaxLines(3);
  page.addView(h,new LinearLayout.LayoutParams(-1,-2));attachHeading(name,h,back);
 }
 void attachHeading(String name,View heading,boolean back){
  if(heading instanceof TextView)largeHeading=(TextView)heading;else largeHeading=null;
  if(topBar==null)return;
  topBar.removeAllViews();
  compactHeading=strong(name,17);compactHeading.setGravity(Gravity.CENTER);compactHeading.setSingleLine(true);compactHeading.setEllipsize(android.text.TextUtils.TruncateAt.END);compactHeading.setAlpha(0);
  FrameLayout.LayoutParams center=new FrameLayout.LayoutParams(-1,-1);center.setMargins(dp(back?(screen.equals("route-log")?44:80):16),0,dp(back?(screen.equals("route-log")?44:80):16),0);topBar.addView(compactHeading,center);
  if(back){
   String previous=backStack.isEmpty()?(tab==4?"Профиль":tab==2?"Диагностика":"VPN"):backStack.peekLast().title;
   TextView button=flat(screen.equals("ping")||screen.equals("route-log")?"‹":"‹ "+previous,()->backPage());button.setSingleLine(true);button.setMaxWidth(dp(80));button.setEllipsize(android.text.TextUtils.TruncateAt.END);button.setGravity(Gravity.LEFT|Gravity.CENTER_VERTICAL);button.setTextSize(screen.equals("ping")?28:17);button.setPadding(dp(6),0,dp(8),0);
   FrameLayout.LayoutParams lp=new FrameLayout.LayoutParams(-2,-1,Gravity.LEFT);
   if(screen.equals("ping")){button.setGravity(Gravity.CENTER);button.setBackground(bg(0x17ffffff,0,20));lp.width=dp(32);lp.height=dp(32);lp.gravity=Gravity.LEFT|Gravity.CENTER_VERTICAL;lp.leftMargin=dp(16);}
   topBar.addView(button,lp);
  }
  topBar.setContentDescription(name);
 }
 void base(boolean scrolling){
  body.removeAllViews();scroll=null;topBar=null;compactHeading=null;largeHeading=null;topFade=null;
  sky.scene=screen.equals("profile-settings")?5:screen.equals("ping")?6:tab==1?1:tab==4&&Cabinet.authorized()?4:0;sky.invalidate();
  page=vertical();page.setPadding(dp(16),dp(6),dp(16),dp(24));
  if(scrolling){
   ScrollView sc=new ScrollView(this);scroll=sc;sc.setFillViewport(true);sc.setVerticalScrollBarEnabled(false);sc.setClipToPadding(false);sc.addView(page);
   FrameLayout.LayoutParams content=new FrameLayout.LayoutParams(-1,-1);content.topMargin=dp(44);body.addView(sc,content);
   topFade=new View(this);topFade.setBackground(new GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM,new int[]{0xee050815,0x00050815}));topFade.setAlpha(0);
   FrameLayout.LayoutParams fade=new FrameLayout.LayoutParams(-1,dp(24),Gravity.TOP);fade.topMargin=dp(44);body.addView(topFade,fade);
   topBar=new FrameLayout(this);body.addView(topBar,new FrameLayout.LayoutParams(-1,dp(44),Gravity.TOP));
   sc.setOnScrollChangeListener((v,x,y,ox,oy)->{if(topFade!=null)topFade.setAlpha(Math.min(1,y/(float)dp(16)));if(topBar!=null)topBar.setBackgroundColor(y>0?0xed050815:Color.TRANSPARENT);if(compactHeading!=null)compactHeading.setAlpha(y>(largeHeading!=null?largeHeading.getBottom():dp(70))?1:0);});
  }else body.addView(page,new FrameLayout.LayoutParams(-1,-1));
 }
 void openPage(String title,Runnable draw){
  View focused=getCurrentFocus();if(focused!=null)focused.clearFocus();
  if(currentPage!=null){if(scroll!=null)currentPage.offset=scroll.getScrollY();backStack.addLast(currentPage);}
  currentPage=new Page(title,draw);draw.run();
 }
 void backPage(){
  View focused=getCurrentFocus();if(focused!=null)focused.clearFocus();
  if(backStack.isEmpty()){show(tab);return;}
  currentPage=backStack.removeLast();currentPage.draw.run();if(scroll!=null){int saved=currentPage.offset;scroll.post(()->{if(scroll!=null)scroll.scrollTo(0,saved);});}
 }
 void show(int t){
  tab=t;screen="";backStack.clear();currentPage=new Page(new String[]{"VPN","Серверы","Диагностика","Журнал","Профиль"}[t],()->renderRoot(t));
  closeOverlay();getWindow().clearFlags(WindowManager.LayoutParams.FLAG_SECURE);if(t==4&&Cabinet.authorized()&&prefs.optBoolean("profileProtected"))getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
  drawNav();renderRoot(t);
  if(t==4&&Cabinet.authorized()&&(!prefs.optBoolean("profileProtected")||profileUnlocked))Cabinet.reload(false);
 }
 void renderRoot(int t){screen="";switch(t){case 0:home();break;case 1:servers();break;case 2:diagnostics();break;case 3:journal();break;case 4:profile();break;}}
 void drawNav(){
  nav.removeAllViews();boolean servers=false;
  LinearLayout.LayoutParams host=new LinearLayout.LayoutParams(-1,dp(servers?57:64));
  if(!servers)host.setMargins(dp(9),dp(5),dp(9),dp(2));nav.setLayoutParams(host);
  nav.setPadding(servers?0:dp(3),servers?0:dp(2),servers?0:dp(3),servers?0:dp(2));
  nav.setBackground(servers?new android.graphics.drawable.ColorDrawable(0xff0a132b):Look.dock(this));
  String[] names={"VPN","Серверы","Диагностика","Журнал","Профиль"},icons={"power","servers","ping","log","profile"};
  for(int i=0;i<5;i++){
   final int index=i;FrameLayout cell=new FrameLayout(this);
   if(servers){View rule=new View(this);rule.setBackgroundColor(i==tab?Visuals.SERVER_MINT:Look.RULE);cell.addView(rule,new FrameLayout.LayoutParams(i==tab?dp(32):-1,i==tab?dp(2.5f):1,Gravity.TOP|Gravity.CENTER_HORIZONTAL));}
   LinearLayout item=vertical();item.setGravity(Gravity.CENTER);item.setPadding(0,dp(3),0,0);
   if(!servers&&i==tab){GradientDrawable selected=new GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM,new int[]{0x338aabff,0x175856d6});selected.setCornerRadius(dp(60));item.setBackground(selected);}
   int tone=i==tab?(servers?Visuals.SERVER_MINT:BLUE):0xc7ffffff;
   Art icon=new Art(this,icons[i],tone);item.addView(icon,new LinearLayout.LayoutParams(dp(servers?20:22),dp(servers?20:22)));
   gap(item,5);TextView label=text(names[i],10.5f,tone);label.setGravity(Gravity.CENTER);label.setMaxLines(1);label.setAutoSizeTextTypeUniformWithConfiguration(8,11,1,android.util.TypedValue.COMPLEX_UNIT_SP);if(tab==i)label.setTypeface(null,Typeface.BOLD);
   item.addView(label,new LinearLayout.LayoutParams(-1,dp(16)));
   FrameLayout.LayoutParams il=new FrameLayout.LayoutParams(-1,-1);if(!servers)il.setMargins(0,dp(3),0,dp(3));cell.addView(item,il);
   cell.setOnClickListener(v->show(index));cell.setContentDescription(names[i]);cell.setSelected(tab==i);nav.addView(cell,new LinearLayout.LayoutParams(0,-1,1));
  }
 }
 void home(){dashboard=new Dashboard(this);dashboard.draw();}
 void refreshHome(){if(dashboard!=null)dashboard.refresh();}
 static String amount(long v){return v>=1000000000?String.format(new Locale("ru","RU"),"%.2f ГБ",v/1e9):v>=1000000?String.format(new Locale("ru","RU"),"%.2f МБ",v/1e6):String.format(new Locale("ru","RU"),"%.1f КБ",v/1e3);}
 void connect(){
  if(Vpn.state!=Vpn.OFF){startService(new Intent(this,Vpn.class).setAction("stop"));return;}
  if(selected()==null){show(1);return;}
  Intent grant=VpnService.prepare(this);if(grant!=null)startActivityForResult(grant,10);else startVpn();
 }
 void startVpn(){startForegroundService(new Intent(this,Vpn.class).setAction("start"));}
 @Override protected void onActivityResult(int request,int result,Intent data){
  super.onActivityResult(request,result,data);
  if(request==10&&result==RESULT_OK)startVpn();
  if((request==20||request==21)&&result==RESULT_OK&&data!=null)work.execute(()->{
   try{String input=request==21?data.getStringExtra("value"):txt(read(getContentResolver().openInputStream(data.getData()),4194304));importInput(input,null);}
   catch(Exception e){runOnUiThread(()->notice("Не удалось открыть файл","Выберите файл подписки или Xray JSON."));}
  });
 }
 void importInput(String s,JSONObject prev){
  work.execute(()->{
   try{JSONObject sub=Net.fetch(s.trim());Net.install(sub,prev);if(prev==null)Subscriptions.restoreSource(sub.optString("source"));runOnUiThread(()->show(1));}
   catch(Exception e){log("Импорт подписки · "+SubscriptionError.summary(e));runOnUiThread(()->notice("Не удалось добавить подписку",SubscriptionError.message(e)));}
  });
 }
 void notice(String t,String message){
  LinearLayout c=vertical();c.setPadding(dp(20),dp(20),dp(20),dp(15));c.setBackground(new Dialogs.Surface(this));
  LinearLayout title=new LinearLayout(this);title.setGravity(Gravity.CENTER_VERTICAL);Art icon=new Art(this,"warning",0xffffcc80);icon.setPadding(dp(8),dp(8),dp(8),dp(8));icon.setBackground(bg(0x20ffffff,0x446d8ebc,9));LinearLayout.LayoutParams il=new LinearLayout.LayoutParams(dp(42),dp(42));il.rightMargin=dp(14);title.addView(icon,il);title.addView(strong(t,20),new LinearLayout.LayoutParams(0,-2,1));c.addView(title);
  gap(c,14);c.addView(text(message,15,Look.SECONDARY));gap(c,19);c.addView(primary("Понятно",()->closeOverlay()));overlay(c);
 }
 void servers(){
  int offset=tab==1&&screen.isEmpty()&&scroll!=null&&serversScreen!=null&&serversScreen.target==page?scroll.getScrollY():0;
  serversScreen=new ServersScreen(this);serversScreen.draw();
  ScrollView view=scroll;if(offset>0)view.post(()->{if(scroll==view)view.scrollTo(0,offset);});
 }
 void updateServerPing(String id){if(tab==1&&screen.isEmpty()&&serversScreen!=null)serversScreen.updatePing(id);}
 void nodeMenu(JSONObject n){
  boolean star=prefs.optJSONObject("stars").optBoolean(n.optString("id"));
  Dialogs.menu(this,ServersScreen.name(n),new String[]{star?"Убрать из избранного":"Добавить в избранное","Удалить сервер"},-1,index->{if(index==0){put(prefs.optJSONObject("stars"),n.optString("id"),!star);save();servers();}else confirmDelete(n);});
 }
 void subscriptionMenu(JSONObject sub){
  Dialogs.menu(this,sub.optString("name"),new String[]{"DNS и правила из JSON · "+(sub.optBoolean("providerRules",true)?"вкл":"выкл"),"Проверить все серверы","Удалить подписку"},-1,index->{
   if(index==0){boolean on=!sub.optBoolean("providerRules",true);put(sub,"providerRules",on);for(JSONObject n:items(sub.optJSONArray("nodes")))put(n,"providerRules",on);save();}
   if(index==1)for(JSONObject n:items(sub.optJSONArray("nodes")))measure(n,null);
   if(index==2)confirmRemoveSubscription(sub);
  });
 }
 void add(){
  Dialog dialog=new Dialog(this);ScrollView sc=new ScrollView(this);LinearLayout content=vertical();content.setPadding(dp(16),dp(11),dp(16),dp(28));content.setBackground(new Visuals.Sheet(this));sc.addView(content);sc.setFillViewport(true);sc.setVerticalScrollBarEnabled(false);
  View grip=new View(this);grip.setBackground(bg(0xff404d73,0,4));LinearLayout.LayoutParams gp=new LinearLayout.LayoutParams(dp(36),dp(5.5f));gp.gravity=Gravity.CENTER;gp.bottomMargin=dp(8);content.addView(grip,gp);
  LinearLayout header=new LinearLayout(this);header.setGravity(Gravity.CENTER_VERTICAL);header.addView(strong("Новая подписка",26),new LinearLayout.LayoutParams(0,dp(54),1));header.addView(flat("Закрыть",()->dialog.dismiss()));content.addView(header);gap(content,21);
  content.addView(text("ССЫЛКА ПОДПИСКИ, УЗЛА ИЛИ XRAY JSON",13,GRAY));gap(content,10);
  LinearLayout field=new LinearLayout(this);field.setGravity(Gravity.CENTER_VERTICAL);field.setBackground(bg(0x0effffff,0x6b9ca6c2,10));field.setPadding(0,0,dp(7),0);
  Art link=new Art(this,"link",BLUE);link.setPadding(dp(11),dp(9),dp(11),dp(9));field.addView(link,new LinearLayout.LayoutParams(dp(45),dp(44)));View separator=new View(this);separator.setBackgroundColor(0x479ca6c2);field.addView(separator,new LinearLayout.LayoutParams(Math.max(1,dp(.7f)),dp(22)));
  EditText input=new EditText(this);input.setInputType(android.text.InputType.TYPE_CLASS_TEXT|android.text.InputType.TYPE_TEXT_FLAG_MULTI_LINE|android.text.InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);input.setMinLines(1);input.setMaxLines(5);input.setTextColor(WHITE);input.setTextSize(15);input.setHint("https://… или olcrtc://…");input.setHintTextColor(0x69ffffff);input.setBackgroundColor(Color.TRANSPARENT);input.setPadding(dp(11),dp(10),dp(4),dp(10));input.setMinHeight(dp(45));field.addView(input,new LinearLayout.LayoutParams(0,-2,1));
  TextView paste=flat("Вставить",()->{android.content.ClipboardManager cb=(android.content.ClipboardManager)getSystemService(CLIPBOARD_SERVICE);if(cb.hasPrimaryClip())input.setText(cb.getPrimaryClip().getItemAt(0).coerceToText(this));});paste.setTextSize(13);paste.setPadding(dp(5),0,0,0);field.addView(paste);content.addView(field);
  gap(content,18);TextView submit=primary("Добавить подписку",()->{dialog.dismiss();importInput(input.getText().toString(),null);});submit.setAlpha(.45f);submit.setEnabled(false);content.addView(submit);
  input.addTextChangedListener(new TextWatcher(){public void beforeTextChanged(CharSequence s,int st,int c,int af){}public void onTextChanged(CharSequence s,int st,int before,int count){boolean valid=!s.toString().trim().isEmpty();submit.setEnabled(valid);submit.setAlpha(valid?1:.45f);}public void afterTextChanged(Editable e){}});
  gap(content,18);LinearLayout privacy=new LinearLayout(this);privacy.setGravity(Gravity.TOP);Art lock=new Art(this,"lock",GRAY);LinearLayout.LayoutParams lockLayout=new LinearLayout.LayoutParams(dp(16),dp(20));lockLayout.rightMargin=dp(16);privacy.addView(lock,lockLayout);privacy.addView(text("Ссылка может содержать ключ доступа. Не показывайте её посторонним.",13,0xd1ffffff),new LinearLayout.LayoutParams(0,-2,1));content.addView(privacy);gap(content,30);
  content.addView(text("ДРУГИЕ СПОСОБЫ",13,GRAY));gap(content,9);LinearLayout options=card(content);options.setBackground(bg(0xe01f2940,0x739ca6c2,10));options.setPadding(dp(16),0,dp(16),0);
  Look.method(this,options,"Подключение olcRTC","camera",()->{input.setHint("olcrtc://…");input.requestFocus();});Look.line(options,0);
  Look.method(this,options,"Открыть файл","file",()->{dialog.dismiss();startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*").addCategory(Intent.CATEGORY_OPENABLE),20);});Look.line(options,0);
  Look.method(this,options,"Сканировать QR","qr",()->{dialog.dismiss();startActivityForResult(new Intent(this,Scanner.class),21);});
  dialog.setContentView(sc);Window w=dialog.getWindow();if(w!=null){w.setBackgroundDrawableResource(android.R.color.transparent);w.setGravity(Gravity.BOTTOM);w.setDimAmount(.5f);w.addFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);w.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE);}
  dialog.show();if(w!=null)w.setLayout(-1,(int)(getResources().getDisplayMetrics().heightPixels*.91));
 }
 void settings(){openPage("Настройки VPN",()->new SettingsScreen(this).vpn());}
 void profileSettings(){openPage("Настройки",()->new SettingsScreen(this).profile());}
 void routing(){openPage("Маршрутизация",()->routingBody());}
 void routingBody(){
  screen="routing";base(true);heading("Маршрутизация",true);JSONObject r=prefs.optJSONObject("rules");
  LinearLayout enabledPanel=listPanel();LinearLayout enabledRow=Look.row(this,enabledPanel,"Белый список VPN",null,null,null);Switch enabled=new Look.Toggle(this);enabled.setChecked(r.optBoolean("enabled"));enabledRow.addView(enabled);
  enabled.setOnCheckedChangeListener((b,on)->{put(r,"enabled",on);put(r,"version",System.currentTimeMillis());save();notice("Маршрутизация","Правила применятся при следующем подключении VPN.");});
  TextView info=text("Домены и IP-адреса из списка открываются через VPN. Остальной трафик идёт напрямую.\n\nПри выключенном списке применяются правила подписки, если они разрешены. Изменения вступят в силу при следующем подключении.",13,GRAY);info.setPadding(dp(4),0,dp(4),dp(20));page.addView(info);
  for(String kind:new String[]{"domains","ips"}){
   LinearLayout group=listPanel();Look.row(this,group,kind.equals("domains")?"Домены":"IP и подсети",kind.equals("domains")?"globe":"servers",String.valueOf(r.optJSONArray(kind).length()),()->editRules(kind));
  }
  LinearLayout journal=listPanel();Look.row(this,journal,"Журнал маршрутизации","log",null,()->routingLog());
 }
 LinearLayout listPanel(){LinearLayout panel=card(page);panel.setBackground(bg(0x14ffffff,0,10));panel.setPadding(dp(16),0,dp(16),0);return panel;}
 void editRules(String kind){
  JSONArray current=prefs.optJSONObject("rules").optJSONArray(kind);StringBuilder s=new StringBuilder();for(int i=0;i<current.length();i++)s.append(current.optString(i)).append('\n');
  EditText edit=new EditText(this);edit.setText(s.toString());edit.setTextColor(WHITE);edit.setTextSize(13);edit.setMinLines(6);edit.setMaxLines(15);
  LinearLayout dialog=Dialogs.panel(this,kind.equals("domains")?"Домены":"IP и подсети",null);dialog.addView(edit);Dialogs.actions(this,dialog,"Сохранить",false,()->{
   try{JSONObject result=new JSONObject(txt(control.Control.routeList(bytes(obj("Kind",kind,"Text",edit.getText().toString())))));
    if(result.optJSONArray("issues").length()>0){notice("Проверьте список",result.optJSONArray("issues").toString());return;}
    JSONObject rules=copy(prefs.optJSONObject("rules"));put(rules,kind,result.getJSONArray("values"));put(rules,"version",System.currentTimeMillis());
    if(!control.Control.validateRules(bytes(rules)))throw new Exception();set("rules",rules);
   }catch(Exception e){notice("Не удалось сохранить","Проверьте формат доменов и IP.");}
  });overlay(dialog);
 }
 void pingSettings(){openPage("Настройки пинга",()->new SettingsScreen(this).ping());}
 void diagnostics(){if(diagnosticsScreen==null)diagnosticsScreen=new DiagnosticsScreen(this);diagnosticsScreen.drawSummary();}
 void routingLog(){openPage("Журнал маршрутизации",()->routingLogBody());}
 void routingLogBody(){if(diagnosticsScreen==null)diagnosticsScreen=new DiagnosticsScreen(this);diagnosticsScreen.drawJournal();}
 void journal(){if(journalScreen==null)journalScreen=new JournalScreen(this);journalScreen.draw();}
 void topUp(){if(topUp==null||!topUp.valid())topUp=new TopUpScreen(this);topUp.open();}
 void profile(){new AccountScreen(this).draw();}
 TextView flat(String title,Runnable run){TextView t=text(title,15,BLUE);t.setGravity(Gravity.CENTER);t.setMinHeight(dp(44));t.setPadding(dp(10),dp(6),dp(10),dp(6));t.setOnClickListener(v->run.run());return t;}
 TextView primary(String title,Runnable run){
  TextView t=strong(title,16);t.setGravity(Gravity.CENTER);t.setPadding(dp(12),dp(12),dp(12),dp(12));t.setMinHeight(dp(45));
  GradientDrawable fill=new GradientDrawable(GradientDrawable.Orientation.TL_BR,new int[]{0xff586eff,0xff707dff});fill.setCornerRadius(dp(11));fill.setStroke(1,0x9996afff);t.setBackground(fill);t.setOnClickListener(v->run.run());return t;
 }
 void overlay(LinearLayout content){
  closeOverlay();modal=new FrameLayout(this);modal.setBackgroundColor(0x94000000);modal.setClickable(true);modal.setOnClickListener(v->closeOverlay());content.setClickable(true);
  int width=Math.min(dp(328),getResources().getDisplayMetrics().widthPixels-dp(44));
  FrameLayout.LayoutParams lp=new FrameLayout.LayoutParams(width,-2,Gravity.CENTER);lp.topMargin=dp(12);lp.bottomMargin=dp(12);modal.addView(content,lp);root.addView(modal,new FrameLayout.LayoutParams(-1,-1));content.setElevation(dp(15));
 }
 void closeOverlay(){if(modal!=null){root.removeView(modal);modal=null;}}
 void refreshSubscription(JSONObject sub,Look.Action button){
  String group=sub.optString("group");if(!refreshing.add(group))return;button.border.busy(true);
  work.execute(()->{
   try{JSONObject updated=Net.fetch(sub.getString("source"));runOnUiThread(()->{try{
    if(sub.has("owner"))put(updated,"owner",sub.optLong("owner"));if(sub.has("membership"))put(updated,"membership",sub.optLong("membership"));Net.install(updated,sub);
   }catch(Exception e){notice("Не удалось обновить подписку",SubscriptionError.message(new SubscriptionError("storage")));}finally{refreshing.remove(group);button.border.busy(false);if(tab==1&&screen.isEmpty())servers();}});}
   catch(Exception e){runOnUiThread(()->{refreshing.remove(group);button.border.busy(false);notice("Не удалось обновить подписку",SubscriptionError.message(e));});}
  });
 }
 void measure(JSONObject n,Look.Action button){
  String id=n.optString("id");Net.PingTask existing=pingTasks.get(id);
  if(existing!=null){existing.stop();return;}
  if(!pinging.add(id))return;Net.PingTask task=new Net.PingTask();pingTasks.put(id,task);if(button!=null)button.loading(true);updateServerPing(id);
  long started=SystemClock.elapsedRealtime();String attempt=id();String method=prefs.optJSONObject("ping").optString("Method");String stage=method.equals("ICMP")?"ping.icmp":method.equals("TCP")?"ping":"ping.proxy";Journal.record(stage,"Проверка началась","started",n,0,attempt);
  Net.pings.execute(()->{String value;try{value=Net.pingTransport.measure(n,task);}catch(Exception e){value=PingResult.failure(e,task.cancelled);}
   String result=task.cancelled?"Отменено":value;Journal.record(stage,result.endsWith("мс")?"Контрольный ответ получен":result,result.endsWith("мс")?"ok":result.equals("Таймаут")?"timeout":task.cancelled?"cancelled":"failed",n,SystemClock.elapsedRealtime()-started,attempt);
   runOnUiThread(()->{pinging.remove(id);pingTasks.remove(id);results.put(id,result);if(button!=null)button.result(result,prefs.optJSONObject("ping").optString("Display").equals("icon"));updateServerPing(id);});
  });
 }
 void selectNode(JSONObject n){
  String id=n.optString("id");
  if(Vpn.state==Vpn.ON&&!id.equals(prefs.optString("selected"))){
   Dialogs.confirm(this,"Переключиться на "+ServersScreen.name(n)+"?","Во время переподключения трафик может идти вне VPN.","Переключить",false,()->{
    set("selected",id);startService(new Intent(this,Vpn.class).setAction("stop"));show(0);Runnable restart=new Runnable(){public void run(){if(Vpn.state==Vpn.OFF)startVpn();else clock.postDelayed(this,250);}};clock.postDelayed(restart,250);
   });return;
  }set("selected",id);show(0);
 }
 void confirmDelete(JSONObject n){Dialogs.confirm(this,"Удалить сервер?",ServersScreen.name(n),"Удалить",true,()->removeServer(n));}
 void removeServer(JSONObject n){
  String id=n.optString("id");
  if(Vpn.state!=Vpn.OFF&&Vpn.current!=null&&id.equals(Vpn.current.optString("id"))){servers();notice("Сервер используется","Сначала отключите VPN на этом сервере.");return;}
  Net.PingTask task=pingTasks.get(id);if(task!=null)task.stop();results.remove(id);
  for(JSONObject sub:items(prefs.optJSONArray("subs"))){JSONArray nodes=sub.optJSONArray("nodes");for(int i=nodes.length()-1;i>=0;i--)if(id.equals(nodes.optJSONObject(i).optString("id")))nodes.remove(i);}
  if(id.equals(prefs.optString("selected")))prefs.remove("selected");prefs.optJSONObject("stars").remove(id);save();servers();
 }
 void confirmRemoveSubscription(JSONObject sub){
  if(Subscriptions.find(sub.optString("group"))==null)return;
  Dialogs.confirm(this,"Удалить подписку?","Подписка и её серверы будут удалены только из Nova. Если VPN использует эту подписку, он будет отключён. Аккаунт и подписка у провайдера сохранятся.","Удалить с устройства",true,()->removeSubscription(sub));
 }
 void removeSubscription(JSONObject sub){
  String group=sub.optString("group");if(!deleting.add(group))return;
  if(Subscriptions.find(group)==null){deleting.remove(group);return;}
  for(JSONObject n:items(sub.optJSONArray("nodes"))){Net.PingTask task=pingTasks.get(n.optString("id"));if(task!=null)task.stop();}
  boolean uses=Vpn.state!=Vpn.OFF&&Vpn.current!=null&&Subscriptions.contains(sub,Vpn.current.optString("id"));
  if(uses)startService(new Intent(this,Vpn.class).setAction("stop"));
  long deadline=SystemClock.elapsedRealtime()+12000;
  Runnable finish=new Runnable(){public void run(){
   if(uses&&Vpn.state!=Vpn.OFF){
    if(SystemClock.elapsedRealtime()<deadline){clock.postDelayed(this,150);return;}
    deleting.remove(group);notice("Подписка сохранена","VPN ещё отключается. Повторите удаление после отключения.");return;
   }
   for(JSONObject n:items(sub.optJSONArray("nodes"))){String id=n.optString("id");results.remove(id);pinging.remove(id);}
   Subscriptions.remove(group);deleting.remove(group);if(tab==1&&screen.isEmpty())servers();
  }};finish.run();
 }
 void web(String url){
  screen="cabinet";body.removeAllViews();LinearLayout box=vertical();body.addView(box);box.addView(button("‹  Вернуться в Nova",()->show(tab)));
  WebView w=new WebView(this);w.setBackgroundColor(0xff060b1e);w.getSettings().setJavaScriptEnabled(true);w.getSettings().setDomStorageEnabled(true);w.getSettings().setAllowFileAccess(false);w.getSettings().setAllowContentAccess(false);w.getSettings().setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
  w.setWebViewClient(new WebViewClient(){@Override public boolean shouldOverrideUrlLoading(WebView view,WebResourceRequest req){Uri u=req.getUrl();if("https".equals(u.getScheme())&&u.getHost()!=null&&u.getHost().equals(Uri.parse(Net.home).getHost()))return false;try{startActivity(new Intent(Intent.ACTION_VIEW,u));}catch(Exception e){}return true;}});
  box.addView(w,new LinearLayout.LayoutParams(-1,0,1));w.loadUrl(url);
 }
 @Override public void onBackPressed(){if(modal!=null){closeOverlay();return;}if(!screen.isEmpty())backPage();else if(tab!=0)show(0);else super.onBackPressed();}
}
