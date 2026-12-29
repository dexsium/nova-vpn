package io.github.dexsium.novavpn;
import android.content.*;
import android.net.Uri;
import android.text.*;
import android.view.*;
import android.widget.*;
import org.json.*;
import java.util.*;
import static io.github.dexsium.novavpn.Data.*;
import static io.github.dexsium.novavpn.Art.*;
final class TopUpScreen{
 final MainActivity a;final long owner,generation;JSONObject method;volatile JSONObject bill;String amount="",email="",option="",note="";volatile boolean submitting,checking;int checks;LinearLayout destination;
 TopUpScreen(MainActivity a){this.a=a;owner=Cabinet.user==null?-1:Cabinet.user.optLong("id");generation=Cabinet.generation;}
 boolean valid(){return owner>0&&!a.isFinishing()&&Cabinet.authorized()&&generation==Cabinet.generation&&Cabinet.user!=null&&Cabinet.user.optLong("id")==owner;}
 boolean active(){return valid()&&a.foreground&&a.tab==4&&a.screen.equals("invoice")&&a.page==destination&&(!prefs.optBoolean("profileProtected")||a.profileUnlocked);}
 void open(){if(bill!=null&&bill.optString("state").equals("pending")&&method!=null)a.openPage("Пополнение через "+method.optString("name"),()->form());else a.openPage("Пополнить баланс",()->methods());}
 void base(String title,String screen){a.screen=screen;a.base(true);a.heading(title,true);destination=a.page;}
 void methods(){
  base("Пополнить баланс","topup");LinearLayout balance=a.card(a.page);balance.setBackground(new Visuals.Waves(a));balance.setMinimumHeight(a.dp(110));balance.addView(a.text("Текущий баланс",15,Look.SECONDARY));a.gap(balance,5);balance.addView(a.strong(AccountScreen.money(Cabinet.user==null?0:Cabinet.user.optLong("balance_kopeks")),34));a.gap(a.page,12);a.page.addView(a.text("Способ оплаты",15,GRAY));a.gap(a.page,9);
  TextView loading=a.text("Загрузка…",14,GRAY);a.page.addView(loading);LinearLayout target=destination;
  Cabinet.queue.execute(()->{try{JSONArray list=Cabinet.api("balance/payment-methods").optJSONArray("_array");if(list==null)throw new java.io.IOException();a.runOnUiThread(()->{if(!valid()||a.page!=target)return;loading.setVisibility(View.GONE);int count=0;for(JSONObject m:items(list))if(PaymentLogic.available(m)){count++;LinearLayout row=a.listPanel();Look.row(a,row,m.optString("name"),artwork(m),"От "+AccountScreen.money(PaymentLogic.minimum(m)*100),()->{if(bill!=null&&bill.optString("state").equals("pending")&&!m.optString("id").equals(bill.optString("method"))){a.notice("Уже есть счёт","Сначала проверьте ранее созданный счёт. Не оплачивайте его повторно.");return;}if(bill!=null&&!bill.optString("state").equals("pending"))bill=null;method=copy(m);amount="";email="";option=defaultOption(m);note="";a.openPage("Пополнение через "+m.optString("name"),()->form());});}if(count==0)loading.setText("Сейчас нет доступных способов оплаты.");loading.setVisibility(count==0?View.VISIBLE:View.GONE);});}catch(Exception e){a.runOnUiThread(()->{if(a.page==target){loading.setText("Не удалось загрузить способы оплаты.");a.page.addView(a.flat("Повторить",()->methods()));}});}});
 }
 static String artwork(JSONObject m){return PaymentLogic.stars(m)?"goldstar":(m.optString("id")+" "+m.optString("name")).toLowerCase(Locale.ROOT).matches(".*(sbp|сбп).*")?"sbp":"card";}
 static String defaultOption(JSONObject m){for(JSONObject o:items(m.optJSONArray("options")))if((o.optString("id")+" "+o.optString("name")).toLowerCase(Locale.ROOT).matches(".*(sbp|сбп).*"))return o.optString("id");return "";}
 String methodName(){for(JSONObject o:items(method.optJSONArray("options")))if(o.optString("id").equals(option))return o.optString("name");return method.optString("name");}
 EditText entry(LinearLayout parent,String value,String hint,int input){
  EditText e=new EditText(a);e.setText(value);e.setHint(hint);e.setTextColor(WHITE);e.setHintTextColor(GRAY);e.setTextSize(15);e.setSingleLine();e.setInputType(input);e.setPadding(0,a.dp(5),0,a.dp(5));e.setBackgroundColor(0);parent.addView(e,new LinearLayout.LayoutParams(-1,a.dp(44)));return e;
 }
 void form(){
  if(!valid()){a.show(4);return;}base("Пополнение через "+method.optString("name"),"invoice");
  if(bill!=null){showBill();return;}
  LinearLayout sum=a.card(a.page);sum.setBackground(new Visuals.Waves(a));sum.setOrientation(LinearLayout.HORIZONTAL);sum.setGravity(Gravity.TOP);LinearLayout amountColumn=a.vertical();sum.addView(amountColumn,new LinearLayout.LayoutParams(0,-2,1));amountColumn.addView(a.text("Сумма в рублях",15,WHITE));LinearLayout amountRow=new LinearLayout(a);amountRow.setGravity(Gravity.CENTER_VERTICAL);amountColumn.addView(amountRow);EditText amountField=entry(amountRow,amount,"0",android.text.InputType.TYPE_CLASS_NUMBER);amountField.setLayoutParams(new LinearLayout.LayoutParams(-2,a.dp(44)));amountField.setMinWidth(a.dp(24));amountField.setTextSize(28);amountField.setTypeface(null,android.graphics.Typeface.BOLD);TextView ruble=a.strong(" ₽",28);amountRow.addView(ruble);Look.line(amountColumn,0);a.gap(amountColumn,5);amountColumn.addView(a.text("От "+AccountScreen.money(PaymentLogic.minimum(method)*100)+" до "+AccountScreen.money(PaymentLogic.maximum(method)*100),12,Look.SECONDARY));Art mark=new Art(a,artwork(method),0xff8aabff);LinearLayout.LayoutParams markSize=new LinearLayout.LayoutParams(a.dp(35),a.dp(35));markSize.leftMargin=a.dp(10);sum.addView(mark,markSize);
  boolean hasOptions=method.optJSONArray("options")!=null&&method.optJSONArray("options").length()>0;
  if(!PaymentLogic.stars(method)&&(hasOptions||(method.optString("id")+" "+method.optString("name")).toLowerCase(Locale.ROOT).matches(".*(sbp|сбп).*"))){LinearLayout choices=a.listPanel();Look.row(a,choices,"Способ",null,methodName()+" ⌄",hasOptions?()->chooseOption():null);}
  EditText receipt;
  if(!PaymentLogic.stars(method)){LinearLayout emailPanel=a.card(a.page);emailPanel.setPadding(a.dp(15),a.dp(4),a.dp(15),a.dp(4));emailPanel.setOrientation(LinearLayout.HORIZONTAL);emailPanel.setGravity(Gravity.CENTER_VERTICAL);Art mail=new Art(a,"mail",GRAY);LinearLayout.LayoutParams mailSize=new LinearLayout.LayoutParams(a.dp(24),a.dp(24));mailSize.rightMargin=a.dp(14);emailPanel.addView(mail,mailSize);LinearLayout column=a.vertical();emailPanel.addView(column,new LinearLayout.LayoutParams(0,-2,1));column.addView(a.text("Email для чека",15,WHITE));receipt=entry(column,email,"Необязательно",android.text.InputType.TYPE_CLASS_TEXT|android.text.InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS);receipt.setTextSize(13);receipt.setLayoutParams(new LinearLayout.LayoutParams(-1,a.dp(28)));}else receipt=null;
  TextView submit=a.primary(submitting?"Создаём счёт…":"Создать счёт",()->{
   amount=amountField.getText().toString();email=receipt==null?"":receipt.getText().toString();
   try{JSONObject request=PaymentLogic.request(method,amount,option,email);LinearLayout dialog=Dialogs.panel(a,"Создать счёт?",artwork(method));a.gap(dialog,16);LinearLayout details=a.vertical();details.setPadding(a.dp(13),a.dp(4),a.dp(13),a.dp(4));details.setBackground(a.bg(0x09ffffff,0x548aabff,10));Dialogs.value(a,details,"Сумма",AccountScreen.money(request.optLong("amount_kopeks")));Look.line(details,0);Dialogs.value(a,details,"Способ оплаты",methodName());dialog.addView(details);Dialogs.actions(a,dialog,"Создать счёт",false,()->create(request));a.overlay(dialog);}catch(Exception e){a.notice("Проверьте данные","Введите сумму в указанном диапазоне, выберите способ оплаты и проверьте email.");}
  });a.page.addView(submit);
  Runnable validate=()->{try{PaymentLogic.request(method,amountField.getText().toString(),option,receipt==null?"":receipt.getText().toString());submit.setEnabled(!submitting);}catch(Exception e){submit.setEnabled(false);}submit.setAlpha(1);submit.setTextColor(submit.isEnabled()?Visuals.PROFILE:GRAY);submit.setBackground(a.bg(submit.isEnabled()?0xff8aabff:0xff222e4d,0,12));};
  TextWatcher changes=new TextWatcher(){public void beforeTextChanged(CharSequence s,int x,int c,int y){}public void onTextChanged(CharSequence s,int st,int before,int count){amount=amountField.getText().toString();email=receipt==null?"":receipt.getText().toString();validate.run();}public void afterTextChanged(Editable e){}};
  amountField.addTextChangedListener(changes);if(receipt!=null)receipt.addTextChangedListener(changes);validate.run();if(!note.isEmpty())a.page.addView(a.text(note,13,0xffffbf78));
 }
 void chooseOption(){List<JSONObject> all=items(method.optJSONArray("options"));String[] labels=new String[all.size()];int selected=-1;for(int i=0;i<all.size();i++){labels[i]=all.get(i).optString("name");if(option.equals(all.get(i).optString("id")))selected=i;}Dialogs.menu(a,"Способ оплаты",labels,selected,i->{option=all.get(i).optString("id");form();});}
 void create(JSONObject request){
  if(!active()||submitting||bill!=null)return;submitting=true;note="";long requested=request.optLong("amount_kopeks");String id=method.optString("id");form();
  Cabinet.queue.execute(()->{try{JSONObject payment=Cabinet.api(PaymentLogic.stars(method)?"balance/stars-invoice":"balance/topup","POST",request);if(payment.has("success")&&!payment.optBoolean("success")||payment.has("error"))throw new java.io.IOException();if(!valid())return;String ref=PaymentLogic.reference(payment,requested,id);bill=obj("owner",owner,"method",id,"reference",ref,"amount",payment.optLong("amount_kopeks",requested),"payment",payment,"state","pending","local_id",PaymentLogic.numeric(ref));}catch(Exception e){note="Не удалось подтвердить создание счёта. Проверьте историю операций перед повторной попыткой."; }finally{submitting=false;a.runOnUiThread(()->{if(active()){form();resume();}});}});
 }
 void showBill(){
  String state=bill.optString("state","pending");boolean pending=state.equals("pending");String title=state.equals("paid")?"Оплачено":state.equals("expired")?"Срок счёта истёк":state.equals("cancelled")?"Оплата отменена":state.equals("failed")?"Оплата не прошла":state.equals("refunded")?"Платёж возвращён":state.equals("test")?"Тестовый счёт":bill.optBoolean("opened")?"Ожидаем подтверждения":"Счёт создан";
  LinearLayout box=a.card(a.page);box.setBackground(new Dialogs.Surface(a));box.setPadding(a.dp(20),a.dp(22),a.dp(20),a.dp(22));box.setGravity(pending?Gravity.LEFT:Gravity.CENTER_HORIZONTAL);if(!pending){Art result=new Art(a,state.equals("paid")?"check":"warning",state.equals("paid")?MINT:0xff8aabff);box.addView(result,new LinearLayout.LayoutParams(a.dp(50),a.dp(50)));a.gap(box,14);}box.addView(a.strong(title,pending?20:28));a.gap(box,10);box.addView(a.strong(AccountScreen.money(bill.optLong("amount")),32));box.addView(a.text(method.optString("name"),15,GRAY));if(!pending&&state.equals("paid")&&bill.has("balance")){a.gap(box,12);box.addView(a.text("Баланс · "+AccountScreen.money(bill.optLong("balance")),16,MINT));}
  if(pending){String link=PaymentLogic.link(bill.optJSONObject("payment"));if(!link.isEmpty())a.page.addView(a.primary(bill.optBoolean("opened")?"Открыть этот счёт повторно":"Перейти к оплате",()->{put(bill,"opened",true);try{a.startActivity(new Intent(Intent.ACTION_VIEW,Uri.parse(link)));}catch(Exception e){a.notice("Оплата","Не удалось открыть ссылку счёта.");}}));
   else {String qr=bill.optJSONObject("payment").optString("qr_payload");TextView text=a.text(qr.isEmpty()?"Ссылка для оплаты недоступна. Проверьте историю операций.":qr,14,GRAY);text.setTextIsSelectable(true);a.page.addView(text);}
  }
  if(bill.optString("reference").isEmpty())a.page.addView(a.text("Магазин не передал номер для проверки счёта. Зачисление можно проверить в истории операций.",13,GRAY));
  if(!note.isEmpty())a.page.addView(a.text(note,13,0xffffbf78));
  if(pending||state.equals("paid")&&!bill.has("balance")){TextView retry=a.flat(checking?"Проверяем оплату…":pending?"Проверить оплату":"Обновить баланс",()->{checks=0;check();});retry.setEnabled(!checking);a.page.addView(retry);}
  a.page.addView(a.flat("История операций",()->new AccountScreen(a).data("История операций","balance/transactions?page=1","history")));a.page.addView(a.flat("Вернуться в профиль",()->a.show(4)));
 }
 void resume(){if(active()&&bill!=null&&(bill.optString("state").equals("pending")||bill.optString("state").equals("paid")&&!bill.has("balance"))){checks=0;check();}}
 void check(){
  if(!active()||bill==null||checking||!bill.optString("state").equals("pending")&&(!bill.optString("state").equals("paid")||bill.has("balance")))return;checking=true;JSONObject expected=bill;String ref=bill.optString("reference");form();
  Cabinet.queue.execute(()->{
   try{
    if(!ref.isEmpty()&&expected.optString("state").equals("pending")){
     long local=expected.optLong("local_id");String prefix="balance/pending-payments/"+expected.getString("method");
     if(local<=0){JSONArray rows=Cabinet.api("balance/pending-payments?per_page=50").optJSONArray("items");for(JSONObject row:items(rows))if(PaymentLogic.state(row,expected,row.optLong("id"))!=null){local=row.optLong("id");break;}}
     if(local<=0)local=Cabinet.api(prefix+"/latest").optLong("id");
     JSONObject row=Cabinet.api(prefix+"/"+local);String state=PaymentLogic.state(row,expected,local);if(state==null)throw new java.io.IOException();
     if(!valid()||bill!=expected)return;put(expected,"local_id",local);put(expected,"state",state);note="";
    }
    if(expected.optString("state").equals("paid")||ref.isEmpty()){JSONObject person=Cabinet.api("auth/me");if(!valid()||bill!=expected||person.optLong("id")!=owner)return;Cabinet.user=person;put(expected,"balance",person.optLong("balance_kopeks"));}
   }catch(Exception e){if(valid())note="Пока нет подтверждения от магазина. Не оплачивайте счёт повторно.";}
   finally{checking=false;a.runOnUiThread(()->{if(active()&&bill==expected){form();if(expected.optString("state").equals("pending")&&!ref.isEmpty()&&checks++<7)a.clock.postDelayed(()->{if(active()&&bill==expected)check();},checks<3?3000:10000);}});}
  });
 }
}
