package io.github.dexsium.novavpn;
import java.util.*;
import java.time.*;
import java.time.format.*;
import org.json.*;
import static io.github.dexsium.novavpn.Data.*;
final class RouteReport {
 static String route(JSONObject e){if(e.optString("reason").matches("xray-profile|xray-dns"))return "Xray";switch(e.optString("route")){case "vpn":return "VPN";case "direct":return "Напрямую";default:return "Остановлено";}}
 static String why(JSONObject e){switch(e.optString("reason")){case "domain":return "Домен из списка";case "ip":return "IP из списка";case "all":return "Весь трафик";case "xray-profile":return "Правила подписки";case "xray-dns":return "DNS подписки";case "default":return "Вне списка";case "network-dns":return "DNS сети";case "nova-dns":return "DNS Nova";default:return "Маршрут не выбран";}}
 static String mode(JSONObject e){return "Правила v"+e.optLong("version")+" · список "+(e.optBoolean("enabled")?"включён":"выключен");}
 static String identity(JSONObject e){return "№"+e.optLong("flow");}
 static String site(JSONObject e){return e.optString("host").isEmpty()?"Домен неизвестен":e.optString("host");}
 static String address(JSONObject e){String ip=e.optString("address");return ip.isEmpty()?"":(e.optString("transport").startsWith("DNS/")?"DNS-сервер ":"IP назначения ")+ip;}
 static String service(JSONObject e){
  String suffix=e.optString("transport").startsWith("DNS/")?" · только запрос DNS":"";
  switch(e.optString("service")){case "courier":return "APNs · courier"+suffix;case "init":return "APNs · служебный init"+suffix;case "sender":return "APNs · отправка провайдером"+suffix;case "push":return "Apple Push · назначение не уточнено"+suffix;case "candidate":return "Предположительно APNs · сеть Apple и TCP 5223";}
  if(e.optString("transport").startsWith("DNS/"))return "DNS";
  String request=e.optString("request");if(request.matches("TLS|QUIC"))return request;if(!request.isEmpty())return "HTTP";
  switch(e.optInt("port")){case 53:return "Предположительно DNS";case 80:return "Предположительно HTTP";case 123:return e.optString("transport").equals("UDP")?"Предположительно NTP":"";case 443:return e.optString("transport").equals("UDP")?"Предположительно QUIC":"Предположительно HTTPS";case 853:return e.optString("transport").equals("UDP")?"Предположительно DNS поверх QUIC":"Предположительно DNS поверх TLS";default:return "";}
 }
 static String operation(JSONObject e){String s=e.optString("transport"),r=e.optString("request");if(!r.isEmpty())s+=" · "+(s.startsWith("DNS/")||r.matches("TLS|QUIC")?r:"HTTP "+r);if(e.optInt("port")>0)s+=" · порт "+e.optInt("port");if(!e.optString("family").isEmpty())s+=" · "+e.optString("family");return s;}
 static String step(JSONObject e){switch(e.optString("stage")){case "capacity":return "Приём соединения";case "inspect":return "Определение назначения";case "dial":return "Открытие соединения";case "send":return "Отправка запроса";case "read":return e.optBoolean("replySeen")?"Чтение ответа":"Ожидание ответа";case "upload":return e.optString("route").equals("vpn")?"От приложения к ядру VPN":"От приложения к серверу";case "download":return e.optString("route").equals("vpn")?"От ядра VPN к приложению":"От сервера к приложению";case "relay":return "Передача данных";case "deliver":return "Возврат ответа приложению";case "dns":return "Ответ DNS";case "observed":return "Начало запроса";case "reply":return "Первые данные";default:return "Маршрутизация";}}
 static String outcome(JSONObject e){
  String stage=e.optString("stage");if(stage.equals("reply"))return e.optString("service").isEmpty()?"Получены первые данные":"Получены данные, доставка уведомления не подтверждена";
  if(stage.equals("capacity"))return "Достигнут лимит одновременных соединений";if(stage.equals("inspect"))return "Не удалось прочитать начало запроса";
  switch(e.optString("detail")){case "timeout":return "Истекло время ожидания";case "route":return "Нет доступного маршрута к адресу";case "interface":return "Сетевой интерфейс или адрес недоступен";case "refused":return "Соединение отклонено";case "reset":return "Соединение сброшено";case "denied":return "Система запретила сетевой доступ";case "closed":return "Соединение закрыто";case "aborted":return "Соединение прервано";case "cancelled":return "Операция отменена";case "endpoint-closed":return "Локальный сокет закрыт";case "pipe":return "Канал передачи закрыт";case "nxdomain":return "NXDOMAIN · DNS не нашёл домен";case "servfail":return "SERVFAIL · DNS не смог обработать запрос";case "refused-dns":return "REFUSED · DNS отклонил запрос";case "malformed":return "Некорректный формат ответа DNS";case "mismatch":return "Ответ DNS не соответствует запросу";case "empty":return "DNS ответил без записей этого типа";case "truncated":return "Сокращённый ответ DNS, возможен повтор по TCP";}
  String detail=e.optString("detail");if(detail.startsWith("rcode-"))return "Код ошибки DNS "+detail.substring(6);
  if(e.optBoolean("failed"))return "Ошибка, точная причина неизвестна";
  if(stage.equals("dns"))return "DNS вернул ответ";if(stage.equals("observed"))return "Запрос получен от приложения";
  if(e.optString("route").equals("vpn"))return "Передано ядру VPN, доставка не подтверждена";
  return e.optString("transport").equals("TCP")?"TCP-соединение установлено":"UDP-сокет открыт, ответ не подтверждён";
 }
 static String result(JSONObject e){String s=outcome(e);if(e.optBoolean("failed")&&e.has("replySeen"))s+=" · "+(e.optBoolean("replySeen")?"Получены данные до ошибки":"Данные ответа пока не получены");return s;}
 static List<JSONObject> visible(JSONObject snapshot,int filter){List<JSONObject> rows=new ArrayList<>();if(snapshot==null)return rows;for(JSONObject e:items(snapshot.optJSONArray("events")))if(filter==2&&!e.optString("transport").startsWith("DNS/"))continue;else if(filter==1&&!e.optBoolean("failed"))continue;else rows.add(e);return rows;}
 static String time(JSONObject e,boolean utc){try{Instant t=Instant.ofEpochMilli(e.optLong("time"));return utc?DateTimeFormatter.ISO_INSTANT.format(t):t.atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("HH:mm:ss",new Locale("ru")));}catch(Exception x){return "—";}}
 static String report(List<JSONObject> rows,String context){
  if(rows.isEmpty()&&context.isEmpty())return "";
  StringBuilder out=new StringBuilder("Nova VPN · "+Net.label()+" · Маршрутизация · UTC · записей "+rows.size()+" · с именами сайтов и IP");if(!context.isEmpty())out.append('\n').append(context);
  for(int i=rows.size()-1;i>=0;i--){JSONObject e=rows.get(i);out.append('\n').append(time(e,true)).append(" · ").append(identity(e)).append(" · ").append(Journal.networkName(e.optString("link"))).append(" · ").append(mode(e)).append(" · ").append(route(e)).append(" · ").append(why(e));if(e.optBoolean("bound"))out.append(" · Привязка к интерфейсу");out.append(" · ").append(site(e));for(String part:new String[]{address(e),service(e),operation(e),step(e),e.optBoolean("failed")?"Ошибка":"Событие",result(e),e.optLong("ms")+" мс"})if(!part.isEmpty())out.append(" · ").append(part);}
  return out.toString();
 }
}
