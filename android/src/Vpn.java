package io.github.dexsium.novavpn;

import android.app.*;
import android.content.*;
import android.net.*;
import android.os.*;
import android.system.*;
import engine.*;
import java.util.*;
import java.io.*;
import java.net.*;
import java.util.concurrent.*;
import org.json.*;
import static io.github.dexsium.novavpn.Data.*;

public final class Vpn extends VpnService {
    static final int OFF=0, CONNECTING=1, ON=2, CLOSING=3;
    static volatile int state;
    static volatile String error="";
    static volatile Tunnel tunnel;
    static volatile JSONObject current;
    static volatile long since,up,down;
    static volatile Vpn service;
    static final ExecutorService serial=Executors.newSingleThreadExecutor();
    private volatile boolean closing;
    private ConnectivityManager cm;
    private ConnectivityManager.NetworkCallback observer;

    @Override public int onStartCommand(Intent intent,int flags,int startId){
        if(intent==null||"stop".equals(intent.getAction())){disconnect();return START_NOT_STICKY;}
        if(state!=OFF)return START_NOT_STICKY;
        init(this);current=selected();error="";state=CONNECTING;service=this;closing=false;
        NotificationManager nm=getSystemService(NotificationManager.class);
        nm.createNotificationChannel(new NotificationChannel("tunnel","Подключение VPN",NotificationManager.IMPORTANCE_LOW));
        PendingIntent open=PendingIntent.getActivity(this,0,new Intent(this,MainActivity.class),PendingIntent.FLAG_IMMUTABLE);
        PendingIntent stop=PendingIntent.getService(this,1,new Intent(this,Vpn.class).setAction("stop"),PendingIntent.FLAG_IMMUTABLE);
        startForeground(112,new Notification.Builder(this,"tunnel").setSmallIcon(R.drawable.status)
            .setContentTitle("Nova VPN").setContentText("Управление подключением").setOngoing(true)
            .setContentIntent(open).addAction(new Notification.Action.Builder(null,"Отключить",stop).build()).build());
        JSONObject snapshot=current==null?null:copy(current),rules=copy(prefs.optJSONObject("rules"));
        cm=getSystemService(ConnectivityManager.class);
        serial.execute(()->runTunnel(snapshot,rules));
        return START_NOT_STICKY;
    }
    void disconnect(){closing=true;if(service==this)state=CLOSING;else stopSelf();}
    @Override public void onRevoke(){disconnect();}
    @Override public void onDestroy(){closing=true;super.onDestroy();}
    void updateNetwork(Tunnel t){
        if(closing||t!=tunnel)return;
        Network n=cm.getActiveNetwork();
        NetworkCapabilities cap=cm.getNetworkCapabilities(n);
        LinkProperties lp=cm.getLinkProperties(n);
        int link=cap==null?4:cap.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)?2:
            cap.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)?1:3;
        t.setRouteNetwork(link);
        List<String> dns=new ArrayList<>();
        if(lp!=null)for(InetAddress addr:lp.getDnsServers())dns.add(addr.getHostAddress());
        t.setResolvers(String.join(" ",dns));
    }
    void runTunnel(JSONObject node,JSONObject rules){
        Tunnel t=null;ParcelFileDescriptor tun=null;Thread output=null;
        String step="Подготовка профиля";
        try{
            if(node==null)throw new IOException();
            log("Запуск VPN · "+node.optString("kind"));
            step="Ядро не смогло запустить профиль";
            t=Engine.start(bytes(config(node,false)));
            if(closing)return;
            final Tunnel active=t;tunnel=t;
            observer=new ConnectivityManager.NetworkCallback(){
                @Override public void onAvailable(Network n){updateNetwork(active);}
                @Override public void onLost(Network n){updateNetwork(active);}
                @Override public void onLinkPropertiesChanged(Network n,LinkProperties lp){updateNetwork(active);}
            };
            cm.registerDefaultNetworkCallback(observer);updateNetwork(t);
            Builder b=new Builder().setSession("Nova VPN").setMtu(1280).setMetered(false)
                .addAddress("198.18.0.2",24).addAddress("fd72:6e6f:7661::2",64).setBlocking(true);
            // The core and control plane use physical sockets. Never feed their traffic back to TUN.
            b.addDisallowedApplication(getPackageName());
            step="Не удалось применить маршруты";
            if(node.optString("id").equals("telegram")){
                for(String part:t.telegramRoutes().trim().split("\\s+")){
                    String[] pair=part.split("/");int prefix=Integer.parseInt(pair[1]);
                    if(prefix<8)throw new IOException();
                    b.addRoute(pair[0],prefix);
                }
                b.allowFamily(OsConstants.AF_INET).allowFamily(OsConstants.AF_INET6);
            }else{
                if(!t.prepareRules(bytes(rules))||!t.commitRules(rules.getLong("version")))throw new IOException();
                b.addRoute("0.0.0.0",0).addRoute("::",0).addDnsServer("1.1.1.1").addDnsServer("2606:4700:4700::1111");
            }
            if(closing)return;
            step="Android не разрешил подключение";tun=b.establish();
            if(tun==null)throw new IOException();
            final FileDescriptor fd=tun.getFileDescriptor();
            up=down=0;since=SystemClock.elapsedRealtime();state=ON;log("Туннель запущен");
            step="Соединение с VPN прервано";
            output=new Thread(()->{
                try{
                    while(!closing){
                        byte[] packet=active.read();if(packet==null||packet.length==0)break;
                        if(Os.write(fd,packet,0,packet.length)!=packet.length)break;
                        down+=packet.length;
                    }
                }catch(Exception ignored){}
                if(!closing){error="Не удалось передать ответ VPN";closing=true;}
            },"nova-response");
            output.start();
            StructPollfd poll=new StructPollfd();poll.fd=fd;poll.events=(short)OsConstants.POLLIN;
            StructPollfd[] fds={poll};byte[] buffer=new byte[32768];
            while(!closing){
                if(Os.poll(fds,350)==0)continue;
                if((poll.revents&OsConstants.POLLIN)==0)throw new IOException();
                int n=Os.read(fd,buffer,0,buffer.length);if(n<=0)throw new IOException();
                active.input(Arrays.copyOf(buffer,n));up+=n;
            }
        }catch(Exception|LinkageError e){if(!closing)error=step;log(step+" · "+e.getClass().getSimpleName());}
        finally{
            closing=true;state=CLOSING;tunnel=null;
            if(observer!=null)try{cm.unregisterNetworkCallback(observer);}catch(Exception ignored){}
            if(t!=null)t.stop();
            if(tun!=null)try{tun.close();}catch(Exception ignored){}
            if(output!=null)try{output.join(1000);}catch(InterruptedException ignored){}
            new Handler(Looper.getMainLooper()).post(()->{
                log("VPN отключён");service=null;current=null;state=OFF;stopForeground(STOP_FOREGROUND_REMOVE);stopSelf();
            });
        }
    }
    static String health(boolean refresh){
        Tunnel t=tunnel;JSONObject n=current;
        if(t==null||n==null||state!=ON)return error;
        if(n.optString("id").equals("telegram")){
            long used=t.telegramUsed(refresh);
            if(used<0)return used==-1?"Проверяем лимит…":"Лимит недоступен";
            return used>=50000000?"Лимит исчерпан":String.format(Locale.getDefault(),"Telegram · %.2f из 50 МБ",used/1e6);
        }
        switch((int)t.internetStatus(n.optString("tag"),refresh)){
            case 3:return "Туннель запущен · связь подтверждена (2 из 2)";
            case 2:return "Частичная связь (1 из 2)";
            case 1:return "Туннель запущен · связь не подтверждена";
            default:return "Ждём ответа через VPN…";
        }
    }
}
