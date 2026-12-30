package io.github.dexsium.novavpn;

import android.app.*;
import android.content.*;
import android.hardware.biometrics.BiometricPrompt;
import android.os.*;
import android.view.*;
import android.widget.*;
import org.json.*;
import java.util.*;
import static io.github.dexsium.novavpn.Data.*;
import static io.github.dexsium.novavpn.Art.*;
final class AccountScreen {
 final MainActivity a;
 AccountScreen(MainActivity a){this.a=a;}
 void draw(){
  a.screen="";a.base(true);a.heading("Профиль",false);
  if(Cabinet.authorized()&&prefs.optBoolean("profileProtected")&&!a.profileUnlocked){locked();return;}
  if(Cabinet.authorized())account();else welcome();
 }
 void welcome(){
  Art envelope=new Art(a,"letter",BLUE);LinearLayout.LayoutParams artwork=new LinearLayout.LayoutParams(-1,a.dp(172));artwork.setMargins(-a.dp(8),a.dp(19),-a.dp(8),a.dp(26));a.page.addView(envelope,artwork);
  LinearLayout c=a.card(a.page);c.setPadding(a.dp(16),a.dp(16),a.dp(16),a.dp(16));c.setBackground(Look.glass(a,19,true));
  TextView h=a.strong("Вход в профиль",22);h.setGravity(Gravity.CENTER);c.addView(h);a.gap(c,14);
  TextView intro=a.text(Cabinet.pending()?"Если бот попросил зарегистрироваться, завершите регистрацию в Telegram и нажмите «Войти через Telegram» ещё раз.":"Подтвердите вход в боте и вернитесь в приложение. Подписка и серверы загрузятся автоматически.",14,Look.SECONDARY);
  intro.setGravity(Gravity.CENTER);c.addView(intro);a.gap(c,14);
  if(Cabinet.pending()){TextView state=a.text(Cabinet.loginStatus,12,GRAY);state.setGravity(Gravity.CENTER);c.addView(state);a.gap(c,10);}
  if(!Cabinet.note.isEmpty()){TextView note=a.text(Cabinet.note,12,0xffffbf78);c.addView(note);a.gap(c,10);}
  TextView login=a.primary(Cabinet.busy?"Подключение…":"Войти через Telegram",()->{
   Cabinet.start(url->a.runOnUiThread(()->{
    if(a.isFinishing()||a.isDestroyed())return;
    try{a.startActivity(new Intent(Intent.ACTION_VIEW,android.net.Uri.parse(url)));}catch(Exception e){a.notice("Telegram","Установите Telegram или откройте ссылку входа в браузере.");}
   }));
  });android.graphics.drawable.GradientDrawable blue=new android.graphics.drawable.GradientDrawable(android.graphics.drawable.GradientDrawable.Orientation.LEFT_RIGHT,new int[]{0xff009cff,0xff1f33ff});blue.setCornerRadius(a.dp(13));blue.setStroke(Math.max(1,a.dp(.7f)),0x4dffffff);login.setBackground(blue);login.setEnabled(!Cabinet.busy);login.setContentDescription("Войти в профиль через Telegram");c.addView(login);
  if(Cabinet.pending()){
   a.gap(c,8);c.addView(a.flat("Проверить вход",()->{Cabinet.nextPoll=0;Cabinet.poll();}));
   c.addView(a.flat("Отменить вход",()->{Cabinet.cancel();draw();}));
  }else{a.gap(c,5);c.addView(a.flat("⌁  Своя подписка",()->a.show(1)));}
  login.setCompoundDrawablesWithIntrinsicBounds(Look.inline(a,"telegram",WHITE,18),null,null,null);login.setCompoundDrawablePadding(a.dp(9));
  LinearLayout privacy=new LinearLayout(a);privacy.setPadding(a.dp(16),a.dp(2),a.dp(16),a.dp(24));Art lockIcon=new Art(a,"lock",Look.SECONDARY);LinearLayout.LayoutParams lockLayout=new LinearLayout.LayoutParams(a.dp(20),a.dp(22));lockLayout.rightMargin=a.dp(12);privacy.addView(lockIcon,lockLayout);TextView lock=a.text("Сеанс хранится в защищённом хранилище Android. Никому не передавайте ссылку для входа.",13,Look.SECONDARY);privacy.addView(lock,new LinearLayout.LayoutParams(0,-2,1));a.page.addView(privacy);
  LinearLayout settings=a.card(a.page);settings.setBackground(Look.glass(a,14,false));settings.setPadding(a.dp(18),0,a.dp(18),0);Look.method(a,settings,"Настройки","gear",()->a.profileSettings());
 }
 void locked(){
  LinearLayout box=a.card(a.page);box.addView(a.strong("Профиль защищён",22));a.gap(box,10);
  box.addView(a.text("Подтвердите вход с помощью биометрии или кода устройства.",14,GRAY));a.gap(box,16);
  box.addView(a.primary("Повторить",()->unlock(false)));
  if(!a.prompting)unlock(false);
 }
 void unlock(boolean enable){
  if(a.prompting)return;
  a.prompting=true;
  BiometricPrompt prompt=new BiometricPrompt.Builder(a).setTitle("Открыть профиль Nova VPN")
   .setSubtitle("Подтвердите, что это вы").setDeviceCredentialAllowed(true).build();
  prompt.authenticate(new CancellationSignal(),a.getMainExecutor(),new BiometricPrompt.AuthenticationCallback(){
   @Override public void onAuthenticationSucceeded(BiometricPrompt.AuthenticationResult result){a.prompting=false;a.profileUnlocked=true;if(enable)set("profileProtected",true);a.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);if(a.tab==4){if(!enable&&!a.backStack.isEmpty()&&a.currentPage!=null)a.currentPage.draw.run();else draw();if(a.screen.isEmpty())Cabinet.reload(false);if(a.topUp!=null)a.topUp.resume();}}
   @Override public void onAuthenticationError(int code,CharSequence err){a.prompting=false;if(enable)a.notice("Защита профиля",err.toString());}
  });
 }
 void account(){
  JSONObject user=Cabinet.user;
  if(user==null){
   LinearLayout box=a.card(a.page);box.addView(a.text(Cabinet.busy?"Загружаем профиль…":Cabinet.note.isEmpty()?"Не удалось загрузить профиль. Проверьте соединение и повторите попытку.":Cabinet.note,15,GRAY));
   TextView retry=a.primary(Cabinet.busy?"Загрузка…":"Повторить",()->Cabinet.reload(true));retry.setEnabled(!Cabinet.busy);box.addView(retry);if(!Cabinet.busy)box.addView(a.flat("Войти заново",()->Dialogs.confirm(a,"Войти в профиль заново?","Текущий сеанс будет закрыт. Подписки, добавленные вручную, останутся.","Выйти",false,()->{Cabinet.logout();a.profile();})));return;
  }
  LinearLayout identity=new LinearLayout(a);identity.setGravity(Gravity.CENTER_VERTICAL);identity.setPadding(a.dp(6),a.dp(3),a.dp(6),a.dp(18));
  String full=displayName(user);
  TextView avatar=a.strong(full.substring(0,full.offsetByCodePoints(0,1)).toUpperCase(Locale.ROOT),23);avatar.setTextColor(0xff9fbdff);avatar.setGravity(Gravity.CENTER);avatar.setBackground(a.bg(0xff243658,0x446d8ebc,13));identity.addView(avatar,new LinearLayout.LayoutParams(a.dp(44),a.dp(44)));
  LinearLayout title=a.vertical();title.setPadding(a.dp(13),0,0,0);title.addView(a.strong(full,20));if(!str(user,"username").isEmpty())title.addView(a.text("@"+str(user,"username"),13,GRAY));identity.addView(title);a.page.addView(identity);
  LinearLayout balance=a.card(a.page);balance.setMinimumHeight(a.dp(120));balance.setPadding(a.dp(18),a.dp(22),a.dp(18),a.dp(17));balance.setBackground(new Visuals.Waves(a));balance.setGravity(Gravity.BOTTOM);balance.addView(a.text("Баланс",15,WHITE));a.gap(balance,5);
  LinearLayout money=new LinearLayout(a);money.setGravity(Gravity.BOTTOM);money.addView(a.strong(money(user.optLong("balance_kopeks")),34),new LinearLayout.LayoutParams(0,-2,1));TextView topUp=a.button("+  Пополнить",()->a.topUp());topUp.setTextSize(13);topUp.setTextColor(Visuals.PROFILE);topUp.setPadding(a.dp(13),0,a.dp(13),0);android.graphics.drawable.GradientDrawable pill=new android.graphics.drawable.GradientDrawable(android.graphics.drawable.GradientDrawable.Orientation.TL_BR,new int[]{0xffa3bdff,0xff8aabff});pill.setCornerRadius(a.dp(40));topUp.setBackground(pill);LinearLayout.LayoutParams pillLayout=new LinearLayout.LayoutParams(-2,a.dp(34));pillLayout.bottomMargin=a.dp(4);money.addView(topUp,pillLayout);balance.addView(money);
  for(JSONObject plan:items(Cabinet.plans))membership(plan);
  if(!Cabinet.note.isEmpty())a.page.addView(a.text(Cabinet.note,12,0xffffbf78));
  section("Аккаунт");LinearLayout actions=plain();
  Look.row(a,actions,"История операций","card",null,()->data("История операций","balance/transactions?page=1","history"));Look.line(actions,a.dp(44));
  Look.row(a,actions,"Активировать промокод","gift",null,()->promo());Look.line(actions,a.dp(44));
  Look.row(a,actions,"Пригласить друзей","people",null,()->data("Пригласить друзей","referral","referral"));Look.line(actions,a.dp(44));
  Look.row(a,actions,"Поддержка","chat",null,()->data("Поддержка","tickets?page=1","tickets"));
  section("Настройки");LinearLayout preferences=plain();
  Look.row(a,preferences,"Настройки приложения","gear",null,()->a.profileSettings());Look.line(preferences,a.dp(44));
  LinearLayout protect=Look.row(a,preferences,"Защитить профиль","lock",null,null);Switch toggle=new Look.Toggle(a);toggle.setChecked(prefs.optBoolean("profileProtected"));protect.addView(toggle);
  toggle.setOnCheckedChangeListener((v,on)->{if(on){toggle.setChecked(false);unlock(true);}else{set("profileProtected",false);a.profileUnlocked=true;a.getWindow().clearFlags(WindowManager.LayoutParams.FLAG_SECURE);}});
  TextView privacy=a.text("После сворачивания для входа в профиль потребуется биометрия или код устройства. Серверы останутся доступны.",12,GRAY);privacy.setPadding(0,0,0,a.dp(12));preferences.addView(privacy);Look.line(preferences,0);
  Look.row(a,preferences,Cabinet.busy?"Обновляем профиль…":"Обновить профиль и серверы","refresh",null,()->Cabinet.reload(true));Look.line(preferences,0);
  LinearLayout logout=Look.row(a,preferences,"Выйти из аккаунта","logout",null,null);logout.setOnClickListener(v->Dialogs.confirm(a,"Выйти из аккаунта?","Сеанс и серверы магазина будут удалены с этого устройства. Вручную добавленные подписки сохранятся.","Выйти",true,()->Cabinet.logout()));
 }
 LinearLayout plain(){LinearLayout p=a.vertical();p.setPadding(a.dp(10),0,a.dp(10),0);a.page.addView(p);return p;}
 static String str(JSONObject o,String key){return o.isNull(key)?"":o.optString(key,"");}
 static String displayName(JSONObject o){String full=(str(o,"first_name")+" "+str(o,"last_name")).trim();if(full.isEmpty())full=str(o,"username");return full.isEmpty()?"Пользователь Telegram":full;}
 void section(String text){a.gap(a.page,16);TextView t=a.strong(text,14);t.setTextColor(GRAY);t.setPadding(a.dp(10),0,0,a.dp(7));a.page.addView(t);}
 static String money(long k){return k%100==0?String.format(new Locale("ru","RU"),"%,d ₽",k/100):String.format(new Locale("ru","RU"),"%,.2f ₽",k/100d);}
 static String date(String text){try{return java.time.OffsetDateTime.parse(text).format(java.time.format.DateTimeFormatter.ofPattern("d MMMM yyyy",new Locale("ru","RU")));}catch(Exception e){return text.isEmpty()?"—":text;}}
 void membership(JSONObject p){
  LinearLayout box=a.card(a.page);box.addView(a.text("Подписка",12,GRAY));
  boolean active=p.optBoolean("is_active",p.optString("status").matches("(?i)active|trial"))&&!p.optBoolean("is_expired")&&!p.optBoolean("is_limited");
  LinearLayout heading=new LinearLayout(a);heading.setGravity(Gravity.CENTER_VERTICAL);
  heading.addView(a.strong(p.optString("tariff_name","Подписка"),19),new LinearLayout.LayoutParams(0,-2,1));heading.addView(a.text(active?"● Активна":"● Неактивна",12,active?MINT:0xffffbe72));box.addView(heading);a.gap(box,9);
  metric(box,"Действует до",date(p.optString("end_date")),"Осталось дней",p.has("days_left")?p.optString("days_left"):"—");
  Look.line(box,0);metric(box,"Устройства",p.optInt("device_limit")==0?"Без лимита":p.optString("device_limit","—"),"Трафик",p.optString("traffic_used_gb","0")+" / "+(p.optDouble("traffic_limit_gb")==0?"∞":p.optString("traffic_limit_gb"))+" ГБ");
  if(active){a.gap(box,8);TextView add=a.primary(Cabinet.busy?"Добавляем…":"Добавить в VPN",()->Cabinet.add(p));add.setEnabled(!Cabinet.busy);box.addView(add);}
  a.gap(box,8);box.addView(a.flat("Открыть серверы",()->a.show(1)));
 }
 void metric(LinearLayout box,String l1,String v1,String l2,String v2){
  LinearLayout row=new LinearLayout(a);
  for(String[] pair:new String[][]{{l1,v1},{l2,v2}}){LinearLayout c=a.vertical();c.setPadding(0,a.dp(9),a.dp(7),a.dp(9));c.addView(a.text(pair[0],11,GRAY));c.addView(a.text(pair[1],14,WHITE));row.addView(c,new LinearLayout.LayoutParams(0,-2,1));}box.addView(row);
 }
 void data(String title,String path,String kind){a.openPage(title,()->dataBody(title,path,kind));}
 void dataBody(String title,String path,String kind){
  a.screen="account-data";a.base(true);a.heading(title,true);TextView loading=a.text("Загрузка…",14,GRAY);a.page.addView(loading);
  LinearLayout destination=a.page;
  long owner=Cabinet.user==null?-1:Cabinet.user.optLong("id");
  Cabinet.queue.execute(()->{
   try{JSONObject result=Cabinet.api(path);a.runOnUiThread(()->{
    if(a.tab!=4||a.page!=destination||!a.screen.equals("account-data")||Cabinet.user==null||owner!=Cabinet.user.optLong("id"))return;
    loading.setVisibility(View.GONE);
    if(kind.equals("referral")){
     LinearLayout c=a.card(a.page);c.addView(a.strong("Ваш заработок",20));c.addView(a.strong(money(result.optLong("total_earnings_kopeks")),27));
     c.addView(a.text("Приглашено · "+result.optInt("total_referrals")+"\nАктивных · "+result.optInt("active_referrals")+"\nКомиссия · "+result.optInt("commission_percent")+"%",14,GRAY));
     String link=result.optString("referral_link",result.optString("bot_referral_link"));
     if(!link.isEmpty())c.addView(a.primary("Поделиться приглашением",()->a.startActivity(Intent.createChooser(new Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT,link),"Пригласить друзей"))));return;
    }
    if(kind.equals("thread")){
     a.page.addView(a.text(result.optString("status").equals("closed")?"Закрыто":"Открыто",13,GRAY));
     for(JSONObject message:items(result.optJSONArray("messages"))){
      LinearLayout bubble=a.card(a.page);boolean admin=message.optBoolean("is_from_admin");
      bubble.addView(a.text(admin?"Поддержка":"Вы",12,BLUE));bubble.addView(a.text(message.optString("message_text"),16,WHITE));
     }return;
    }
    JSONArray list=result.optJSONArray("items");if(list==null||list.length()==0){a.page.addView(a.text(kind.equals("tickets")?"Обращений пока нет":"Операций пока нет",15,GRAY));return;}
    for(JSONObject item:items(list)){
     LinearLayout c=a.card(a.page);
     if(kind.equals("history")){c.addView(a.strong(money(item.optLong("amount_kopeks")),20));c.addView(a.text(item.optString("description",item.optString("type")),14,WHITE));c.addView(a.text(date(item.optString("created_at")),12,GRAY));}
     else{c.addView(a.strong(item.optString("title"),17));c.addView(a.text(date(item.optString("created_at"))+" · "+item.optString("status"),12,GRAY));c.setOnClickListener(v->data(item.optString("title"),"tickets/"+item.optInt("id"),"thread"));}
    }
   });}catch(Exception e){a.runOnUiThread(()->{if(a.tab==4&&a.screen.equals("account-data")){loading.setText("Не удалось загрузить данные.");a.page.addView(a.primary("Повторить",()->data(title,path,kind)));}});}
  });
 }
 void promo(){a.openPage("Активация промокода",()->promoBody());}
 void promoBody(){
  a.screen="promo";a.base(true);a.heading("Активация промокода",true);LinearLayout card=a.card(a.page);card.addView(a.text("Промокод",15,WHITE));EditText code=new EditText(a);code.setTextColor(WHITE);code.setHintTextColor(GRAY);code.setHint("Введите код");code.setSingleLine();card.addView(code);
  a.page.addView(a.primary("Активировать",()->{
   String value=code.getText().toString().trim();if(value.isEmpty()){code.setError("Введите код");return;}
   Cabinet.queue.execute(()->{try{JSONObject result=Cabinet.api("promocode/activate","POST",obj("code",value));a.runOnUiThread(()->a.notice("Промокод",result.optString("message",result.optBoolean("success")?"Промокод активирован":"Промокод не принят")));if(result.optBoolean("success"))Cabinet.reload(true);}catch(Exception e){a.runOnUiThread(()->a.notice("Промокод","Не удалось активировать промокод."));}});
  }));
 }
}
