package io.github.dexsium.novavpn;
import android.content.*;
import android.text.*;
import android.view.*;
import android.widget.*;
import org.json.*;
import java.util.*;
import static io.github.dexsium.novavpn.Art.*;
final class JournalScreen{
 final MainActivity a;String query="",network="";ListView rows;BaseAdapter adapter;List<JSONObject> displayed=new ArrayList<>();TextView summary;long revision;final Set<String> expanded=new HashSet<>();
 JournalScreen(MainActivity a){this.a=a;}
 List<JSONObject> visible(){return Journal.filter(Journal.snapshot(),query,network);}
 void draw(){
  a.screen="";a.base(true);a.heading("Журнал",false);Art clear=new Art(a,"trash",0xffff7169);clear.setPadding(a.dp(10),a.dp(10),a.dp(10),a.dp(10));clear.setContentDescription("Очистить журнал");android.widget.FrameLayout.LayoutParams cp=new android.widget.FrameLayout.LayoutParams(a.dp(44),a.dp(44),Gravity.RIGHT);a.topBar.addView(clear,cp);clear.setOnClickListener(v->{if(!Journal.snapshot().isEmpty())Dialogs.confirm(a,"Удалить все записи журнала?","Записи будут удалены с этого устройства.","Удалить все записи",true,()->{Journal.clear();update(true);});});
  EditText search=new EditText(a);search.setText(query);search.setSingleLine();search.setTextSize(15);search.setTextColor(WHITE);search.setHintTextColor(GRAY);search.setHint("Сервер, сеть, этап или результат");search.setBackground(a.bg(0x14ffffff,0,10));search.setPadding(a.dp(12),0,a.dp(12),0);a.page.addView(search,new LinearLayout.LayoutParams(-1,a.dp(38)));a.gap(a.page,14);
  LinearLayout controls=a.listPanel();Look.row(a,controls,"Сеть",null,network.isEmpty()?"Все сети":Journal.networkName(network),()->{String[] types={"","wifi","cellular","ethernet","offline","unknown"},names={"Все сети","Wi-Fi","Сотовая сеть","Ethernet","Нет сетевого пути","Сеть не определена"};Dialogs.menu(a,"Сеть",names,Arrays.asList(types).indexOf(network),i->{network=types[i];draw();});});Look.line(controls,0);
  Look.row(a,controls,"Скопировать","file",null,()->copy(Journal.report(visible(),false)));Look.line(controls,0);Look.row(a,controls,"Экспорт TXT или JSONL",null,null,()->{List<JSONObject> snapshot=visible();if(!snapshot.isEmpty())export(snapshot,false);});Look.line(controls,0);
  LinearLayout help=Look.row(a,controls,"Где найти отчёт об отключении?",null,null,null);TextView text=a.text("Сохраните время отключения и версию в строке «Подключение VPN». Экспорт использует UTC. Системный отчёт о сбое Android можно получить через «Отчёт об ошибке» в параметрах разработчика. При обычном отключении отдельного отчёта о сбое может не быть.",13,GRAY);text.setPadding(0,a.dp(8),0,a.dp(12));text.setVisibility(View.GONE);controls.addView(text);help.setOnClickListener(v->text.setVisibility(text.getVisibility()==View.GONE?View.VISIBLE:View.GONE));
  summary=a.text("",12,GRAY);summary.setPadding(a.dp(4),0,a.dp(4),a.dp(14));a.page.addView(summary);
  rows=ListScreen.attach(a,0);adapter=new BaseAdapter(){public int getCount(){return displayed.isEmpty()?1:displayed.size();}public Object getItem(int i){return displayed.isEmpty()?null:displayed.get(i);}public long getItemId(int i){return displayed.isEmpty()?0:displayed.get(i).optString("id").hashCode();}public View getView(int i,View recycled,ViewGroup parent){if(!displayed.isEmpty())return row(displayed.get(i),i);TextView empty=a.text(Journal.snapshot().isEmpty()?"Событий пока нет":"Нет совпадений",15,GRAY);empty.setPadding(a.dp(20),a.dp(15),a.dp(20),a.dp(15));return empty;}};rows.setAdapter(adapter);update(true);
  search.addTextChangedListener(new TextWatcher(){public void beforeTextChanged(CharSequence s,int x,int c,int y){}public void onTextChanged(CharSequence s,int st,int before,int count){query=s.toString();update(true);}public void afterTextChanged(Editable e){}});
 }
 void update(boolean force){
  if(rows==null||!force&&revision==Journal.revision)return;revision=Journal.revision;List<JSONObject> all=visible();displayed=all;summary.setText("В буфер попадут показанные записи ("+all.size()+"). Вместо имён и адресов серверов используются псевдонимы.");
  if(adapter!=null)adapter.notifyDataSetChanged();
 }
 View row(JSONObject e,int index){
  String id=e.optString("id");LinearLayout p=a.vertical();p.setPadding(a.dp(15),a.dp(13),a.dp(15),a.dp(13));p.setBackground(a.bg(0x14ffffff,0,index==0||index==displayed.size()-1?10:0));LinearLayout head=a.vertical();
  head.addView(a.text(Journal.title(e.optString("stage"))+" · "+e.optString("app_version"),12,GRAY));if(!e.optString("name").isEmpty()){head.addView(a.strong(e.optString("name"),17));head.addView(a.text(e.optString("node"),12,GRAY));}a.gap(head,5);
  String attempt=e.optString("attempt_id");if(!attempt.isEmpty())head.addView(a.text("№"+attempt.substring(0,Math.min(8,attempt.length())),12,GRAY));
  String type=e.optString("network_type");int color=type.equals("wifi")?0xff007aff:type.equals("cellular")?0xff34c759:type.equals("ethernet")?0xff30b0c7:type.equals("offline")?0xffff9f0a:GRAY;
  TextView tag=a.text(Journal.networkName(type),12,color);tag.setPadding(a.dp(8),a.dp(3),a.dp(8),a.dp(3));tag.setBackground(a.bg((color&0xffffff)|0x20000000,0,20));head.addView(tag,new LinearLayout.LayoutParams(-2,-2));a.gap(head,4);
  String state=e.optString("state");head.addView(a.text(e.optString("result"),15,state.equals("ok")?0xff34c759:state.matches("failed|timeout")?0xffff9f0a:WHITE));
  String time=e.optString("ts");try{time=java.time.Instant.parse(time).atZone(java.time.ZoneId.systemDefault()).format(java.time.format.DateTimeFormatter.ofPattern("d MMM yyyy, HH:mm:ss",new Locale("ru")));}catch(Exception ignored){}
  head.addView(a.text(time+(e.optLong("duration_ms")>0?" · "+e.optLong("duration_ms")+" мс":""),12,GRAY));LinearLayout disclosure=new LinearLayout(a);disclosure.setGravity(Gravity.CENTER_VERTICAL);disclosure.addView(head,new LinearLayout.LayoutParams(0,-2,1));TextView arrow=a.text(expanded.contains(id)?"⌃":"⌄",20,BLUE);disclosure.addView(arrow);p.addView(disclosure);
  LinearLayout details=a.vertical();a.gap(details,8);for(String key:new String[]{"address","profile","network_type","attempt_id"})if(e.has(key)){TextView detail=a.text(key.equals("network_type")?Journal.networkName(e.optString(key)):e.optString(key),13,Look.SECONDARY);detail.setTextIsSelectable(true);details.addView(detail);}details.addView(a.flat("Скопировать запись",()->copy(Journal.report(Collections.singletonList(e),false))));details.setVisibility(expanded.contains(id)?View.VISIBLE:View.GONE);p.addView(details);disclosure.setOnClickListener(v->{if(!expanded.add(id))expanded.remove(id);details.setVisibility(expanded.contains(id)?View.VISIBLE:View.GONE);arrow.setText(expanded.contains(id)?"⌃":"⌄");});
  Look.Swipe wrapper=new Look.Swipe(a,p,null,()->{Journal.remove(id);update(true);});LinearLayout outside=a.vertical();outside.setPadding(a.dp(16),0,a.dp(16),0);outside.addView(wrapper,new LinearLayout.LayoutParams(-1,-2));if(index+1<displayed.size())Look.line(outside,a.dp(15));return outside;
 }
 void copy(String text){if(text.isEmpty())return;((android.content.ClipboardManager)a.getSystemService(Context.CLIPBOARD_SERVICE)).setPrimaryClip(ClipData.newPlainText("Nova VPN",text));Toast.makeText(a,"Скопировано",Toast.LENGTH_SHORT).show();}
 void export(List<JSONObject> snapshot,boolean json){a.openPage("Экспорт",()->exportBody(snapshot,json));}
 void exportBody(List<JSONObject> snapshot,boolean json){
  a.screen="journal-export";a.base(true);a.heading("Экспорт",true);LinearLayout formats=new LinearLayout(a);formats.setBackground(a.bg(0x20ffffff,0,8));TextView txt=a.flat("TXT",()->exportBody(snapshot,false)),jsonl=a.flat("JSONL",()->exportBody(snapshot,true));txt.setBackground(a.bg(json?0:0xff485574,0,7));jsonl.setBackground(a.bg(json?0xff485574:0,0,7));formats.addView(txt,new LinearLayout.LayoutParams(0,a.dp(34),1));formats.addView(jsonl,new LinearLayout.LayoutParams(0,a.dp(34),1));a.page.addView(formats);a.gap(a.page,12);String report=Journal.report(snapshot,json);LinearLayout actions=new LinearLayout(a);actions.addView(a.flat("Скопировать",()->copy(report)),new LinearLayout.LayoutParams(0,-2,1));actions.addView(a.flat("Поделиться",()->a.startActivity(Intent.createChooser(new Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT,report),"Экспорт "+(json?"JSONL":"TXT")))),new LinearLayout.LayoutParams(0,-2,1));a.page.addView(actions);TextView preview=a.text(report,12,GRAY);preview.setTypeface(android.graphics.Typeface.MONOSPACE);preview.setTextIsSelectable(true);a.page.addView(preview);
 }
}
