package io.github.dexsium.novavpn;

import android.content.Context;
import android.util.AtomicFile;
import engine.Engine;
import java.io.*;
import java.security.MessageDigest;
import org.json.*;
import static io.github.dexsium.novavpn.Data.*;

final class EngineAssets {
    private static boolean ready;
    static String digest(InputStream input,OutputStream output,long maximum)throws Exception{
        MessageDigest hash=MessageDigest.getInstance("SHA-256");long size=0;
        try(InputStream in=input){byte[] b=new byte[16384];int n;while((n=in.read(b))!=-1){size+=n;if(size>maximum)throw new IOException();hash.update(b,0,n);if(output!=null)output.write(b,0,n);}}
        StringBuilder s=new StringBuilder();for(byte b:hash.digest())s.append(String.format(java.util.Locale.ROOT,"%02x",b&255));return s.toString();
    }
    static synchronized void prepare(Context context)throws Exception{
        if(ready)return;if(context==null)throw new IOException();
        File directory=new File(context.getNoBackupFilesDir(),"xray-data");if(!directory.isDirectory()&&!directory.mkdirs())throw new IOException();
        JSONObject meta=new JSONObject(txt(read(context.getAssets().open("geodata.json"),16384)));
        int count=0;
        for(JSONObject asset:items(meta.getJSONArray("files"))){
            String name=asset.getString("name");if(!name.equals("geoip.dat")&&!name.equals("geosite.dat"))continue;
            long size=asset.getLong("size");String expected=asset.getString("sha256");if(size<1||size>33554432||!expected.matches("[a-f0-9]{64}"))throw new IOException();
            File target=new File(directory,name);boolean valid=target.isFile()&&target.length()==size&&digest(new FileInputStream(target),null,size).equals(expected);
            if(!valid){
                AtomicFile file=new AtomicFile(target);FileOutputStream out=null;
                try{out=file.startWrite();String actual=digest(context.getAssets().open(name),out,size);if(!actual.equals(expected))throw new IOException();file.finishWrite(out);out=null;}
                finally{if(out!=null)file.failWrite(out);}
            }
            count++;
        }
        if(count!=2||!Engine.configureAssets(directory.getAbsolutePath()))throw new IOException();ready=true;
    }
}
