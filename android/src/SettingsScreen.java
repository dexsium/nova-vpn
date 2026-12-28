package io.github.dexsium.novavpn;

import android.app.*;
import android.content.*;
import android.provider.Settings;
import android.view.*;
import android.widget.*;
import org.json.*;
import static io.github.dexsium.novavpn.Data.*;
import static io.github.dexsium.novavpn.Art.*;
final class SettingsScreen{
 final MainActivity a;
 SettingsScreen(MainActivity a){this.a=a;}
 void section(String text){a.gap(a.page,18);TextView t=a.text(text,13,GRAY);t.setPadding(a.dp(8),0,0,a.dp(9));a.page.addView(t);}
 LinearLayout panel(){LinearLayout p=a.card(a.page);p.setBackground(Look.panel(a.dp(15)));p.setPadding(a.dp(16),a.dp(5),a.dp(16),a.dp(5));return p;}
 void vpn(){
  a.screen="settings";a.base(true);a.heading("Настройки VPN",true);
  LinearLayout p=panel();Look.row(a,p,"Маршрутизация","routing",null,()->a.routing());Look.line(p,a.dp(44));Look.row(a,p,"Настройка пинга","ping",null,()->ping());
 }
 void profile(){
  a.screen="profile-settings";a.base(true);a.heading("Настройки",true);section("VPN");
  LinearLayout p=panel();LinearLayout automatic=Look.row(a,p,"Автоподключение","power",null,null);
  Switch auto=new Look.Toggle(a);auto.setChecked(prefs.optBoolean("autoConnect"));automatic.addView(auto);auto.setOnCheckedChangeListener((b,on)->set("autoConnect",on));
  TextView info=a.text("При открытии Nova VPN",12,GRAY);info.setPadding(a.dp(55),0,0,a.dp(11));p.addView(info);
  a.gap(a.page,8);LinearLayout n=panel();
  Look.row(a,n,"Уведомления","bell",null,()->{Intent i=new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE,a.getPackageName());a.startActivity(i);});
  Look.line(n,0);Look.row(a,n,"Ответы поддержки",null,Cabinet.authorized()?"Push не подключён":"Откройте профиль",null);
  TextView note=a.text("Ответы поддержки доступны в профиле. Доставка push для Android пока не подключена. Разрешениями уведомлений можно управлять в настройках Android.",12,GRAY);note.setPadding(a.dp(6),0,a.dp(6),0);a.page.addView(note);
  section("О приложении");LinearLayout about=panel();
  Look.row(a,about,"Установленная версия",null,Net.label(),null);Look.line(about,0);
  Look.row(a,about,"Конфиденциальность",null,null,()->a.notice("Конфиденциальность","Данные профиля и ключи подключений хранятся на устройстве в зашифрованном виде. На мобильной сети проверка БС выполняется напрямую, даже при включённом VPN."));Look.line(about,0);
  Look.row(a,about,"Xray",null,"26.3.27",null);Look.line(about,0);Look.row(a,about,"olcRTC",null,"0.17.0",null);
 }
 void ping(){
  a.screen="ping";a.base(true);a.heading("Настройки пинга",true);JSONObject p=prefs.optJSONObject("ping");
  section("Протоколы пинга");LinearLayout protocols=panel();boolean first=true;
  for(String method:new String[]{"GET","HEAD","TCP","ICMP"}){
   if(!first)Look.line(protocols,0);first=false;
   LinearLayout r=Look.row(a,protocols,method.matches("GET|HEAD")?"Через прокси ("+method+")":method,null,method.equals(p.optString("Method"))?"✓":null,null);
   r.setOnClickListener(v->{put(p,"Method",method);save();ping();});
  }
  if(p.optString("Method").matches("GET|HEAD")){
   a.gap(a.page,5);LinearLayout options=panel();
   LinearLayout mode=Look.row(a,options,"Режим (via Proxy)",null,p.optString("Mode")+" ⌃",null);
   mode.setOnClickListener(v->{PopupMenu menu=new PopupMenu(a,mode);for(String m:new String[]{"Default","Double","Keepalive"})menu.getMenu().add(m).setCheckable(true).setChecked(p.optString("Mode").equals(m));menu.setOnMenuItemClickListener(item->{put(p,"Mode",item.getTitle().toString());save();ping();return true;});menu.show();});
   Look.line(options,0);LinearLayout mux=Look.row(a,options,"Отключать Mux при пинге",null,null,null);
   Switch toggle=new Look.Toggle(a);toggle.setChecked(p.optBoolean("DisableMux"));mux.addView(toggle);toggle.setOnCheckedChangeListener((b,on)->{put(p,"DisableMux",on);save();});
   TextView description=a.text("Default — один запрос до получения полного ответа.\nDouble — два запроса без Keep-Alive.\nKeepalive — второй запрос использует уже открытое соединение, если сервер его сохранил.\nВ Double и Keepalive показывается лучшее время из двух замеров.",12,GRAY);
   description.setPadding(a.dp(8),0,a.dp(8),0);a.page.addView(description);
   section("Таймаут прокси-пинга");LinearLayout timeout=panel();SeekBar slider=new SeekBar(a);slider.setMax(10);slider.setProgress(p.optInt("Timeout",7)-5);timeout.addView(slider,new LinearLayout.LayoutParams(-1,a.dp(32)));
   TextView caption=a.text("5 с                             "+p.optInt("Timeout",7)+" с                             15 с",13,WHITE);caption.setGravity(Gravity.CENTER);timeout.addView(caption);
   slider.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener(){public void onStartTrackingTouch(SeekBar s){}public void onStopTrackingTouch(SeekBar s){save();}public void onProgressChanged(SeekBar s,int v,boolean user){if(user){put(p,"Timeout",v+5);caption.setText("5 с                             "+(v+5)+" с                             15 с");}}});
   section("Настройки URL-теста");LinearLayout urlPanel=panel();EditText url=new EditText(a);url.setText(p.optString("URL"));url.setTextColor(WHITE);url.setTextSize(15);url.setSingleLine();url.setBackgroundColor(0x00000000);urlPanel.addView(url);
   url.setOnFocusChangeListener((v,focused)->{if(!focused)try{java.net.URI u=new java.net.URI(url.getText().toString().trim());if(!"https".equals(u.getScheme())||u.getHost()==null||u.getUserInfo()!=null)throw new Exception();put(p,"URL",u.toString());save();}catch(Exception e){url.setError("Введите HTTPS-адрес");}});
   url.setImeOptions(android.view.inputmethod.EditorInfo.IME_ACTION_DONE);url.setOnEditorActionListener((v,id,event)->{url.clearFocus();return false;});
  }else{
   a.page.addView(a.text(p.optString("Method").equals("TCP")?"Измеряется время подключения к TCP-порту сервера с учётом DNS. Для серверов Hysteria 2 выберите пинг через прокси.":"ICMP проверяет ответ сервера при выключенном Nova VPN. Некоторые серверы не отвечают на такие запросы.",12,GRAY));
  }
  a.gap(a.page,8);a.page.addView(a.text("Для «Доступа к Telegram» всегда проверяется ответ Telegram через бесплатный сервер. Пинг расходует часть суточного лимита.",12,GRAY));
  section("Интерфейс");LinearLayout display=panel();LinearLayout dr=Look.row(a,display,"Способ отображения",null,p.optString("Display").equals("icon")?"Значок ⌃":"Время ⌃",null);
  dr.setOnClickListener(v->{PopupMenu menu=new PopupMenu(a,dr);menu.getMenu().add("Время");menu.getMenu().add("Значок");menu.setOnMenuItemClickListener(item->{put(p,"Display",item.getTitle().toString().equals("Значок")?"icon":"time");save();ping();return true;});menu.show();});
 }
}
