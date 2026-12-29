package io.github.dexsium.novavpn;

import java.net.URI;
import org.json.*;

/** Standard explicit Xray-JSON endpoint, preserving Nova's own identity. */
final class SourceFormat {
    static String jsonURL(String input){
        try{
            URI u=new URI(input);String path=u.getPath();
            if(!"https".equals(u.getScheme())||u.getHost()==null||u.getUserInfo()!=null||u.getQuery()!=null||u.getFragment()!=null||path==null||!path.matches("/(?:sub/)?[A-Za-z0-9_-]{8,128}/?"))return null;
            if(path.endsWith("/"))path=path.substring(0,path.length()-1);
            return new URI("https",null,u.getHost(),u.getPort(),path+"/json",null,null).toASCIIString();
        }catch(Exception e){return null;}
    }
    static boolean json(String body){String v=body.replace("\uFEFF","").trim();return v.startsWith("[")||v.startsWith("{");}
    static int configs(String body){
        if(!json(body))return 0;
        try{String v=body.replace("\uFEFF","").trim();return v.startsWith("[")?new JSONArray(v).length():1;}catch(Exception e){return 0;}
    }
}
