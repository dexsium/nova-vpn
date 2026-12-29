package io.github.dexsium.novavpn;
import java.net.*;
import java.io.*;
import javax.net.ssl.*;
import org.json.*;
final class PingResult {
 static String response(JSONObject out){
  String code=out.optString("Code");
  switch(code){
   case "ok":return Math.max(1,out.optLong("Milliseconds"))+" мс";
   case "timeout":return "Таймаут";
   case "cancelled":return "Отменено";
   case "notFound":return "Ошибка DNS";
   case "refused":return "Отклонено";
   case "reset":return "Сброшено";
   case "limit":return "Лимит исчерпан";
   case "http":return "HTTP "+out.optInt("Status");
   case "profile":return "Ошибка профиля";
   case "invalid":return "Проверьте настройки";
   case "icmpUnavailable":case "denied":return "Недоступно";
   case "large":return "Большой ответ";
   default:return "Ошибка соединения";
  }
 }
 static String failure(Throwable error,boolean cancelled){
  if(cancelled)return "Отменено";
  for(Throwable e=error;e!=null;e=e.getCause()){
   if(e instanceof SocketTimeoutException||e instanceof java.util.concurrent.TimeoutException)return "Таймаут";
   if(e instanceof UnknownHostException)return "Ошибка DNS";
   if(e instanceof SSLException)return "Ошибка TLS";
   if(e instanceof ConnectException)return "Соединение отклонено";
  }
  return "Ошибка соединения";
 }
}
