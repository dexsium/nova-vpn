package io.github.dexsium.novavpn;
import android.view.*;
import android.widget.*;
import static io.github.dexsium.novavpn.Art.*;
final class Dialogs{
 static LinearLayout panel(MainActivity a,String title,String icon){
  LinearLayout p=a.vertical();p.setPadding(a.dp(18),a.dp(21),a.dp(18),a.dp(18));p.setBackground(new Surface(a));
  LinearLayout head=new LinearLayout(a);head.setGravity(Gravity.CENTER_VERTICAL);
  if(icon!=null){Art im=new Art(a,icon,icon.equals("trash")?0xffff8c81:0xff9fbdff);im.setPadding(a.dp(8),a.dp(8),a.dp(8),a.dp(8));im.setBackground(a.bg(0x15ffffff,0x4d8aabff,10));LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(a.dp(42),a.dp(42));lp.rightMargin=a.dp(13);head.addView(im,lp);}
  head.addView(a.strong(title,21),new LinearLayout.LayoutParams(0,-2,1));p.addView(head);return p;
 }
 static void actions(MainActivity a,LinearLayout p,String label,boolean destructive,Runnable accept){
  a.gap(p,18);LinearLayout row=new LinearLayout(a);
  TextView cancel=a.button("Отмена",()->a.closeOverlay());cancel.setTextColor(0xffbecbf0);cancel.setTextSize(16);cancel.setMinHeight(a.dp(44));
  cancel.setMaxLines(1);cancel.setAutoSizeTextTypeUniformWithConfiguration(11,16,1,android.util.TypedValue.COMPLEX_UNIT_SP);row.addView(cancel,new LinearLayout.LayoutParams(0,a.dp(44),1));View space=new View(a);row.addView(space,new LinearLayout.LayoutParams(a.dp(7),1));
  TextView ok=a.primary(label,()->{a.closeOverlay();accept.run();});ok.setMinHeight(a.dp(44));ok.setTextSize(16);if(destructive){ok.setTextColor(0xffff9a90);ok.setBackground(a.bg(0x25ff5146,0xffff8b80,13));}
  ok.setMaxLines(1);ok.setAutoSizeTextTypeUniformWithConfiguration(11,16,1,android.util.TypedValue.COMPLEX_UNIT_SP);row.addView(ok,new LinearLayout.LayoutParams(0,a.dp(44),1));p.addView(row);
 }
 static void confirm(MainActivity a,String title,String message,String action,boolean destructive,Runnable run){
  LinearLayout p=panel(a,title,destructive?"trash":"warning");if(!message.isEmpty()){a.gap(p,14);p.addView(a.text(message,15,Look.SECONDARY));}actions(a,p,action,destructive,run);a.overlay(p);
 }
 static void value(MainActivity a,LinearLayout p,String label,String value){LinearLayout row=new LinearLayout(a);row.setGravity(Gravity.CENTER_VERTICAL);row.setMinimumHeight(a.dp(36));row.addView(a.text(label,15,GRAY),new LinearLayout.LayoutParams(0,-2,1));TextView amount=a.strong(value,17);amount.setGravity(Gravity.RIGHT|Gravity.CENTER_VERTICAL);row.addView(amount);p.addView(row,new LinearLayout.LayoutParams(-1,-2));}
 static void menu(MainActivity a,String title,String[] names,int selected,java.util.function.IntConsumer run){
  LinearLayout p=panel(a,title,null);a.gap(p,13);
  for(int i=0;i<names.length;i++){final int index=i;if(i>0)Look.line(p,0);LinearLayout row=new LinearLayout(a);row.setGravity(Gravity.CENTER_VERTICAL);row.setMinimumHeight(a.dp(46));TextView t=a.text(names[i],16,names[i].startsWith("Удалить")?0xffff8c81:WHITE);row.addView(t,new LinearLayout.LayoutParams(0,-2,1));if(i==selected)row.addView(a.text("✓",20,BLUE));row.setOnClickListener(v->{a.closeOverlay();run.accept(index);});p.addView(row);}
  a.gap(p,9);p.addView(a.flat("Отмена",()->a.closeOverlay()));a.overlay(p);
 }
 static final class Surface extends android.graphics.drawable.Drawable{
  final android.graphics.Paint p=new android.graphics.Paint(3);final float scale;
  Surface(MainActivity a){scale=a.getResources().getDisplayMetrics().density;}
  public void draw(android.graphics.Canvas c){
   android.graphics.Rect b=getBounds();android.graphics.RectF r=new android.graphics.RectF(b.left+.5f,b.top+.5f,b.right-.5f,b.bottom-.5f);android.graphics.Path mask=new android.graphics.Path();mask.addRoundRect(r,23*scale,23*scale,android.graphics.Path.Direction.CW);c.save();c.clipPath(mask);p.setColor(-1);p.setStyle(android.graphics.Paint.Style.FILL);p.setShader(new android.graphics.LinearGradient(r.left,r.top,r.right,r.bottom,new int[]{0xff182142,0xff0c132b,0xff1c264d},null,android.graphics.Shader.TileMode.CLAMP));c.drawRect(r,p);p.setShader(null);Visuals.radial(c,p,b.left+b.width()*.25f,b.top-b.height()*.35f,175*scale,0x7a007aff,0x00007aff);c.restore();
   p.setColor(-1);p.setStyle(android.graphics.Paint.Style.STROKE);p.setStrokeWidth(.9f*scale);p.setShader(new android.graphics.LinearGradient(r.left,r.top,r.right,r.bottom,new int[]{0xff8aabff,0x66ffffff,0xb38aabff},null,android.graphics.Shader.TileMode.CLAMP));c.drawRoundRect(r,23*scale,23*scale,p);p.setShader(null);
  }
  public void setAlpha(int a){}public void setColorFilter(android.graphics.ColorFilter f){}public int getOpacity(){return android.graphics.PixelFormat.TRANSLUCENT;}
 }
}
