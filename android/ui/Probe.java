package io.github.dexsium.novaprobe;

import android.app.*;
import android.os.*;
import java.net.*;
import java.io.*;

/** Separate UID: unlike Nova's own protected sockets, this request must traverse TUN. */
public final class Probe extends Instrumentation {
    boolean dns;
    public void onCreate(Bundle b){super.onCreate(b);dns=b.getString("dns","").equals("true");start();}
    public void onStart(){
        Bundle result=new Bundle();HttpURLConnection c=null;
        try{
            c=(HttpURLConnection)new URL("http://"+(dns?"nova-fixture.test":"10.0.2.2")+":18090/nova").openConnection();
            c.setConnectTimeout(15000);c.setReadTimeout(15000);c.setUseCaches(false);
            if(c.getResponseCode()!=200)throw new IOException("HTTP status");
            ByteArrayOutputStream body=new ByteArrayOutputStream();
            try(InputStream in=c.getInputStream()){byte[] b=new byte[128];int n;while((n=in.read(b))!=-1){if(body.size()+n>128)throw new IOException("size");body.write(b,0,n);}}
            if(!body.toString("UTF-8").equals("NOVA_VPN_FIXTURE_OK"))throw new IOException("content mismatch");
            result.putString("stream","NOVA_TUN_DATA_PASS\n");finish(Activity.RESULT_OK,result);
        }catch(Throwable e){result.putString("stream","NOVA_TUN_DATA_FAIL "+e.toString()+"\n");finish(Activity.RESULT_CANCELED,result);}
        finally{if(c!=null)c.disconnect();}
    }
}
