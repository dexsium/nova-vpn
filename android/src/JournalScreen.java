package io.github.dexsium.novavpn;
import android.content.*;
import android.text.*;
import android.view.*;
import android.widget.*;
import org.json.*;
import java.util.*;
import static io.github.dexsium.novavpn.Art.*;
final class JournalScreen{
 final MainActivity a;String query="",network="";LinearLayout rows;TextView summary;long revision;final Set<String> expanded=new HashSet<>();
 JournalScreen(MainActivity a){this.a=a;}
 List<JSONObject> visible(){return Journal.filter(Journal.snapshot(),query,network);}
 void draw(){
  a.screen="";a.base(true);a.heading("Журнал",false);Art clear=new Art(a,"trash",0xffff7169);clear.setPadding(a.dp(10),a.dp(10),a.dp(10),a.dp(10));clear.setContentDescription("Очистить журнал");android.widget.FrameLayout.LayoutParams cp=new android.widget.FrameLayout.LayoutParams(a.dp(44),a.dp(44),Gravity.RIGHT);a.topBar.addView(clear,cp);clear.setOnClickListener(v->{if(!Journal.snapshot().isEmpty())Dialogs.confirm(a,"Удалить все записи журнала?","Записи будут удалены с этого устройства.","Удалить все записи",true,()->{Journal.clear();update(true);});});
  EditText search=new EditText(a);search.setText(query);search.setSingleLine();search.setTextSize(15);search.setTextColor(WHITE);search.setHintTextColor(GRAY);search.setHint("Сервер, сеть, этап или результат");search.setBackground(a.bg(0x14ffffff,0,10));search.setPadding(a.dp(12),0,a.dp(12),0);a.page.addView(search,new LinearLayout.LayoutParams(-1,a.dp(38)));a.gap(a.page,14);
  LinearLayout controls=a.listPanel();Look.row(a,controls,"Сеть",null,network.isEmpty()?"Все сети":Journal.networkName(network),()->{String[] types={"","wifi","cellular","ethernet","offline","unknown"},names={"Все сети","Wi-Fi","Сотовая сеть","Ethernet","Нет сетевого пути","Сеть не определена"};Dialogs.menu(a,"Сеть",names,Arrays.asList(types).indexOf(network),i->{network=types[i];draw();});});Look.line(controls,0);
  Look.row(a,controls,"Скопировать","file",null,()->copy(Journal.report(visible(),false)));Look.line(controls,0);Look.row(a,controls,"Экспорт TXT или JSONL",null,null,()->{List<JSONObject> snapshot=visible();if(!snapshot.isEmpty())export(snapshot,false);});Look.line(controls,0);
  LinearLayout help=Look.row(a,controls,"Где найти отчёт об отключении?",null,null,null);TextView text=a.text("Сохраните время отключения и версию в строке «Подключение VPN». Экспорт использует UTC. Системный отчёт о сбое Android можно получить через «Отчёт об ошибке» в параметрах разработчика. При обычном отключении отдельного отчёта о сбое может не быть.",13,GRAY);text.setPadding(0,a.dp(8),0,a.dp(12));text.setVisibility(View.GONE);controls.addView(text);help.setOnClickListener(v->text.setVisibility(text.getVisibility()==View.GONE?View.VISIBLE:View.GONE));
  summary=a.text("",12,GRAY);summary.setPadding(a.dp(4),0,a.dp(4),a.dp(14));a.page.addView(summary);rows=a.vertical();a.page.addView(rows);update(true);
  search.addTextChangedListener(new TextWatcher(){public void beforeTextChanged(CharSequence s,int x,int c,int y){}public void onTextChanged(CharSequence s,int st,int before,int count){query=s.toString();update(true);}public void afterTextChanged(Editable e){}});
 }
 void update(boolean force){
  if(rows==null||!force&&revision==Journal.revision)return;revision=Journal.revision;rows.removeAllViews();List<JSONObject> all=visible();summary.setText("В буфер попадут показанные записи ("+all.size()+"). Вместо имён и адресов серверов используются псевдонимы.");
  if(all.isEmpty()){rows.addView(a.text(Journal.snapshot().isEmpty()?"Событий пока нет":"Нет совпадений",15,GRAY));return;}
  for(JSONObject event:all)row(event);
 }
 void row(JSONObject e){
  String id=e.optString("id");LinearLayout p=a.vertical();p.setPadding(a.dp(15),a.dp(13),a.dp(15),a.dp(13));p.setBackground(a.bg(0x14ffffff,0,0));LinearLayout head=a.vertical();
  head.addView(a.text(Journal.title(e.optString("stage"))+" · "+e.optString("app_version"),12,GRAY));if(!e.optString("name").isEmpty()){head.addView(a.strong(e.optString("name"),17));head.addView(a.text(e.optString("node"),12,GRAY));}a.gap(head,5);
  String type=e.optString("network_type");int color=type.equals("wifi")?0xff609fff:type.equals("cellular")?MINT:0xffffbf72;
  TextView tag=a.text(Journal.networkName(type),12,color);tag.setPadding(a.dp(8),a.dp(3),a.dp(8),a.dp(3));tag.setBackground(a.bg((color&0xffffff)|0x20000000,0,20));head.addView(tag,new LinearLayout.LayoutParams(-2,-2));a.gap(head,4);
  String state=e.optString("state");head.addView(a.text(e.optString("result"),15,state.equals("ok")?MINT:state.matches("failed|timeout")?0xffffbf78:WHITE));
  String time=e.optString("ts");try{time=java.time.Instant.parse(time).atZone(java.time.ZoneId.systemDefault()).format(java.time.format.DateTimeFormatter.ofPattern("d MMM yyyy, HH:mm:ss",new Locale("ru")));}catch(Exception ignored){}
  head.addView(a.text(time+(e.optLong("duration_ms")>0?" · "+e.optLong("duration_ms")+" мс":""),12,GRAY));LinearLayout disclosure=new LinearLayout(a);disclosure.setGravity(Gravity.CENTER_VERTICAL);disclosure.addView(head,new LinearLayout.LayoutParams(0,-2,1));TextView arrow=a.text(expanded.contains(id)?"⌃":"⌄",20,BLUE);disclosure.addView(arrow);p.addView(disclosure);
  LinearLayout details=a.vertical();a.gap(details,8);for(String key:new String[]{"address","profile","network_type","attempt_id"})if(e.has(key)){TextView detail=a.text(key.equals("network_type")?Journal.networkName(e.optString(key)):e.optString(key),13,Look.SECONDARY);detail.setTextIsSelectable(true);details.addView(detail);}details.addView(a.flat("Скопировать запись",()->copy(Journal.report(Collections.singletonList(e),false))));details.addView(a.flat("Удалить запись",()->{Journal.remove(id);update(true);}));details.setVisibility(expanded.contains(id)?View.VISIBLE:View.GONE);p.addView(details);disclosure.setOnClickListener(v->{if(!expanded.add(id))expanded.remove(id);details.setVisibility(expanded.contains(id)?View.VISIBLE:View.GONE);arrow.setText(expanded.contains(id)?"⌃":"⌄");});
  Look.Swipe wrapper=new Look.Swipe(a,p,null,()->{Journal.remove(id);update(true);});LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-1,-2);lp.bottomMargin=a.dp(1);rows.addView(wrapper,lp);
 }
 void copy(String text){if(text.isEmpty())return;((android.content.ClipboardManager)a.getSystemService(Context.CLIPBOARD_SERVICE)).setPrimaryClip(ClipData.newPlainText("Nova VPN",text));Toast.makeText(a,"Скопировано",Toast.LENGTH_SHORT).show();}
 void export(List<JSONObject> snapshot,boolean json){a.openPage("Экспорт",()->exportBody(snapshot,json));}
 void exportBody(List<JSONObject> snapshot,boolean json){
  a.screen="journal-export";a.base(true);a.heading("Экспорт",true);LinearLayout formats=new LinearLayout(a);formats.addView(a.button(json?"TXT":"✓ TXT",()->exportBody(snapshot,false)),new LinearLayout.LayoutParams(0,-2,1));formats.addView(a.button(json?"✓ JSONL":"JSONL",()->exportBody(snapshot,true)),new LinearLayout.LayoutParams(0,-2,1));a.page.addView(formats);a.gap(a.page,12);String report=Journal.report(snapshot,json);a.page.addView(a.button("Скопировать",()->copy(report)));a.page.addView(a.button("Поделиться",()->a.startActivity(Intent.createChooser(new Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT,report),"Экспорт "+(json?"JSONL":"TXT")))));TextView preview=a.text(report,12,GRAY);preview.setTypeface(android.graphics.Typeface.MONOSPACE);preview.setTextIsSelectable(true);a.page.addView(preview);
 }
}
