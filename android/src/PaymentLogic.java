package io.github.dexsium.novavpn;
import org.json.*;
import static io.github.dexsium.novavpn.Data.*;
final class PaymentLogic{
 static boolean stars(JSONObject m){return "telegram_stars".equals(m.optString("id"));}
 static long minimum(JSONObject m){long value=Math.max(100,m.optLong("min_amount_kopeks"));return value/100+(value%100==0?0:1);}
 static long maximum(JSONObject m){return Math.min(20000000,m.optLong("max_amount_kopeks")/100);}
 static boolean available(JSONObject m){return m.optBoolean("is_available")&&minimum(m)<=maximum(m)&&m.optString("id").matches("[a-z0-9_-]+");}
 static long amount(JSONObject m,String raw){try{String s=raw.replace(" ","").replace("\u00a0","").replace("\u202f","");if(!s.matches("[0-9]{1,9}"))return -1;long n=Long.parseLong(s);return available(m)&&n>=minimum(m)&&n<=maximum(m)?n*100:-1;}catch(Exception e){return -1;}}
 static JSONObject request(JSONObject m,String raw,String option,String email)throws Exception{
  long sum=amount(m,raw);String e=email.trim();if(sum<=0||!stars(m)&&!e.isEmpty()&&(!e.matches("[^\\s@]+@[^\\s@]+")))throw new IllegalArgumentException();
  JSONObject body=obj("amount_kopeks",sum);if(!stars(m)){put(body,"payment_method",m.getString("id"));JSONArray options=m.optJSONArray("options");if(options!=null&&options.length()>0){boolean found=false;for(JSONObject o:items(options))if(option.equals(o.optString("id"))&&!option.isEmpty())found=true;if(!found)throw new IllegalArgumentException();put(body,"payment_option",option);}if(!e.isEmpty())put(body,"customer_email",e);}return body;
 }
 static String state(JSONObject row,JSONObject bill,long expectedID){
  String method=bill.optString("method"),reference=bill.optString("reference");long number=numeric(reference);
  if(expectedID<=0||row.optLong("id")!=expectedID||!method.equals(row.optString("method"))||row.optLong("amount_kopeks")!=bill.optLong("amount")||row.has("user_id")&&!row.isNull("user_id")&&row.optLong("user_id")!=bill.optLong("owner")||number>0&&number!=expectedID||number<=0&&!reference.equals(row.optString("identifier")))return null;
  String status=row.optString("status").toLowerCase(java.util.Locale.ROOT);
  if(row.optBoolean("is_test")||status.equals("test_paid"))return "test";
  if(status.equals("expired"))return "expired";
  if(status.matches("cancel|canceled|cancelled"))return "cancelled";
  if(status.matches("refund_paid|refunded|chargeback"))return "refunded";
  if(status.matches("fail|failed|error|declined|decline|system_fail"))return "failed";
  if(row.optBoolean("is_paid")||(!row.has("is_paid")||row.isNull("is_paid"))&&status.matches("succeeded|success|paid|paid_over|overpaid|completed|confirmed"))return "paid";
  return "pending";
 }
 static long numeric(String value){try{long n=Long.parseLong(value);return n>0&&Long.toString(n).equals(value)?n:0;}catch(Exception e){return 0;}}
 static String reference(JSONObject payment,long requested,String method){
  String id=payment.optString("payment_id","");long sum=payment.optLong("amount_kopeks",requested);
  if(id.isEmpty()||id.length()>256||id.matches("(?i)pending|none|null|0")||sum<=0||sum!=requested&&!method.equals("telegram_stars"))return "";return id;
 }
 static String link(JSONObject payment){
  for(String key:new String[]{"invoice_url","payment_url","qr_payload"}){String s=payment.optString(key);try{java.net.URI u=new java.net.URI(s);if(u.getScheme()!=null&&u.getScheme().equalsIgnoreCase("https")&&u.getHost()!=null&&u.getRawUserInfo()==null)return u.toASCIIString();}catch(Exception ignored){}}return "";
 }
}
