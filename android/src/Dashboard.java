package io.github.dexsium.novavpn;

import android.view.*;
import android.widget.*;
import android.text.*;
import android.text.style.*;
import org.json.*;
import java.util.Locale;
import static io.github.dexsium.novavpn.Data.*;
import static io.github.dexsium.novavpn.Art.*;
final class Dashboard {
 final MainActivity a;TextView title,timer,action,status,badgeValue,up,down,upSpeed,downSpeed,upCaption,downCaption;LinearLayout badge;FrameLayout badgeArea;Art orb;
 long lastAt,lastUp,lastDown;
 Dashboard(MainActivity a){this.a=a;}
 void draw(){
  a.screen="";a.base(false);boolean compact=a.body.getHeight()/a.getResources().getDisplayMetrics().density<630;a.page.setPadding(a.dp(16),a.dp(compact?4:18),a.dp(16),a.dp(compact?3:8));
  FrameLayout heading=new FrameLayout(a);
  title=a.strong("",28);title.setMaxLines(1);title.setAutoSizeTextTypeUniformWithConfiguration(16,28,1,android.util.TypedValue.COMPLEX_UNIT_SP);title.setPadding(a.dp(44),0,a.dp(44),0);title.setGravity(Gravity.CENTER);heading.addView(title,new FrameLayout.LayoutParams(-1,a.dp(44)));
  Art gear=new Art(a,"gear",0xff76eaff);gear.setContentDescription("Настройки VPN");
  FrameLayout.LayoutParams gl=new FrameLayout.LayoutParams(a.dp(28),a.dp(28),Gravity.RIGHT|Gravity.CENTER_VERTICAL);gl.rightMargin=a.dp(5);heading.addView(gear,gl);gear.setOnClickListener(v->a.settings());a.page.addView(heading,new LinearLayout.LayoutParams(-1,a.dp(44)));
  timer=a.text("00:00:00",20,GRAY);timer.setGravity(Gravity.CENTER);timer.setTypeface(android.graphics.Typeface.MONOSPACE);a.page.addView(timer,new LinearLayout.LayoutParams(-1,a.dp(28)));
  badgeArea=new FrameLayout(a);badge=new LinearLayout(a);badge.setGravity(Gravity.CENTER_VERTICAL);badge.setBackground(a.bg(0xff1c334f,0,4));badge.setElevation(a.dp(2));
  TextView left=a.strong("БС",14);left.setGravity(Gravity.CENTER);badge.addView(left,new LinearLayout.LayoutParams(a.dp(48),a.dp(24)));
  badgeValue=a.strong("…",14);badgeValue.setGravity(Gravity.CENTER);badgeValue.setTextColor(0xff0f1a36);badge.addView(badgeValue,new LinearLayout.LayoutParams(a.dp(40),a.dp(24)));
  badgeArea.addView(badge,new FrameLayout.LayoutParams(-2,-2,Gravity.CENTER));a.page.addView(badgeArea,new LinearLayout.LayoutParams(-1,a.dp(44)));badge.setOnClickListener(v->a.cellular.details());
  orb=new Art(a,"orb",MINT);a.page.addView(orb,new LinearLayout.LayoutParams(-1,0,1));orb.setContentDescription("Подключить или отключить VPN");orb.setOnClickListener(v->a.connect());
  a.gap(a.page,compact?5:12);action=a.strong("",22);action.setGravity(Gravity.CENTER);a.page.addView(action,new LinearLayout.LayoutParams(-1,a.dp(28)));action.setOnClickListener(v->a.connect());
  a.gap(a.page,compact?8:22);status=a.text("",13,GRAY);status.setPadding(0,a.dp(4),0,a.dp(4));status.setGravity(Gravity.CENTER);status.setMaxLines(2);LinearLayout.LayoutParams statusLayout=new LinearLayout.LayoutParams(-1,-2);statusLayout.bottomMargin=a.dp(compact?6:13);a.page.addView(status,statusLayout);
  status.setOnClickListener(v->{if(Vpn.state==Vpn.ON){Vpn.health(true);refresh();}});
  JSONObject n=Vpn.state==Vpn.ON&&Vpn.current!=null?Vpn.current:selected();LinearLayout endpoint=a.card(a.page);endpoint.setOrientation(LinearLayout.HORIZONTAL);endpoint.setGravity(Gravity.CENTER_VERTICAL);endpoint.setMinimumHeight(a.dp(68));endpoint.setPadding(a.dp(18),a.dp(12),a.dp(14),a.dp(12));
  View flag;
  if(n!=null&&n.optString("id").equals("telegram"))flag=new Art(a,"telegram",0xff75dcff);else flag=new Look.Flag(a,n==null?"":Look.flag(n.optString("name")));
  LinearLayout.LayoutParams fl=new LinearLayout.LayoutParams(a.dp(33),a.dp(28));fl.rightMargin=a.dp(13);endpoint.addView(flag,fl);
  LinearLayout label=a.vertical();label.addView(a.strong(n==null?"Выбрать сервер":n.optString("name").replace(Look.flag(n.optString("name")),"").trim(),17));
  label.addView(a.text(n==null?"Telegram бесплатно или сервер подписки":n.optString("id").equals("telegram")?"Без подписки · Telegram и профиль · 50 МБ в сутки":n.optString("kind").toUpperCase(Locale.ROOT)+" · "+n.optString("net").toUpperCase(Locale.ROOT),12,GRAY));endpoint.addView(label,new LinearLayout.LayoutParams(0,-2,1));endpoint.addView(a.text("›",24,Look.LILAC));endpoint.setOnClickListener(v->a.show(1));
  LinearLayout counters=a.card(a.page);counters.setOrientation(LinearLayout.HORIZONTAL);counters.setPadding(a.dp(8),a.dp(compact?6:14),a.dp(8),a.dp(compact?6:14));
  counter(counters,true);View line=new View(a);line.setBackgroundColor(0x44567bad);counters.addView(line,new LinearLayout.LayoutParams(1,a.dp(compact?46:60)));counter(counters,false);
  TextView version=a.text(Net.label(),11,GRAY);version.setGravity(Gravity.CENTER);a.page.addView(version,new LinearLayout.LayoutParams(-1,a.dp(18)));refresh();
 }
 void counter(LinearLayout parent,boolean sending){
  LinearLayout col=a.vertical();col.setPadding(a.dp(20),0,a.dp(8),0);parent.addView(col,new LinearLayout.LayoutParams(0,-2,1));
  TextView caption=a.text((sending?"↑  ":"↓  ")+(sending?"Отправлено":"Получено"),15,WHITE);caption.setMaxLines(1);caption.setAutoSizeTextTypeUniformWithConfiguration(11,15,1,android.util.TypedValue.COMPLEX_UNIT_SP);col.addView(caption,new LinearLayout.LayoutParams(-1,-2));
  android.text.SpannableString arrows=new android.text.SpannableString(caption.getText());arrows.setSpan(new android.text.style.ForegroundColorSpan(sending?BLUE:MINT),0,1,0);caption.setText(arrows);
  TextView val=a.strong("0 Б",22),speed=a.text("0 Б/с",15,GRAY);LinearLayout.LayoutParams amount=new LinearLayout.LayoutParams(-1,-2);amount.topMargin=a.dp(7);amount.bottomMargin=a.dp(4);col.addView(val,amount);col.addView(speed,new LinearLayout.LayoutParams(-1,-2));
  if(sending){up=val;upSpeed=speed;upCaption=caption;}else{down=val;downSpeed=speed;downCaption=caption;}
 }
 void badge(){
  boolean show=a.foreground&&a.cellular.mobile();badgeArea.setVisibility(show?View.VISIBLE:View.GONE);badge.setVisibility(View.VISIBLE);
  badgeValue.setText(a.cellular.value());badgeValue.setBackground(a.bg(a.cellular.color(),0,4));
 }
 void refresh(){
  boolean connected=Vpn.state==Vpn.ON;engine.Tunnel live=Vpn.tunnel;JSONObject current=Vpn.current;
  int code=connected&&live!=null&&current!=null&&!current.optString("id").equals("telegram")?(int)live.internetStatus(current.optString("tag"),false):0;
  String heading="●  "+(connected?"VPN включён":Vpn.state==Vpn.CONNECTING?"Подключение…":Vpn.state==Vpn.CLOSING?"Отключение…":"VPN выключен");
  SpannableString span=new SpannableString(heading);span.setSpan(new ForegroundColorSpan(connected&&code==3?MINT:connected||Vpn.state!=Vpn.OFF?0xffffb85f:0xffff8573),0,1,0);span.setSpan(new RelativeSizeSpan(1.25f),0,1,0);title.setText(span);
  long sec=connected?(android.os.SystemClock.elapsedRealtime()-Vpn.since)/1000:0;timer.setText(String.format(Locale.ROOT,"%02d:%02d:%02d",sec/3600,sec/60%60,sec%60));
  action.setText(connected?"Отключиться":Vpn.state==Vpn.CONNECTING?"Отменить":selected()==null?"Выбрать сервер":"Подключиться");
  String health=connected?Vpn.health(false):Vpn.error;status.setText(health+(connected&&code!=0?"  ↻":""));status.setTextColor(code==3?MINT:GRAY);status.setVisibility(health.isEmpty()?View.GONE:View.VISIBLE);
  up.setText(human(Vpn.up));down.setText(human(Vpn.down));
  long now=android.os.SystemClock.elapsedRealtime(),elapsed=now-lastAt;
  if(elapsed>=800&&lastAt!=0&&connected){upSpeed.setText(human(Math.max(0,Vpn.up-lastUp)*1000/elapsed)+"/с");downSpeed.setText(human(Math.max(0,Vpn.down-lastDown)*1000/elapsed)+"/с");}
  if(elapsed>=800){lastAt=now;lastUp=Vpn.up;lastDown=Vpn.down;}
  if(!connected){upSpeed.setText("0 Б/с");downSpeed.setText("0 Б/с");}
  if(a.foreground)a.cellular.poll();badge();if(orb.scene!=Vpn.state){orb.scene=Vpn.state;orb.invalidate();}
 }
 static String human(long value){
  String[] units={"Б","КБ","МБ","ГБ","ТБ"};double n=value;int i=0;while(n>=1024&&i<4){n/=1024;i++;}
  return i==0?value+" Б":String.format(new Locale("ru","RU"),"%.1f %s",n,units[i]);
 }
}
