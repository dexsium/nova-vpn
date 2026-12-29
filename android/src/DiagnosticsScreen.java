package io.github.dexsium.novavpn;
import android.view.*;
import android.widget.*;
import android.content.*;
import org.json.*;
import java.util.*;
import static io.github.dexsium.novavpn.Data.*;
import static io.github.dexsium.novavpn.Art.*;
final class DiagnosticsScreen {
 interface Source {boolean active();Object identity();JSONObject read(boolean full,int action)throws Exception;}
 static Source source=new Source(){public boolean active(){return Vpn.state==Vpn.ON&&Vpn.tunnel!=null;}public Object identity(){return Vpn.tunnel;}public JSONObject read(boolean full,int action)throws Exception{engine.Tunnel t=Vpn.tunnel;if(t==null)throw new java.io.IOException();return new JSONObject(txt(full?t.routeJournal(action):t.routeStatus()));}};
 final MainActivity a;boolean summaryMode,paused,loading,failed;int filter,pending=-1;long epoch,nextRead;Object owner;JSONObject snapshot;String last="";List<JSONObject> visible=new ArrayList<>();
 LinearLayout target,summaryRows;ListView list;BaseAdapter adapter;TextView note,count,copy,pause;final List<TextView> filters=new ArrayList<>();
 DiagnosticsScreen(MainActivity a){this.a=a;}
 void caption(LinearLayout parent,String text){TextView v=a.text(text,12,GRAY);v.setPadding(a.dp(4),a.dp(18),0,a.dp(7));parent.addView(v);}
 void drawSummary(){
  summaryMode=true;a.screen="";a.base(true);a.heading("Диагностика",false);target=a.page;caption(target,"МАРШРУТИЗАЦИЯ");
  LinearLayout panel=a.listPanel();Look.row(a,panel,"Журнал маршрутизации","log",null,()->a.routingLog());summaryRows=a.vertical();panel.addView(summaryRows);
  TextView footer=a.text("Последние решения ядра, новые сверху. Выбор пути не подтверждает доставку. Имена видимых сайтов хранятся только в журнале текущего подключения.",12,GRAY);footer.setPadding(a.dp(4),0,a.dp(4),a.dp(16));target.addView(footer);renderSummary();update(true,0);
 }
 void renderSummary(){
  if(summaryRows==null)return;summaryRows.removeAllViews();
  if(!source.active()){summaryRows.addView(a.text("Для просмотра маршрутов подключите VPN",14,GRAY));return;}
  if(snapshot==null){summaryRows.addView(a.text(failed?"Ядро не ответило. Повторим проверку.":"Ожидаем ответ ядра",14,GRAY));return;}
  Look.line(summaryRows,0);Look.row(a,summaryRows,"Версия правил",null,String.valueOf(snapshot.optLong("version")),null);
  List<JSONObject> events=items(snapshot.optJSONArray("events"));if(events.isEmpty())summaryRows.addView(a.text("Ожидание соединений",14,GRAY));
  for(JSONObject e:events){Look.line(summaryRows,0);LinearLayout r=new LinearLayout(a);r.setGravity(Gravity.CENTER_VERTICAL);r.setPadding(0,a.dp(10),0,a.dp(10));LinearLayout left=a.vertical();left.addView(a.text(RouteReport.route(e),15,e.optString("route").equals("vpn")?MINT:WHITE));if(e.optBoolean("failed")||e.optString("transport").startsWith("DNS/"))left.addView(a.text(RouteReport.result(e),12,e.optBoolean("failed")?0xffffbf78:GRAY));r.addView(left,new LinearLayout.LayoutParams(0,-2,1));LinearLayout right=a.vertical();TextView t=a.text(e.optString("transport")+" · "+RouteReport.why(e),13,WHITE);t.setGravity(Gravity.RIGHT);right.addView(t);if(!e.optString("family").isEmpty()){TextView family=a.text(e.optString("family")+(e.optBoolean("bound")?" · интерфейс сети":""),12,GRAY);family.setGravity(Gravity.RIGHT);right.addView(family);}r.addView(right,new LinearLayout.LayoutParams(0,-2,1));summaryRows.addView(r);}
 }
 void drawJournal(){
  summaryMode=false;a.screen="route-log";a.base(true);a.heading("Журнал маршрутизации",true);target=a.page;
  a.largeHeading.setVisibility(View.GONE);a.compactHeading.setAlpha(1);a.compactHeading=null;
  LinearLayout bar=a.vertical();bar.setPadding(a.dp(18),a.dp(8),a.dp(18),0);bar.setBackground(a.bg(0xf012192b,0,0));
  LinearLayout segmented=new LinearLayout(a);segmented.setPadding(a.dp(3),a.dp(3),a.dp(3),a.dp(3));segmented.setBackground(a.bg(0x24ffffff,0,8));filters.clear();String[] labels={"Все","Ошибки","DNS","APNs"};
  for(int i=0;i<4;i++){final int index=i;TextView button=a.text(labels[i],13,WHITE);button.setGravity(Gravity.CENTER);button.setBackground(a.bg(filter==i?0xff485574:0,0,6));button.setOnClickListener(v->{filter=index;epoch++;snapshot=null;last="";for(int j=0;j<filters.size();j++)filters.get(j).setBackground(a.bg(j==filter?0xff485574:0,0,6));renderJournal();update(true,0);});segmented.addView(button,new LinearLayout.LayoutParams(0,a.dp(28),1));filters.add(button);}bar.addView(segmented);
  LinearLayout buttons=new LinearLayout(a);buttons.setGravity(Gravity.CENTER_VERTICAL);copy=a.flat("▢  Скопировать журнал",()->new JournalScreen(a).copy(report()));copy.setTextSize(14);buttons.addView(copy,new LinearLayout.LayoutParams(0,a.dp(44),1));
  pause=a.flat(paused?"▶":"Ⅱ",()->{paused=!paused;epoch++;pause.setText(paused?"▶":"Ⅱ");pause.setContentDescription(paused?"Возобновить обновление":"Приостановить обновление экрана");if(!paused)update(true,0);renderJournal();});pause.setContentDescription("Приостановить обновление экрана");buttons.addView(pause,new LinearLayout.LayoutParams(a.dp(42),a.dp(44)));
  Art trash=new Art(a,"trash",0xffff7169);trash.setPadding(a.dp(11),a.dp(11),a.dp(11),a.dp(11));trash.setContentDescription("Очистить журнал маршрутизации");trash.setOnClickListener(v->{if(source.active()&&snapshot!=null&&!items(snapshot.optJSONArray("events")).isEmpty())Dialogs.confirm(a,"Очистить журнал маршрутизации?","Будут удалены записи всех фильтров. Основной журнал останется без изменений.","Очистить",true,()->{epoch++;snapshot=null;last="";update(true,1);});});buttons.addView(trash,new LinearLayout.LayoutParams(a.dp(42),a.dp(44)));bar.addView(buttons);
  FrameLayout.LayoutParams bp=new FrameLayout.LayoutParams(-1,a.dp(88));bp.topMargin=a.dp(44);a.body.addView(bar,bp);
  LinearLayout options=a.listPanel();note=a.text("",13,GRAY);note.setPadding(0,a.dp(12),0,a.dp(12));options.addView(note);options.addView(a.text("В копию попадут все видимые имена сайтов и IP, в том числе из фоновых приложений.",12,GRAY));a.gap(options,10);
  TextView footer=a.text("До 96 событий текущего подключения хранятся в памяти. Имена видимых сайтов записываются автоматически. Одинаковый номер связывает попытки одного запроса. Для HTTPS видны только открытые метаданные. Время в копии — UTC.",12,GRAY);footer.setPadding(a.dp(4),0,a.dp(4),a.dp(10));target.addView(footer);
  count=a.text("",12,GRAY);count.setPadding(a.dp(4),a.dp(15),0,a.dp(8));target.addView(count);
  list=ListScreen.attach(a,88);adapter=new BaseAdapter(){public int getCount(){return visible.isEmpty()?1:visible.size();}public Object getItem(int i){return visible.isEmpty()?null:visible.get(i);}public long getItemId(int i){return visible.isEmpty()?0:visible.get(i).optLong("id");}public View getView(int i,View recycled,android.view.ViewGroup parent){return visible.isEmpty()?emptyRow():eventRow(visible.get(i),i);}};list.setAdapter(adapter);renderJournal();update(true,0);
 }
 View emptyRow(){TextView t=a.text(source.active()&&snapshot==null&&!failed?"Загрузка…":"Нет записей по этому фильтру",14,GRAY);t.setPadding(a.dp(20),a.dp(15),a.dp(20),a.dp(15));return t;}
 View eventRow(JSONObject e,int index){
  LinearLayout outside=a.vertical();outside.setPadding(a.dp(16),0,a.dp(16),0);LinearLayout row=a.vertical();row.setPadding(a.dp(14),a.dp(12),a.dp(14),a.dp(12));row.setBackground(a.bg(0x11ffffff,0,index==0||index==visible.size()-1?10:0));outside.addView(row);
  LinearLayout meta=new LinearLayout(a);meta.addView(a.text(RouteReport.time(e,false)+"  "+RouteReport.identity(e),12,GRAY),new LinearLayout.LayoutParams(0,-2,1));meta.addView(a.text(Journal.networkName(e.optString("link")),12,GRAY));row.addView(meta);a.gap(row,6);
  TextView site=a.strong(RouteReport.site(e),16);site.setTextColor(e.optString("host").isEmpty()?GRAY:WHITE);site.setTextIsSelectable(true);row.addView(site);
  for(String value:new String[]{RouteReport.address(e),RouteReport.service(e),RouteReport.operation(e)})if(!value.isEmpty()){TextView text=a.text(value,13,value.equals(RouteReport.service(e))?Visuals.ICE:GRAY);text.setTextIsSelectable(true);row.addView(text);}
  row.addView(a.text(RouteReport.route(e)+" · "+RouteReport.why(e),14,e.optString("route").equals("vpn")?MINT:Visuals.ICE));row.addView(a.text(RouteReport.step(e)+" · "+RouteReport.result(e),14,e.optBoolean("failed")?0xffffbf78:WHITE));a.gap(row,4);row.addView(a.text(RouteReport.mode(e)+" · "+e.optLong("ms")+" мс",12,GRAY));return outside;
 }
 String context(){if(snapshot==null||!source.active())return "";String s="Правила v"+snapshot.optLong("version")+" · список "+(snapshot.optBoolean("enabled")?"включён":"выключен")+" · "+new String[]{"Все события","Только ошибки","Только DNS","Только APNs"}[filter];if(filter==3)s+=" · APNs · "+(visible.isEmpty()?"Нет наблюдаемых записей. Это не доказывает отсутствие соединения.":"Получение данных не подтверждает доставку push.");return s;}
 String report(){return RouteReport.report(visible,visible.isEmpty()&&filter!=3?"":context());}
 void renderJournal(){
  visible=source.active()?RouteReport.visible(snapshot,filter):new ArrayList<>();
  if(note!=null)note.setText(!source.active()?"Подключите VPN для записи событий.":failed?"Ядро не ответило. Показаны последние полученные данные.":paused?"Обновление экрана на паузе. Ядро продолжает запись.":filter==3?"До 24 событий APNs. DNS или служебный init не подтверждают доставку уведомлений.":"Запись событий текущего подключения");
  if(count!=null)count.setText("СОБЫТИЯ · "+visible.size());if(copy!=null)copy.setEnabled(!report().isEmpty());if(pause!=null)pause.setEnabled(source.active());if(adapter!=null)adapter.notifyDataSetChanged();
 }
 void tick(){if(a.tab==2&&a.screen.isEmpty()||a.screen.equals("route-log"))update(false,0);}
 void update(boolean force,int action){
  if(target!=a.page)return;Object current=source.identity();if(owner!=current){owner=current;epoch++;snapshot=null;last="";failed=false;if(!summaryMode)paused=false;}
  if(!source.active()){snapshot=null;if(summaryMode)renderSummary();else renderJournal();return;}
  long now=android.os.SystemClock.elapsedRealtime();if(loading){if(force){if(pending!=1)pending=action;epoch++;}return;}if(!force&&(now<nextRead||!summaryMode&&paused))return;
  loading=true;nextRead=now+2000;long stamp=epoch;boolean full=!summaryMode;int request=action==0&&filter==3&&full?2:action;Object token=current;Source reader=source;LinearLayout page=target;
  work.execute(()->{JSONObject result=null;try{result=reader.read(full,request);}catch(Exception ignored){}final JSONObject value=result;a.runOnUiThread(()->{loading=false;if(pending>=0){int queued=pending;pending=-1;if(target==a.page)update(true,queued);return;}if(stamp!=epoch||a.page!=page||source!=reader||source.identity()!=token||!source.active())return;boolean wasFailed=failed;failed=value==null;if(value!=null){String raw=value.toString();if(raw.equals(last)&&!failed&&!wasFailed)return;last=raw;snapshot=value;}if(summaryMode)renderSummary();else renderJournal();});});
 }
}
