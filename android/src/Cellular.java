package io.github.dexsium.novavpn;

import android.net.*;
import javax.net.ssl.*;
import java.net.*;
import java.util.*;
import java.util.concurrent.*;
import static io.github.dexsium.novavpn.Art.*;
final class Cellular {
 static final int CHECKING=0,ON=1,OFF=2,UNKNOWN=3;
 static final ExecutorService sockets=Executors.newFixedThreadPool(4);
 final MainActivity a;long checked,generation;Network network;boolean busy;
 volatile int state=CHECKING;
 volatile Boolean local,external;
 Cellular(MainActivity a){this.a=a;}
 static int classify(boolean y,boolean v,boolean g,boolean h){return g||h?OFF:y||v?ON:UNKNOWN;}
 int color(){return state==ON?0xffa1e3bd:state==OFF?0xffff968c:state==UNKNOWN?0xffffcc6b:0xff9fceff;}
 String value(){return state==ON?"ON":state==OFF?"OFF":state==UNKNOWN?"—":"…";}
 String explanation(){return state==ON?"Похоже, оператор включил белый список.":state==OFF?"Признаков белого списка у оператора нет.":state==UNKNOWN?"Определить режим оператора пока не удалось.":"Проверяем доступность четырёх сайтов через сотовую сеть.";}
 boolean mobile(){
  ConnectivityManager cm=a.getSystemService(ConnectivityManager.class);
  Network n=cm.getActiveNetwork();NetworkCapabilities cap=cm.getNetworkCapabilities(n);
  return cap!=null&&cap.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)&&!cap.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)&&!cap.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET);
 }
 void stop(){generation++;network=null;state=CHECKING;local=external=null;busy=false;checked=0;}
 boolean poll(){
  ConnectivityManager cm=a.getSystemService(ConnectivityManager.class);Network n=cm.getActiveNetwork();
  if(!mobile()){if(network!=null)stop();return false;}
  if(n==null)return false;
  if(!n.equals(network)){stop();network=n;}
  if(busy||android.os.SystemClock.elapsedRealtime()-checked<60000)return true;
  busy=true;long gen=generation;
  Data.work.execute(()->{
   List<Future<Boolean>> work=new ArrayList<>();String[] hosts={"yandex.ru","vk.com","google.com","github.com"};
   for(String host:hosts)work.add(sockets.submit(()->probe(n,host)));
   boolean[] results=new boolean[4];long end=System.nanoTime()+TimeUnit.SECONDS.toNanos(8);
   for(int i=0;i<4;i++)try{results[i]=work.get(i).get(Math.max(1,end-System.nanoTime()),TimeUnit.NANOSECONDS);}catch(Exception ignored){}
   for(Future<Boolean> f:work)if(!f.isDone())f.cancel(true);
   a.runOnUiThread(()->{
    if(gen!=generation||!a.foreground||!n.equals(cm.getActiveNetwork()))return;
    busy=false;checked=android.os.SystemClock.elapsedRealtime();local=results[0]||results[1];external=results[2]||results[3];
    state=classify(results[0],results[1],results[2],results[3]);
    if(a.dashboard!=null)a.dashboard.badge();
   });
  });return true;
 }
 static boolean probe(Network n,String host){
  try{
   InetAddress[] addresses=n.getAllByName(host);InetAddress chosen=addresses[0];
   for(InetAddress addr:addresses)if(addr instanceof Inet4Address){chosen=addr;break;}
   try(Socket physical=n.getSocketFactory().createSocket()){
    physical.connect(new InetSocketAddress(chosen,443),2500);physical.setSoTimeout(2500);
    try(SSLSocket tls=(SSLSocket)((SSLSocketFactory)SSLSocketFactory.getDefault()).createSocket(physical,host,443,true)){
     SSLParameters p=tls.getSSLParameters();p.setEndpointIdentificationAlgorithm("HTTPS");p.setServerNames(Collections.singletonList(new SNIHostName(host)));tls.setSSLParameters(p);tls.setSoTimeout(2500);tls.startHandshake();return true;
    }
   }
  }catch(Exception e){return false;}
 }
 void details(){
  LinearDetails ui=new LinearDetails(a,this);a.overlay(ui.content);
 }
 static final class LinearDetails{
  final android.widget.LinearLayout content;
  LinearDetails(MainActivity a,Cellular model){
   content=a.vertical();content.setPadding(a.dp(21),a.dp(23),a.dp(21),a.dp(19));content.setBackground(new Dialogs.Surface(a));
   android.widget.LinearLayout head=new android.widget.LinearLayout(a);head.setGravity(android.view.Gravity.CENTER_VERTICAL);
   Art icon=new Art(a,"cell",0xff6092ff);icon.setPadding(a.dp(8),a.dp(8),a.dp(8),a.dp(8));icon.setBackground(a.bg(0x302a66d0,0x776a91cb,12));head.addView(icon,new android.widget.LinearLayout.LayoutParams(a.dp(46),a.dp(46)));
   android.widget.TextView title=a.strong("Белый список\nоператора",20);android.widget.LinearLayout.LayoutParams lp=new android.widget.LinearLayout.LayoutParams(0,-2,1);lp.leftMargin=a.dp(14);head.addView(title,lp);content.addView(head);
   a.gap(content,13);content.addView(a.text(model.explanation(),14,WHITE));a.gap(content,13);
   android.widget.LinearLayout box=a.vertical();box.setPadding(a.dp(15),a.dp(12),a.dp(15),a.dp(12));box.setBackground(a.bg(0x1570abef,0x996c98c5,13));content.addView(box);
   result(a,box,model.local,"Яндекс или VK доступны","Яндекс и VK не ответили","Проверяем Яндекс и VK");
   a.gap(box,7);result(a,box,model.external,"Google или GitHub доступны","Google и GitHub не ответили","Проверяем Google и GitHub");
   a.gap(content,13);content.addView(a.text("Проверка идёт напрямую через сотовую сеть. Маршрутизация VPN не меняется.",13,0xffbdcced));
   a.gap(content,19);content.addView(a.primary("Понятно",()->a.closeOverlay()));
  }
  void result(MainActivity a,android.widget.LinearLayout box,Boolean yes,String success,String fail,String pending){
   android.widget.LinearLayout row=new android.widget.LinearLayout(a);row.setGravity(android.view.Gravity.CENTER_VERTICAL);
   android.widget.TextView icon=a.strong(yes==null?"◷":yes?"✓":"—",19);icon.setTextColor(yes==null?0xff9fceff:yes?MINT:0xffffcc6b);
   row.addView(icon,new android.widget.LinearLayout.LayoutParams(a.dp(30),-2));row.addView(a.text(yes==null?pending:yes?success:fail,14,WHITE),new android.widget.LinearLayout.LayoutParams(0,-2,1));box.addView(row);
  }
 }
}
