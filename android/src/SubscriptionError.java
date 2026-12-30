package io.github.dexsium.novavpn;

import java.io.*;
import java.net.*;
import java.util.*;
import javax.net.ssl.SSLException;
import org.json.*;

/** Classified subscription failures. Never display raw HTTP bodies or exception messages. */
final class SubscriptionError extends IOException {
    final String code;
    final int status;
    final String detail;
    SubscriptionError(String code){this(code,0);}
    SubscriptionError(String code,int status){this(code,status,"");}
    SubscriptionError(String code,int status,String detail){super(code);this.code=code;this.status=status;this.detail=detail;}
    static boolean yes(String value){return value!=null&&value.trim().matches("(?i)true|yes|1");}
    static SubscriptionError response(int status,Map<String,String> headers,String body){
        if(yes(header(headers,"x-hwid-max-devices-reached"))||yes(header(headers,"x-hwid-limit")))return new SubscriptionError("device-limit",status);
        if(yes(header(headers,"x-hwid-not-supported")))return new SubscriptionError("device-unsupported",status);
        String text=reason(body);
        if(Profiles.deviceLimit(text)||text.matches("(?is).*(hwid[_ -]?(?:device[_ -]?)?limit[_ -]?(?:exceeded|reached)|max[_ -]?devices[_ -]?(?:exceeded|reached)|device[_ -]?limit[_ -]?(?:exceeded|reached)).*"))return new SubscriptionError("device-limit",status);
        if(text.matches("(?is).*(hwid[_ -]?not[_ -]?supported|device[_ -]?not[_ -]?supported).*"))return new SubscriptionError("device-unsupported",status);
        if(Profiles.unsupportedApp(text.replace('_',' ')))return new SubscriptionError("app-unsupported",status);
        if(text.matches("(?is).*(traffic[_ -]?limit[_ -]?(?:exceeded|reached)|лимит трафика (?:превышен|исчерпан)).*"))return new SubscriptionError("traffic-limit",status);
        if(text.matches("(?is).*(subscription[_ -]?(?:has[_ -]?)?expired|подписка (?:истекла|закончилась)|срок (?:действия )?подписки ист[её]к).*"))return new SubscriptionError("expired",status);
        if(text.matches("(?is).*(subscription[_ -]?(?:is[_ -]?)?(?:disabled|revoked|suspended)|подписка (?:отключена|заблокирована|отозвана)).*"))return new SubscriptionError("disabled",status);
        String detail=detail(body);
        if(status==401||status==403)return new SubscriptionError("access",status,detail);
        if(status==404||status==410)return new SubscriptionError("not-found",status,detail);
        if(status==429)return new SubscriptionError("rate-limit",status);
        if(status!=200)return new SubscriptionError("http",status,detail);
        if(!detail.isEmpty())return new SubscriptionError("provider",status,detail);
        return null;
    }
    static String detail(String body){
        try{
            JSONObject o=new JSONObject(body);if(o.has("outbounds"))return "";
            String s=reason(o.toString()).replaceAll("[\\p{Cntrl}\\u202A-\\u202E\\u2066-\\u2069]"," ");
            s=s.replaceAll("<[^>]*>"," ").replaceAll("(?i)[a-z][a-z0-9+.-]*://\\S+","[ссылка]");
            s=s.replaceAll("(?i)(password|passwd|token|secret|uuid|x-hwid|key)\\s*[=:]\\s*\\S+","$1=[скрыто]");
            s=s.replaceAll("(?i)[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}","[ID]");
            s=s.replaceAll("[A-Za-z0-9_+./=-]{24,}","[скрыто]").replaceAll("\\s+"," ").trim();
            return s.length()>240?s.substring(0,240)+"…":s;
        }catch(Exception e){return "";}
    }
    static String header(Map<String,String> headers,String key){
        for(Map.Entry<String,String> entry:headers.entrySet())if(key.equalsIgnoreCase(entry.getKey()))return entry.getValue();
        return null;
    }
    static String reason(String body){return reason(body,0);}
    static String reason(String body,int depth){
        if(depth>8)return "";
        String value=body==null?"":body.trim();
        // Inspect only structured error fields or service-record names, never arbitrary configuration values.
        try{
            if(value.startsWith("{")){
                JSONObject o=new JSONObject(value);
                if(o.has("outbounds"))return o.optString("remarks",o.optString("name"));
                StringBuilder out=new StringBuilder();
                for(String key:new String[]{"message","detail","error","code","errorCode","error_code"}){
                    Object v=o.opt(key);
                    if(v instanceof String)out.append(' ').append(v);
                    else if(v instanceof JSONObject)out.append(' ').append(reason(v.toString(),depth+1));
                    else if(v instanceof JSONArray)for(int i=0;i<((JSONArray)v).length();i++)if(((JSONArray)v).opt(i) instanceof String)out.append(' ').append(((JSONArray)v).optString(i));
                }
                return out.toString();
            }
            if(value.startsWith("[")){
                JSONArray a=new JSONArray(value);StringBuilder out=new StringBuilder();
                for(int i=0;i<Math.min(a.length(),512);i++)if(a.optJSONObject(i)!=null)out.append(' ').append(reason(a.optJSONObject(i).toString(),depth+1));
                return out.toString();
            }
        }catch(Exception ignored){return "";}
        if(!value.contains("://"))try{value=Profiles.base(value);}catch(Exception ignored){}
        if(value.contains("://")){
            StringBuilder names=new StringBuilder();
            for(String line:value.split("[\\r\\n]+")){int hash=line.indexOf('#');if(hash>=0)try{names.append(' ').append(Profiles.decode(line.substring(hash+1)));}catch(Exception ignored){}}
            return names.toString();
        }
        return value.length()<=8192?value:"";
    }
    static String code(Throwable error){
        if(error instanceof SubscriptionError)return ((SubscriptionError)error).code;
        if(error instanceof SocketTimeoutException)return "timeout";
        if(error instanceof UnknownHostException)return "dns";
        if(error instanceof SSLException)return "tls";
        if(error instanceof ConnectException)return "connect";
        if(error instanceof SocketException||error instanceof EOFException)return "connection";
        if(error instanceof IOException)return "network";
        return "internal";
    }
    static String summary(Throwable error){return code(error)+(error instanceof SubscriptionError&&((SubscriptionError)error).status>0?" · HTTP "+((SubscriptionError)error).status:"");}
    static String message(Throwable error){
        String result=description(error);
        if(error instanceof SubscriptionError){String detail=((SubscriptionError)error).detail;if(!detail.isEmpty())result+="\nОтвет поставщика: "+detail;}
        return result;
    }
    static String description(Throwable error){
        String code=code(error);int status=error instanceof SubscriptionError?((SubscriptionError)error).status:0;
        switch(code){
            case "device-limit":return "Поставщик сообщил: достигнут лимит устройств. Удалите ненужное устройство в кабинете поставщика и повторите попытку.";
            case "device-unsupported":return "Поставщик не принимает идентификатор этого устройства. Это не сообщение о превышении лимита устройств.";
            case "app-unsupported":return "Поставщик сообщил, что не поддерживает этот клиент, и не выдал совместимый список серверов.";
            case "expired":return "Поставщик сообщил: срок подписки истёк. Продлите её и повторите попытку.";
            case "traffic-limit":return "Поставщик сообщил: лимит трафика подписки исчерпан. Это не лимит устройств.";
            case "disabled":return "Поставщик сообщил: подписка отключена или заблокирована. Проверьте её состояние в кабинете поставщика.";
            case "access":return "Поставщик отказал в доступе к подписке (HTTP "+status+"). Проверьте ссылку и состояние подписки.";
            case "not-found":return "Поставщик не нашёл эту подписку (HTTP "+status+"). Проверьте, что ссылка полная и актуальная.";
            case "rate-limit":return "Поставщик временно ограничил число запросов (HTTP 429). Повторите попытку позже.";
            case "http":return "Сервер подписки вернул HTTP "+status+". Это не подтверждает превышение лимита устройств. Повторите попытку позже.";
            case "provider":return "Поставщик вернул сообщение об ошибке вместо списка серверов.";
            case "timeout":return "Сервер подписки не ответил вовремя. Проверьте соединение и повторите попытку.";
            case "dns":return "Не удалось определить адрес сервера подписки. Проверьте подключение к интернету.";
            case "tls":return "Не удалось проверить защищённое соединение с сервером подписки. Проверьте дату устройства и соединение.";
            case "connect":case "connection":case "network":return "Не удалось связаться с сервером подписки. Проверьте соединение и повторите попытку.";
            case "redirect":return "Ссылка перенаправляет на другой или небезопасный адрес. Используйте прямую HTTPS-ссылку на подписку.";
            case "redirect-loop":return "Сервер подписки повторяет перенаправление. Проверьте актуальную ссылку у поставщика.";
            case "size":return "Ответ поставщика превышает допустимый размер подписки.";
            case "format":return "Поставщик вернул ответ, который не удалось прочитать как подписку или список подключений.";
            case "unsupported-config":return "Список получен, но параметры подключений пока не поддерживаются Nova. Лимит устройств не является причиной этой ошибки.";
            case "empty":return "Поставщик вернул пустой список серверов.";
            case "link":return "Не удалось прочитать ссылку. Вставьте полную HTTPS-ссылку, подключение или Xray JSON.";
            case "storage":return "Список серверов получен, но не удалось сохранить его на устройстве. Повторите попытку.";
            default:return "Не удалось завершить импорт подписки. Код: внутренняя ошибка. Список серверов не был заменён.";
        }
    }
}
