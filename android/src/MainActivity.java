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
 FrameLayout root,body; LinearLayout shell,nav,page; int tab; String screen="";
 final Handler clock=new Handler(Looper.getMainLooper());
 TextView status,timer,title,traffic,bs; Art orb;
 long bsChecked; boolean bsBusy; Network bsNetwork;
 String bsDetail="Проверка сотовой сети ещё не выполнена";
 final Set<String> pinging=new HashSet<>(); final Map<String,String> results=new HashMap<>();
 Runnable tick=new Runnable(){public void run(){if(screen.isEmpty()&&tab==0)refreshHome();clock.postDelayed(this,1000);}};
 int dp(float v){return (int)(v*getResources().getDisplayMetrics().density+.5f);}
 @Override public void onCreate(Bundle b){
  super.onCreate(b);getWindow().setStatusBarColor(0xff050b20);getWindow().setNavigationBarColor(0xff050b20);
  try{Net.initApp(this);}catch(Exception e){new AlertDialog.Builder(this).setMessage("Не удалось открыть защищённые данные Nova").setPositiveButton("Закрыть",(d,w)->finish()).show();return;}
  root=new FrameLayout(this);root.addView(new Art(this,"sky",0),new FrameLayout.LayoutParams(-1,-1));
  shell=new LinearLayout(this);shell.setOrientation(1);root.addView(shell,new FrameLayout.LayoutParams(-1,-1));
  root.setOnApplyWindowInsetsListener((v,in)->{v.setPadding(in.getSystemWindowInsetLeft(),in.getSystemWindowInsetTop(),in.getSystemWindowInsetRight(),in.getSystemWindowInsetBottom());return in;});
  body=new FrameLayout(this);shell.addView(body,new LinearLayout.LayoutParams(-1,0,1));
  nav=new LinearLayout(this);shell.addView(nav,new LinearLayout.LayoutParams(-1,dp(72)));setContentView(root);
  show(0);clock.post(tick);
  work.execute(()->{try{JSONObject n=Net.telegram();set("telegram",n);runOnUiThread(()->{if(tab==1&&screen.isEmpty())servers();});}catch(Exception e){log("Сервер Telegram · не удалось обновить");}});
  if(Build.VERSION.SDK_INT>=33&&checkSelfPermission("android.permission.POST_NOTIFICATIONS")!=PackageManager.PERMISSION_GRANTED)
   requestPermissions(new String[]{"android.permission.POST_NOTIFICATIONS"},41);
 }
 @Override public void onDestroy(){clock.removeCallbacksAndMessages(null);super.onDestroy();}
 TextView text(String s,float size,int color){
  TextView v=new TextView(this);v.setText(s);v.setTextSize(size);v.setTextColor(color);v.setGravity(Gravity.CENTER_VERTICAL);return v;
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
  LinearLayout c=vertical();c.setPadding(dp(16),dp(14),dp(16),dp(14));c.setBackground(bg(0x65202d54,0xff576a9c,16));
  LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-1,-2);lp.bottomMargin=dp(12);parent.addView(c,lp);return c;
 }
 void heading(String name,boolean back){
  LinearLayout row=new LinearLayout(this);row.setGravity(Gravity.CENTER_VERTICAL);
  if(back){TextView b=button("‹",()->show(tab));row.addView(b,new LinearLayout.LayoutParams(dp(42),dp(42)));}
  TextView h=strong(name,back?26:32);LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(0,dp(70),1);lp.leftMargin=back?dp(12):0;row.addView(h,lp);page.addView(row);
 }
 void base(boolean scroll){
  body.removeAllViews();page=vertical();page.setPadding(dp(16),0,dp(16),dp(16));
  if(scroll){ScrollView sc=new ScrollView(this);sc.setFillViewport(true);sc.setClipToPadding(false);sc.addView(page);body.addView(sc);}
  else body.addView(page,new FrameLayout.LayoutParams(-1,-1));
 }
 void show(int t){tab=t;screen="";drawNav();switch(t){case 0:home();break;case 1:servers();break;case 2:diagnostics();break;case 3:journal();break;case 4:profile();break;}}
 void drawNav(){
  nav.removeAllViews();nav.setBackground(bg(0x9916233c,0xff3d6282,0));
  String[] names={"VPN","Серверы","Диагностика","Журнал","Профиль"},icons={"power","servers","ping","log","profile"};
  for(int i=0;i<5;i++){final int index=i;LinearLayout item=vertical();item.setGravity(Gravity.CENTER);
   Art a=new Art(this,icons[i],tab==i?MINT:GRAY);item.addView(a,new LinearLayout.LayoutParams(dp(25),dp(25)));
   TextView label=text(names[i],10,tab==i?MINT:GRAY);label.setGravity(Gravity.CENTER);item.addView(label,new LinearLayout.LayoutParams(-1,dp(25)));
   nav.addView(item,new LinearLayout.LayoutParams(0,-1,1));item.setOnClickListener(v->show(index));
  }
 }
 void home(){
  screen="";base(false);
  LinearLayout row=new LinearLayout(this);row.setGravity(Gravity.CENTER_VERTICAL);
  title=strong("",24);title.setGravity(Gravity.CENTER);row.addView(title,new LinearLayout.LayoutParams(0,dp(58),1));
  Art gear=new Art(this,"gear",MINT);row.addView(gear,new LinearLayout.LayoutParams(dp(30),dp(30)));gear.setOnClickListener(v->settings());page.addView(row);
  timer=text("00:00:00",22,0xffa4bcff);timer.setGravity(Gravity.CENTER);timer.setTypeface(Typeface.MONOSPACE);page.addView(timer);
  bs=text("БС  ·  …",13,GRAY);bs.setGravity(Gravity.CENTER);
  page.addView(bs,new LinearLayout.LayoutParams(-1,dp(31)));
  bs.setOnClickListener(v->notice("Белый список оператора",bsDetail+"\n\nПроверка идёт напрямую через сотовую сеть. Маршрутизация VPN не меняется."));
  orb=new Art(this,"orb",MINT);page.addView(orb,new LinearLayout.LayoutParams(-1,0,1));orb.setOnClickListener(v->connect());
  TextView toggle=strong("Подключиться / отключиться",20);toggle.setGravity(Gravity.CENTER);toggle.setPadding(0,dp(10),0,dp(12));page.addView(toggle);toggle.setOnClickListener(v->connect());
  status=text("",11,MINT);status.setGravity(Gravity.CENTER);page.addView(status,new LinearLayout.LayoutParams(-1,dp(38)));
  status.setOnClickListener(v->{Vpn.health(true);refreshHome();});
  LinearLayout c=card(page);JSONObject n=selected();c.addView(strong(n==null?"Выбрать сервер":n.optString("name"),17));
  c.addView(text(n==null?"Добавьте подписку в разделе «Серверы»":n.optString("kind").toUpperCase(Locale.ROOT)+" · "+n.optString("net"),12,GRAY));c.setOnClickListener(v->show(1));
  LinearLayout bytes=card(page);traffic=text("",14,WHITE);traffic.setGravity(Gravity.CENTER);bytes.addView(traffic);
  TextView version=text(Net.label(),11,GRAY);version.setGravity(Gravity.CENTER);page.addView(version);
  refreshHome();
 }
 void refreshHome(){
  if(title==null||tab!=0||!screen.isEmpty())return;
  title.setText(Vpn.state==Vpn.ON?"● VPN включён":Vpn.state==Vpn.CONNECTING?"Подключение…":"● VPN выключен");
  title.setTextColor(Vpn.state==Vpn.ON?MINT:WHITE);
  long sec=Vpn.state==Vpn.ON?(SystemClock.elapsedRealtime()-Vpn.since)/1000:0;
  timer.setText(String.format(Locale.ROOT,"%02d:%02d:%02d",sec/3600,sec/60%60,sec%60));
  status.setText(Vpn.state==Vpn.ON?Vpn.health(false):Vpn.error);
  traffic.setText("↑  Отправлено "+amount(Vpn.up)+"     ↓  Получено "+amount(Vpn.down));orb.invalidate();probeBS();
 }
 void probeBS(){
  ConnectivityManager cm=getSystemService(ConnectivityManager.class);
  Network network=cm.getActiveNetwork();NetworkCapabilities cap=cm.getNetworkCapabilities(network);
  if(cap==null||!cap.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)){bs.setVisibility(View.GONE);bsNetwork=null;return;}
  bs.setVisibility(View.VISIBLE);
  if(bsBusy)return;
  if(network.equals(bsNetwork)&&SystemClock.elapsedRealtime()-bsChecked<60000)return;
  bsNetwork=network;bsBusy=true;bs.setText("БС  ·  …");bs.setTextColor(GRAY);
  work.execute(()->{
   boolean y=Net.check(network,"https://ya.ru"),v=Net.check(network,"https://vk.com"),
       g=Net.check(network,"https://www.google.com/generate_204"),h=Net.check(network,"https://github.com");
   runOnUiThread(()->{
    bsBusy=false;bsChecked=SystemClock.elapsedRealtime();
    if(!network.equals(cm.getActiveNetwork())){bsNetwork=null;return;}
    boolean on=(y||v)&&!g&&!h,off=g&&h;
    bsDetail=(on?"Похоже, оператор включил белый список.":off?"Ограничение по белому списку не обнаружено.":"Результат неоднозначный. Повторим проверку.")+
      "\n\nЯндекс · "+(y?"доступен":"не ответил")+"\nVK · "+(v?"доступен":"не ответил")+"\nGoogle · "+(g?"доступен":"не ответил")+"\nGitHub · "+(h?"доступен":"не ответил");
    if(bs!=null){bs.setText("БС  ·  "+(on?"ON":off?"OFF":"?"));bs.setTextColor(on?MINT:off?BLUE:0xffffcd78);}
   });
  });
 }
 static String amount(long v){return v>=1000000000?String.format(Locale.getDefault(),"%.2f ГБ",v/1e9):v>=1000000?String.format(Locale.getDefault(),"%.2f МБ",v/1e6):String.format(Locale.getDefault(),"%.1f КБ",v/1e3);}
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
   try{JSONObject sub=Net.fetch(s.trim());Net.install(sub,prev);runOnUiThread(()->show(1));}
   catch(Exception e){runOnUiThread(()->notice("Не удалось добавить подписку","Поставщик подписки не предоставил совместимый список серверов. Проверьте ссылку и лимит устройств."));}
  });
 }
 void notice(String t,String message){new AlertDialog.Builder(this).setTitle(t).setMessage(message).setPositiveButton("Понятно",null).show();}
 void servers(){
  screen="";base(true);heading("Серверы",false);page.addView(button("+  Добавить подписку",()->add()));
  gap(page,14);JSONObject tg=prefs.optJSONObject("telegram");
  if(tg!=null){LinearLayout free=card(page);free.addView(strong("Доступ к Telegram",19));free.addView(text("Без подписки · 50 МБ в сутки",14,MINT));
   free.addView(text("Через VPN идёт только трафик Telegram.\nЛимит обновляется в 00:00 по МСК.",13,GRAY));nodeRow(free,tg);
  }
  for(JSONObject sub:items(prefs.optJSONArray("subs"))){
   LinearLayout group=card(page);group.addView(strong(sub.optString("name"),21));
   group.addView(text(sub.optJSONArray("nodes").length()+" серверов",14,GRAY));
   if(sub.has("source"))group.addView(button("Обновить подписку",()->importInput(sub.optString("source"),sub)));
   group.setOnLongClickListener(v->{subscriptionMenu(sub);return true;});
   if(sub.has("download"))group.addView(text("Расход трафика  "+amount(sub.optLong("download")+sub.optLong("upload"))+" · "+(sub.optLong("total")==0?"Безлимит":amount(sub.optLong("total"))),13,MINT));
   List<JSONObject> nodes=items(sub.optJSONArray("nodes"));JSONObject stars=prefs.optJSONObject("stars");
   boolean any=false;for(JSONObject n:nodes)if(stars.optBoolean(n.optString("id")))any=true;
   if(any){gap(page,12);page.addView(strong("Избранные",17));for(JSONObject n:nodes)if(stars.optBoolean(n.optString("id")))nodeRow(page,n);}
   gap(page,12);page.addView(strong("Серверы",17));
   for(JSONObject n:nodes)if(!stars.optBoolean(n.optString("id")))nodeRow(page,n);
  }
  if(prefs.optJSONArray("subs").length()==0){gap(page,24);page.addView(text("Добавьте ссылку, файл или QR-код подписки.",16,GRAY));}
 }
 void nodeRow(LinearLayout parent,JSONObject node){
  LinearLayout row=new LinearLayout(this);row.setGravity(Gravity.CENTER_VERTICAL);row.setPadding(dp(12),dp(12),dp(8),dp(12));
  boolean chosen=node.optString("id").equals(prefs.optString("selected"));
  row.setBackground(bg(chosen?0x9c293a64:0x0016233c,chosen?0xff77ffe3:0xff414e75,chosen?10:0));
  LinearLayout labels=vertical();TextView name=strong(node.optString("name"),17);labels.addView(name);
  labels.addView(text(node.optString("kind").toUpperCase(Locale.ROOT)+" · "+node.optString("net")+" · "+node.optString("security"),12,GRAY));
  row.addView(labels,new LinearLayout.LayoutParams(0,-2,1));
  String ident=node.optString("id");TextView ping=button(pinging.contains(ident)?"◌":results.containsKey(ident)?results.get(ident):"ϟ Пинг",()->{});
  ping.setTextSize(13);row.addView(ping,new LinearLayout.LayoutParams(dp(87),dp(43)));
  ping.setOnClickListener(v->{
   if(!pinging.add(ident))return;ping.setText("◌");ping.animate().alpha(.35f).setDuration(450).withEndAction(()->ping.animate().alpha(1).setDuration(450).start()).start();
   Net.pings.execute(()->{String value;try{value=Net.ping(node);}catch(Exception e){value="Ошибка";}
    final String out=value;runOnUiThread(()->{pinging.remove(ident);results.put(ident,out);ping.setText(out);ping.setAlpha(1);});});
  });
  labels.setOnClickListener(v->{set("selected",ident);if(Vpn.state==Vpn.ON)notice("Сервер выбран","Новое подключение применится после отключения VPN.");servers();});
  labels.setOnLongClickListener(v->{nodeMenu(node);return true;});
  parent.addView(row,new LinearLayout.LayoutParams(-1,-2));
 }
 void nodeMenu(JSONObject n){
  new AlertDialog.Builder(this).setTitle(n.optString("name")).setItems(new String[]{"Избранное","Удалить"},(d,w)->{
   if(w==0){JSONObject stars=prefs.optJSONObject("stars");put(stars,n.optString("id"),!stars.optBoolean(n.optString("id")));save();servers();}
   else new AlertDialog.Builder(this).setMessage("Удалить сервер?").setNegativeButton("Отмена",null).setPositiveButton("Удалить",(dd,ww)->{
    for(JSONObject sub:items(prefs.optJSONArray("subs"))){JSONArray a=sub.optJSONArray("nodes");for(int i=a.length()-1;i>=0;i--)if(n.optString("id").equals(a.optJSONObject(i).optString("id")))a.remove(i);}
    save();servers();
   }).show();
  }).show();
 }
 void subscriptionMenu(JSONObject sub){
  new AlertDialog.Builder(this).setTitle(sub.optString("name")).setItems(new String[]{"DNS и правила из JSON · "+(sub.optBoolean("providerRules",true)?"вкл":"выкл"),"Проверить все серверы","Удалить подписку"},(d,w)->{
   if(w==0){boolean on=!sub.optBoolean("providerRules",true);put(sub,"providerRules",on);for(JSONObject n:items(sub.optJSONArray("nodes")))put(n,"providerRules",on);save();}
   if(w==1)for(JSONObject n:items(sub.optJSONArray("nodes"))){String k=n.optString("id");if(pinging.add(k))Net.pings.execute(()->{String r;try{r=Net.ping(n);}catch(Exception e){r="Ошибка";}String result=r;runOnUiThread(()->{pinging.remove(k);results.put(k,result);if(tab==1)servers();});});}
   if(w==2){JSONArray a=prefs.optJSONArray("subs");for(int i=0;i<a.length();i++)if(a.optJSONObject(i)==sub){a.remove(i);break;}save();servers();}
  }).show();
 }
 void add(){
  LinearLayout content=vertical();content.setPadding(dp(22),dp(20),dp(22),dp(30));
  EditText input=new EditText(this);input.setSingleLine(false);input.setTextColor(WHITE);input.setTextSize(15);input.setHint("https://… или olcrtc://…");input.setHintTextColor(GRAY);content.addView(input);
  content.addView(button("Вставить",()->{android.content.ClipboardManager cb=(android.content.ClipboardManager)getSystemService(CLIPBOARD_SERVICE);if(cb.hasPrimaryClip())input.setText(cb.getPrimaryClip().getItemAt(0).coerceToText(this));}));
  content.addView(text("Ссылка может содержать ключ доступа. Не показывайте её посторонним.",13,GRAY));
  AlertDialog dialog=new AlertDialog.Builder(this).setTitle("Новая подписка").setView(content).setNegativeButton("Закрыть",null).setPositiveButton("Добавить подписку",(d,w)->importInput(input.getText().toString(),null)).create();
  content.addView(button("Открыть файл",()->{dialog.dismiss();Intent pick=new Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*").addCategory(Intent.CATEGORY_OPENABLE);startActivityForResult(pick,20);}));
  content.addView(button("Сканировать QR",()->{dialog.dismiss();startActivityForResult(new Intent(this,Scanner.class),21);}));
  dialog.show();
 }
 void settings(){
  screen="settings";base(true);heading("Настройки",true);
  LinearLayout c=card(page);c.addView(button("Маршрутизация",()->routing()));c.addView(button("Настройка пинга",()->pingSettings()));
  c.addView(button("Настройки профиля и уведомлений",()->web(Net.home)));
  gap(page,14);page.addView(text("Установленная версия    "+Net.label()+"\n\nЯдро Xray и olcRTC",15,GRAY));
  page.addView(button("Правовая информация",()->{try{notice("olcRTC",txt(read(getAssets().open("olcRTC-NOTICE.txt"),131072)));}catch(Exception e){}}));
 }
 void routing(){
  screen="routing";base(true);heading("Маршрутизация",true);JSONObject r=prefs.optJSONObject("rules");
  Switch enabled=new Switch(this);enabled.setText("Белый список VPN");enabled.setTextColor(WHITE);enabled.setChecked(r.optBoolean("enabled"));card(page).addView(enabled);
  enabled.setOnCheckedChangeListener((b,on)->{put(r,"enabled",on);put(r,"version",System.currentTimeMillis());save();notice("Маршрутизация","Правила применятся при следующем подключении VPN.");});
  page.addView(text("Включено — через VPN идут домены и IP из списка. Остальной трафик идёт напрямую.\nВыключено — применяются правила подписки, если они разрешены.",14,GRAY));
  for(String kind:new String[]{"domains","ips"})page.addView(button(kind.equals("domains")?"Домены":"IP и подсети",()->editRules(kind)));
  page.addView(button("Журнал маршрутизации",()->routingLog()));
 }
 void editRules(String kind){
  JSONArray current=prefs.optJSONObject("rules").optJSONArray(kind);StringBuilder s=new StringBuilder();for(int i=0;i<current.length();i++)s.append(current.optString(i)).append('\n');
  EditText edit=new EditText(this);edit.setText(s.toString());edit.setTextColor(WHITE);edit.setTextSize(13);edit.setMinLines(6);edit.setMaxLines(15);
  new AlertDialog.Builder(this).setTitle(kind.equals("domains")?"Домены":"IP и подсети").setView(edit).setNegativeButton("Отмена",null).setPositiveButton("Сохранить",(d,w)->{
   try{JSONObject result=new JSONObject(txt(control.Control.routeList(bytes(obj("Kind",kind,"Text",edit.getText().toString())))));
    if(result.optJSONArray("issues").length()>0){notice("Проверьте список",result.optJSONArray("issues").toString());return;}
    JSONObject rules=copy(prefs.optJSONObject("rules"));put(rules,kind,result.getJSONArray("values"));put(rules,"version",System.currentTimeMillis());
    if(!control.Control.validateRules(bytes(rules)))throw new Exception();set("rules",rules);
   }catch(Exception e){notice("Не удалось сохранить","Проверьте формат доменов и IP.");}
  }).show();
 }
 void pingSettings(){
  screen="ping";base(true);heading("Настройки пинга",true);JSONObject p=prefs.optJSONObject("ping");
  page.addView(strong("Протоколы пинга",17));
  for(String m:new String[]{"GET","HEAD","TCP","ICMP"})page.addView(button((m.equals(p.optString("Method"))?"✓  ":"")+(m.matches("GET|HEAD")?"Через прокси ("+m+")":m),()->{put(p,"Method",m);save();pingSettings();}));
  gap(page,16);page.addView(text("Режим через прокси",15,GRAY));
  for(String m:new String[]{"Default","Double","Keepalive"})page.addView(button((m.equals(p.optString("Mode"))?"✓  ":"")+m,()->{put(p,"Mode",m);save();pingSettings();}));
  Switch mux=new Switch(this);mux.setText("Отключать Mux при пинге");mux.setTextColor(WHITE);mux.setChecked(p.optBoolean("DisableMux"));card(page).addView(mux);mux.setOnCheckedChangeListener((v,on)->{put(p,"DisableMux",on);save();});
  TextView timeout=text("Таймаут "+p.optInt("Timeout")+" с",16,WHITE);page.addView(timeout);
  SeekBar bar=new SeekBar(this);bar.setMax(10);bar.setProgress(p.optInt("Timeout")-5);page.addView(bar);
  bar.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener(){public void onStartTrackingTouch(SeekBar s){}public void onStopTrackingTouch(SeekBar s){save();}public void onProgressChanged(SeekBar s,int v,boolean user){if(user){put(p,"Timeout",v+5);timeout.setText("Таймаут "+(v+5)+" с");}}});
  EditText url=new EditText(this);url.setTextColor(WHITE);url.setSingleLine();url.setText(p.optString("URL"));page.addView(url);
  page.addView(button("Сохранить URL-тест",()->{try{java.net.URI u=new java.net.URI(url.getText().toString());if(!"https".equals(u.getScheme())||u.getHost()==null||u.getUserInfo()!=null)throw new Exception();put(p,"URL",u.toString());save();}catch(Exception e){notice("Некорректный адрес","Введите HTTPS-адрес.");}}));
 }
 void diagnostics(){screen="";base(true);heading("Диагностика",false);card(page).addView(button("Маршрутизация",()->routingLog()));}
 void routingLog(){
  screen="route-log";base(true);heading("Маршрутизация",true);String value="VPN не подключён";
  try{if(Vpn.tunnel!=null){JSONObject j=new JSONObject(txt(Vpn.tunnel.routeJournal(0)));value=j.toString(2);}}catch(Exception e){value="Журнал недоступен";}
  final String report="Nova VPN · "+Net.label()+"\n"+value;
  page.addView(button("Скопировать журнал",()->{((android.content.ClipboardManager)getSystemService(CLIPBOARD_SERVICE)).setPrimaryClip(ClipData.newPlainText("Nova VPN",report));Toast.makeText(this,"Скопировано",Toast.LENGTH_SHORT).show();}));
  page.addView(button("Обновить",()->routingLog()));TextView log=text(value,12,GRAY);log.setTextIsSelectable(true);page.addView(log);
 }
 void journal(){screen="";base(true);heading("Журнал",false);page.addView(button("Скопировать",()->((android.content.ClipboardManager)getSystemService(CLIPBOARD_SERVICE)).setPrimaryClip(ClipData.newPlainText("Nova VPN",history()))));TextView h=text(history(),13,GRAY);h.setTextIsSelectable(true);page.addView(h);}
 void profile(){screen="";base(true);heading("Профиль",false);LinearLayout c=card(page);c.addView(strong("Личный кабинет",24));c.addView(text("Подписка, баланс, тарифы, обращения в поддержку и приглашения.",16,GRAY));c.addView(button("Открыть профиль",()->web(Net.home)));page.addView(button("Настройки",()->settings()));}
 void web(String url){
  screen="cabinet";body.removeAllViews();LinearLayout box=vertical();body.addView(box);box.addView(button("‹  Вернуться в Nova",()->show(tab)));
  WebView w=new WebView(this);w.setBackgroundColor(0xff060b1e);w.getSettings().setJavaScriptEnabled(true);w.getSettings().setDomStorageEnabled(true);w.getSettings().setAllowFileAccess(false);w.getSettings().setAllowContentAccess(false);w.getSettings().setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
  w.setWebViewClient(new WebViewClient(){@Override public boolean shouldOverrideUrlLoading(WebView view,WebResourceRequest req){Uri u=req.getUrl();if("https".equals(u.getScheme())&&u.getHost()!=null&&u.getHost().equals(Uri.parse(Net.home).getHost()))return false;try{startActivity(new Intent(Intent.ACTION_VIEW,u));}catch(Exception e){}return true;}});
  box.addView(w,new LinearLayout.LayoutParams(-1,0,1));w.loadUrl(url);
 }
 @Override public void onBackPressed(){if(!screen.isEmpty())show(tab);else if(tab!=0)show(0);else super.onBackPressed();}
}
