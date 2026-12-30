package io.github.dexsium.novavpn;

import android.view.*;
import android.widget.*;
import org.json.*;
import java.util.*;
import static io.github.dexsium.novavpn.Data.*;
import static io.github.dexsium.novavpn.Art.*;
final class ServersScreen {
 final MainActivity a;
 LinearLayout target; boolean enclosed;
 final Map<String,List<Look.Action>> pingButtons=new HashMap<>();final Set<String> remoteNodes=new HashSet<>();
 ServersScreen(MainActivity a){this.a=a;}
 static String group(JSONObject node){
  String n=node.optString("name").toUpperCase(Locale.ROOT).replace('‑','-');
  if(n.contains("WI-FI")||n.contains("WIFI")||n.contains("WI FI"))return "WI-FI";
  if(n.matches(".*\\b(LTE|4G|5G|БС)\\b.*"))return "LTE";
  return "";
 }
 static String name(JSONObject node){
  String n=node.optString("name");
  n=n.replaceAll("[\\x{1F1E6}-\\x{1F1FF}]{2}","");
  return n.replaceFirst("(?iu)^\\s*(?:WI[ -]?FI|LTE|4G|5G)\\s*[|·:]?\\s*","").trim();
 }
 void caption(String text){a.gap(target,18);TextView title=a.strong(text.toUpperCase(Locale.ROOT),15);title.setTextColor(Look.LILAC);title.setPadding(a.dp(5),0,0,a.dp(8));target.addView(title);}
 void draw(){
  pingButtons.clear();a.screen="";a.base(true);target=a.page;enclosed=false;a.page.setPadding(a.dp(12),a.dp(5),a.dp(12),a.dp(24));
  LinearLayout header=new LinearLayout(a);header.setGravity(Gravity.CENTER_VERTICAL);
  TextView title=a.strong("Серверы",28);title.setPadding(a.dp(4),0,0,0);header.addView(title,new LinearLayout.LayoutParams(0,a.dp(70),1));
  Art plus=new Art(a,"add",Look.LILAC);plus.setContentDescription("Добавить подписку");plus.setOnClickListener(v->a.add());
  LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(a.dp(36),a.dp(36));p.rightMargin=a.dp(2);header.addView(plus,p);target.addView(header);a.attachHeading("Серверы",title,false);a.gap(target,8);
  JSONObject tg=prefs.optJSONObject("telegram");
  if(tg!=null)telegram(tg);
  JSONObject stars=prefs.optJSONObject("stars");
  List<JSONObject> subs=items(prefs.optJSONArray("subs"));remoteNodes.clear();for(JSONObject sub:subs)if(sub.has("source"))for(JSONObject n:items(sub.optJSONArray("nodes")))remoteNodes.add(n.optString("id"));
  List<JSONObject> favorites=new ArrayList<>();
  for(JSONObject sub:subs)for(JSONObject n:items(sub.optJSONArray("nodes")))if(stars.optBoolean(n.optString("id")))favorites.add(n);
  if(!favorites.isEmpty()){caption("Избранные");for(JSONObject n:favorites)node(n,true);a.gap(target,14);}
  for(JSONObject sub:subs){
   LinearLayout root=target;
   enclosed=sub.has("source");
   if(enclosed){target=a.vertical();target.setPadding(a.dp(11),a.dp(10),a.dp(11),a.dp(11));target.setBackground(new Look.SubscriptionCard(a));root.addView(target,new LinearLayout.LayoutParams(-1,-2));}
   subscription(sub);
   for(String g:new String[]{"WI-FI","LTE",""}){
    List<JSONObject> nodes=new ArrayList<>();
    for(JSONObject n:items(sub.optJSONArray("nodes")))if(!stars.optBoolean(n.optString("id"))&&group(n).equals(g))nodes.add(n);
    if(nodes.isEmpty())continue;
    if(!g.isEmpty()||sub.optJSONArray("nodes").length()!=nodes.size())caption(g.isEmpty()?"Другие":g);
    else a.gap(target,16);
    for(JSONObject n:nodes)node(n,false);
   }
   target=root;enclosed=false;a.gap(target,16);
  }
  if(subs.isEmpty()){
   LinearLayout empty=a.card(a.page);empty.addView(a.strong("Добавьте первую подписку",19));a.gap(empty,10);
   empty.addView(a.text("Вставьте ссылку, отсканируйте QR-код или выберите файл. После входа через Telegram серверы магазина загрузятся автоматически.",14,GRAY));
   a.gap(empty,14);empty.addView(a.primary("Добавить подписку",()->a.add()));a.gap(empty,8);
   empty.addView(a.flat("Войти через Telegram",()->a.show(4)));
  }
 }
 void telegram(JSONObject n){
  LinearLayout box=a.card(a.page);
  box.setPadding(a.dp(14),a.dp(12),a.dp(14),a.dp(12));box.setBackground(Look.glass(a,17,n.optString("id").equals(prefs.optString("selected"))));
  LinearLayout row=new LinearLayout(a);row.setGravity(Gravity.CENTER_VERTICAL);
  Art icon=new Art(a,"telegram",0xffffffff);android.graphics.drawable.GradientDrawable telegram=new android.graphics.drawable.GradientDrawable(android.graphics.drawable.GradientDrawable.Orientation.TL_BR,new int[]{0xff32ade6,0xff007aff});telegram.setShape(android.graphics.drawable.GradientDrawable.OVAL);icon.setBackground(telegram);icon.setPadding(a.dp(9),a.dp(9),a.dp(9),a.dp(9));LinearLayout.LayoutParams il=new LinearLayout.LayoutParams(a.dp(40),a.dp(40));il.rightMargin=a.dp(10);row.addView(icon,il);
  LinearLayout labels=a.vertical();labels.addView(a.strong("Доступ к Telegram",17));labels.addView(a.text("Без подписки · 50 МБ в сутки",13,MINT));row.addView(labels,new LinearLayout.LayoutParams(0,-2,1));
  Look.Action ping=ping(n,true);row.addView(ping,new LinearLayout.LayoutParams(a.dp(72),a.dp(30)));box.addView(row);
  a.gap(box,10);box.addView(a.text("Через VPN работают Telegram, профиль Nova и оплата Platega. Банки и остальные подключения идут напрямую.",13,GRAY));
  a.gap(box,10);box.addView(a.text("◷  Лимит обновляется в 00:00 по МСК",13,Visuals.ICE));
  box.setOnClickListener(v->{set("selected","telegram");a.show(0);});
 }
 void subscription(JSONObject sub){
  LinearLayout row=new LinearLayout(a);row.setGravity(Gravity.CENTER_VERTICAL);row.setPadding(a.dp(enclosed?4:15),a.dp(8),a.dp(enclosed?2:8),a.dp(8));if(!enclosed)row.setBackground(Look.subscription(a));
  Art layers=new Art(a,"layers",Look.LILAC);row.addView(layers,new LinearLayout.LayoutParams(a.dp(27),a.dp(29)));
  View divider=new View(a);divider.setBackgroundColor(Look.RULE);LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(1,a.dp(28));lp.setMargins(a.dp(enclosed?10:15),0,a.dp(enclosed?8:12),0);row.addView(divider,lp);
  int count=sub.optJSONArray("nodes").length();String noun=count%100>=11&&count%100<=14?"серверов":count%10==1?"сервер":count%10>=2&&count%10<=4?"сервера":"серверов";
  LinearLayout names=a.vertical();LinearLayout heading=new LinearLayout(a);heading.setGravity(Gravity.CENTER_VERTICAL);TextView subscriptionTitle=a.strong(sub.optString("name"),enclosed?14:16);subscriptionTitle.setMaxLines(2);heading.addView(subscriptionTitle,new LinearLayout.LayoutParams(-2,-2));
  if(enclosed&&!sub.optString("name").toLowerCase(Locale.ROOT).contains("active")){long expiry=sub.optLong("expire");boolean expired=expiry>0&&expiry*1000L<=System.currentTimeMillis();TextView status=a.text(expired?"  Истекла":expiry>0?"  ✓ Active":"  Доступна",12,expired?0xffffbd69:MINT);heading.addView(status);}
  names.addView(heading);names.addView(a.text(count+" "+noun,12,Look.SECONDARY));row.addView(names,new LinearLayout.LayoutParams(0,-2,1));
  View line=new View(a);line.setBackgroundColor(Look.RULE);LinearLayout.LayoutParams l=new LinearLayout.LayoutParams(1,a.dp(28));l.rightMargin=a.dp(10);if(!enclosed)row.addView(line,l);
  String group=sub.optString("group");
  if(sub.has("source")){
   final Look.Action[] ref=new Look.Action[1];
   ref[0]=new Look.Action(a,"refresh","",false,()->a.refreshSubscription(sub,ref[0]));
   ref[0].setContentDescription("Обновить подписку");ref[0].border.busy(a.refreshing.contains(group));
   LinearLayout.LayoutParams rlp=new LinearLayout.LayoutParams(a.dp(34),a.dp(32));rlp.rightMargin=a.dp(10);row.addView(ref[0],rlp);
  }
  final Look.Action[] all=new Look.Action[1];all[0]=new Look.Action(a,"ping","",false,()->{for(JSONObject n:items(sub.optJSONArray("nodes")))a.measure(n,null);});
  all[0].setContentDescription("Проверить пинг серверов");row.addView(all[0],new LinearLayout.LayoutParams(a.dp(34),a.dp(32)));
  target.addView(row,new LinearLayout.LayoutParams(-1,-2));row.setOnClickListener(v->a.subscriptionMenu(sub));row.setOnLongClickListener(v->{a.subscriptionMenu(sub);return true;});
  row.setContentDescription(sub.optString("name")+". Меню подписки");
  if(sub.has("download")){
   a.gap(target,15);if(!enclosed){TextView caption=a.text("Расход трафика",12,WHITE);caption.setPadding(a.dp(4),0,0,a.dp(8));target.addView(caption);}
   String suffix=sub.optLong("total")==0?"Безлимит":a.amount(sub.optLong("total"));
   String value=a.amount(sub.optLong("download")+sub.optLong("upload"))+" · "+suffix;
   TextView meter=a.strong(value,16);android.text.SpannableString styled=new android.text.SpannableString(value);
   styled.setSpan(new android.text.style.ForegroundColorSpan(MINT),value.length()-suffix.length(),value.length(),0);meter.setText(styled);
   meter.setGravity(Gravity.CENTER);android.graphics.drawable.GradientDrawable fill=new android.graphics.drawable.GradientDrawable(android.graphics.drawable.GradientDrawable.Orientation.LEFT_RIGHT,enclosed?new int[]{0xff4b2da3,0xff244bb0,0xff007eaa}:new int[]{0xff303f79,0xff49417d});fill.setCornerRadius(a.dp(30));if(enclosed)fill.setStroke(1,0xff8493f1);meter.setBackground(fill);meter.setOnClickListener(v->a.subscriptionMenu(sub));meter.setContentDescription(value+". Меню подписки");if(enclosed){FrameLayout pill=new FrameLayout(a);pill.addView(meter,new FrameLayout.LayoutParams(-1,-1));TextView arrow=a.text("›",24,MINT);arrow.setGravity(Gravity.CENTER);FrameLayout.LayoutParams arrowLayout=new FrameLayout.LayoutParams(a.dp(28),-1,Gravity.RIGHT);pill.addView(arrow,arrowLayout);pill.setOnClickListener(v->a.subscriptionMenu(sub));target.addView(pill,new LinearLayout.LayoutParams(-1,a.dp(31)));}else target.addView(meter,new LinearLayout.LayoutParams(-1,a.dp(31)));
  }
 }
 Look.Action ping(JSONObject n,boolean tg){
  final Look.Action[] ref=new Look.Action[1];ref[0]=new Look.Action(a,"ping",n.optString("kind").equals("olcrtc")?"Интернет":"Пинг",tg,()->a.measure(n,ref[0]));
  String id=n.optString("id");
  pingButtons.computeIfAbsent(id,k->new ArrayList<>()).add(ref[0]);
  if(a.pinging.contains(id))ref[0].loading(true);
  else if(a.results.containsKey(id))ref[0].result(a.results.get(id),prefs.optJSONObject("ping").optString("Display").equals("icon"));
  return ref[0];
 }
 void updatePing(String id){
  List<Look.Action> buttons=pingButtons.get(id);if(buttons==null)return;
  for(Look.Action button:buttons){if(a.pinging.contains(id))button.loading(true);else if(a.results.containsKey(id))button.result(a.results.get(id),prefs.optJSONObject("ping").optString("Display").equals("icon"));else button.loading(false);}
 }
 void node(JSONObject n,boolean favorite){
  LinearLayout content=new LinearLayout(a);content.setGravity(Gravity.CENTER_VERTICAL);content.setPadding(0,0,a.dp(enclosed?2:7),0);
  content.setBackground(new Look.Stripe(n.optString("id").equals(prefs.optString("selected")),a.dp(3)));
  LinearLayout main=new LinearLayout(a);main.setGravity(Gravity.CENTER_VERTICAL);main.setPadding(a.dp(enclosed?5:19),a.dp(7),0,a.dp(7));main.setMinimumHeight(a.dp(enclosed?58:65));
  Look.Flag flag=new Look.Flag(a,Look.flag(n.optString("name")));LinearLayout.LayoutParams f=new LinearLayout.LayoutParams(a.dp(29),a.dp(22));f.rightMargin=a.dp(17);main.addView(flag,f);
  LinearLayout texts=a.vertical();TextView title=a.strong(name(n)+(favorite?"  ★":""),14);title.setMaxLines(2);texts.addView(title);
  String detail=(favorite&&!group(n).isEmpty()?group(n)+" · ":"")+n.optString("kind").toUpperCase(Locale.ROOT)+" · "+n.optString("net")+" · "+n.optString("security");
  TextView secondary=a.text(detail,12,Look.SECONDARY);secondary.setMaxLines(2);texts.addView(secondary);main.addView(texts,new LinearLayout.LayoutParams(0,-2,1));
  content.addView(main,new LinearLayout.LayoutParams(0,-2,1));content.addView(ping(n,false),new LinearLayout.LayoutParams(a.dp(n.optString("kind").equals("olcrtc")?86:72),a.dp(29)));
  main.setOnClickListener(v->a.selectNode(n));main.setOnLongClickListener(v->{a.nodeMenu(n);return true;});
  Look.Swipe wrapper=new Look.Swipe(a,content,()->{JSONObject stars=prefs.optJSONObject("stars");put(stars,n.optString("id"),!stars.optBoolean(n.optString("id")));save();a.servers();},()->a.removeServer(n));
  wrapper.favoriteState(favorite);wrapper.allowFullDelete=remoteNodes.contains(n.optString("id"));
  target.addView(wrapper,new LinearLayout.LayoutParams(-1,-2));
 }
}
