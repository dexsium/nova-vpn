package io.github.dexsium.novavpn;

import android.content.Context;
import android.view.View;
import android.graphics.*;
import android.os.SystemClock;
import static io.github.dexsium.novavpn.Data.*;
final class Art extends View {
 static final int MINT=Visuals.MINT,BLUE=Visuals.VIOLET,WHITE=0xffffffff,GRAY=Visuals.MUTED;
 final Paint p=new Paint(3); final String name; int color,scene; static String[] atlas;
 Art(Context c,String name,int color){super(c);this.name=name;this.color=color;if(name.equals("orb"))setLayerType(View.LAYER_TYPE_SOFTWARE,null);if(atlas==null)try{atlas=txt(read(c.getAssets().open("atlas.txt"),32768)).split("\n");}catch(Exception e){atlas=new String[0];}}
 protected void onDraw(Canvas c){
  float w=getWidth(),h=getHeight();p.setStyle(Paint.Style.FILL);p.setShader(null);
  Visuals.init(atlas);float density=getResources().getDisplayMetrics().density;
  if(name.equals("sky")){Visuals.sky(c,p,w,h,density,scene);return;}
  if(name.equals("letter")){Visuals.letter(c,p,w,h);return;}
  if(name.equals("orb")){Visuals.orb(c,p,w,h,density);if(Vpn.state==Vpn.CONNECTING||Vpn.state==Vpn.CLOSING)postInvalidateOnAnimation();return;}
  c.translate(getPaddingLeft(),getPaddingTop());w-=getPaddingLeft()+getPaddingRight();h-=getPaddingTop()+getPaddingBottom();
  p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(1.65f);p.setStrokeCap(Paint.Cap.ROUND);p.setStrokeJoin(Paint.Join.ROUND);p.setColor(color);
  c.translate(w*.08f,h*.08f);c.scale(w*.84f/24,h*.84f/24);
  switch(name){
   case "warning":Path warn=new Path();warn.moveTo(12,1);warn.lineTo(24,22);warn.lineTo(0,22);warn.close();c.drawPath(warn,p);c.drawLine(12,8,12,14,p);c.drawPoint(12,18,p);break;
   case "globe":c.drawCircle(12,12,11,p);c.drawOval(7,1,17,23,p);c.drawLine(1,12,23,12,p);break;
   case "power":c.drawArc(2,2,22,22,-55,290,false,p);c.drawLine(12,1,12,12,p);break;
   case "ping":Path a=new Path();a.moveTo(0,13);a.lineTo(7,13);a.lineTo(9,2);a.lineTo(13,22);a.lineTo(16,7);a.lineTo(18,13);a.lineTo(24,13);c.drawPath(a,p);break;
   case "servers":for(int i=0;i<3;i++){c.drawRoundRect(1,2+7*i,23,8+7*i,1,1,p);c.drawPoint(19,5+7*i,p);}break;
   case "profile":c.drawCircle(12,6,5,p);c.drawArc(2,14,22,28,180,180,true,p);break;
   case "gear":Path gear=new Path();for(int i=0;i<32;i++){double angle=i*Math.PI/16;float radius=i%4<2?11:8.5f;float x=12+radius*(float)Math.cos(angle),y=12+radius*(float)Math.sin(angle);if(i==0)gear.moveTo(x,y);else gear.lineTo(x,y);}gear.close();c.drawPath(gear,p);c.drawCircle(12,12,3.4f,p);break;
   case "refresh":c.drawArc(2,2,22,22,0,305,false,p);c.drawLine(18,5,12,5,p);c.drawLine(18,5,18,0,p);break;
   case "add":c.drawCircle(12,12,11,p);c.drawLine(5,12,19,12,p);c.drawLine(12,5,12,19,p);break;
   case "layers":for(int i=0;i<3;i++){Path l=new Path();l.moveTo(1,6+i*5);l.lineTo(12,1+i*5);l.lineTo(23,6+i*5);l.lineTo(12,11+i*5);l.close();c.drawPath(l,p);}break;
   case "telegram":p.setStyle(Paint.Style.FILL);Path t=new Path();t.moveTo(1,11);t.lineTo(23,2);t.lineTo(18,22);t.lineTo(10,16);t.lineTo(18,7);t.lineTo(7,14);t.close();c.drawPath(t,p);break;
   case "cell":c.drawCircle(12,8,2,p);c.drawLine(12,10,7,23,p);c.drawLine(12,10,17,23,p);c.drawLine(9,18,15,18,p);for(int radius:new int[]{6,10}){c.drawArc(12-radius,8-radius,12+radius,8+radius,-45,90,false,p);c.drawArc(12-radius,8-radius,12+radius,8+radius,135,90,false,p);}break;
   case "routing":c.drawLine(5,1,5,22,p);c.drawLine(5,17,19,8,p);c.drawLine(19,8,19,1,p);c.drawCircle(5,2,1.3f,p);c.drawCircle(5,22,1.3f,p);c.drawCircle(19,2,1.3f,p);break;
   case "bell":Path bell=new Path();bell.moveTo(3,18);bell.lineTo(6,14);bell.lineTo(6,7);bell.cubicTo(6,-1,18,-1,18,7);bell.lineTo(18,14);bell.lineTo(21,18);bell.close();c.drawPath(bell,p);c.drawArc(9,18,15,24,0,180,false,p);break;
   case "lock":c.drawRoundRect(4,10,20,23,2,2,p);c.drawArc(7,1,17,18,180,180,false,p);break;
   case "link":c.rotate(-45,12,12);c.drawRoundRect(0,8,11,16,4,4,p);c.drawRoundRect(13,8,24,16,4,4,p);c.drawLine(8,12,16,12,p);break;
   case "camera":c.drawRoundRect(1,5,16,19,3,3,p);Path cam=new Path();cam.moveTo(16,10);cam.lineTo(23,6);cam.lineTo(23,18);cam.lineTo(16,14);c.drawPath(cam,p);break;
   case "qr":for(int i=0;i<4;i++){Path corner=new Path();corner.moveTo(2,8);corner.lineTo(2,2);corner.lineTo(8,2);c.drawPath(corner,p);c.rotate(90,12,12);}c.drawLine(3,12,21,12,p);break;
   case "file":Path file=new Path();file.moveTo(4,1);file.lineTo(14,1);file.lineTo(20,7);file.lineTo(20,23);file.lineTo(4,23);file.close();file.moveTo(14,1);file.lineTo(14,7);file.lineTo(20,7);c.drawPath(file,p);break;
   case "trash":c.drawRoundRect(5,6,19,23,2,2,p);c.drawLine(3,5,21,5,p);c.drawRoundRect(9,1,15,5,1,1,p);c.drawLine(10,10,10,18,p);c.drawLine(14,10,14,18,p);break;
   case "gift":c.drawRect(3,10,21,23,p);c.drawRect(1,6,23,11,p);c.drawLine(12,6,12,23,p);c.drawOval(4,0,12,6,p);c.drawOval(12,0,20,6,p);break;
   case "chat":c.drawRoundRect(1,2,23,18,4,4,p);c.drawLine(6,18,5,23,p);c.drawLine(5,23,12,18,p);c.drawLine(6,7,18,7,p);c.drawLine(6,12,14,12,p);break;
   case "people":c.drawCircle(9,6,4,p);c.drawArc(1,13,17,27,180,180,true,p);c.drawArc(12,2,22,12,-100,205,false,p);c.drawArc(14,13,25,26,200,125,false,p);break;
   default:c.drawRoundRect(2,3,22,21,2,2,p);for(int i=7;i<=17;i+=5)c.drawLine(6,i,18,i,p);
  }
 }
}
