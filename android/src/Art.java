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
  if(name.equals("goldstar")){float side=Math.min(w,h);c.scale(side/100,side/100);float[] points=new float[20];for(int i=0;i<10;i++){double angle=i*Math.PI/5-Math.PI/2;float radius=i%2==0?49.5f:26.3f;points[2*i]=50+radius*(float)Math.cos(angle);points[2*i+1]=54+radius*(float)Math.sin(angle);}int pale=0xfffff2a8,gold=0xffffb021,amber=0xffbd5908;int[] tones={gold,pale,amber,gold,0xff783305,amber,gold,amber,pale,0xffffcc00};p.setStyle(Paint.Style.FILL);p.setColor(gold);c.drawPath(Visuals.polygon(points),p);for(int i=0;i<10;i++){int j=(i+1)%10,tip=i%2==0?i:j;p.setColor(-1);p.setShader(new LinearGradient(50,54,points[2*tip],points[2*tip+1],new int[]{i<3||i>7?pale:gold,tones[i],i>2&&i<7?amber:pale},null,Shader.TileMode.CLAMP));c.drawPath(Visuals.polygon(50,54,points[2*i],points[2*i+1],points[2*j],points[2*j+1]),p);}p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(2.8f);p.setStrokeJoin(Paint.Join.ROUND);p.setShader(new LinearGradient(points[0],points[1],points[12],points[13],new int[]{-1,pale,amber},null,Shader.TileMode.CLAMP));c.drawPath(Visuals.polygon(points),p);p.setShader(null);return;}
  if(name.equals("sbp")){c.scale(w/100,h/100);float[][] ribbons={{44,1,92,28,72,28,56,20,56,47,44,40},{92,28,56,49,56,35,70,27},{7,21,20,38,20,61,7,79},{7,79,19,59,36,49,48,55},{44,49,57,58,57,81,44,99},{44,99,57,80,74,70,92,72},{7,21,92,72,70,72,20,43}};int[][] colors={{0xffff9500,0xffffcc00},{0xffff9500,0xffff2d55},{0xff5856d6,0xffaf52de},{0xffaf52de,0xffff2d55},{0xff34c759,0xffa3e635},{0xff34c759,0xff30b0c7},{0xff5975ff,0xff32ade6}};for(int i=0;i<ribbons.length;i++){float[] v=ribbons[i];p.setColor(-1);p.setStyle(Paint.Style.FILL);p.setShader(new LinearGradient(v[0],v[1],v[4],v[5],colors[i],null,Shader.TileMode.CLAMP));c.drawPath(Visuals.polygon(v),p);}p.setShader(null);return;}
  p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(1.65f);p.setStrokeCap(Paint.Cap.ROUND);p.setStrokeJoin(Paint.Join.ROUND);p.setColor(color);
  c.translate(w*.08f,h*.08f);c.scale(w*.84f/24,h*.84f/24);
  switch(name){
   case "mail":c.drawRoundRect(1,4,23,20,2,2,p);c.drawLine(1,5,12,14,p);c.drawLine(12,14,23,5,p);break;
   case "check":p.setStyle(Paint.Style.FILL);c.drawCircle(12,12,11,p);p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(2);p.setColor(Visuals.PROFILE);Path tick=new Path();tick.moveTo(6,12);tick.lineTo(10,16);tick.lineTo(18,8);c.drawPath(tick,p);break;
   case "card":c.drawRoundRect(1,4,23,20,2,2,p);c.drawLine(1,9,23,9,p);c.drawLine(5,15,10,15,p);break;
   case "star":case "star-off":Path star=new Path();for(int i=0;i<10;i++){double angle=-Math.PI/2+i*Math.PI/5;float radius=i%2==0?11:5;float x=12+radius*(float)Math.cos(angle),y=12+radius*(float)Math.sin(angle);if(i==0)star.moveTo(x,y);else star.lineTo(x,y);}star.close();c.drawPath(star,p);if(name.equals("star-off"))c.drawLine(1,1,23,23,p);break;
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
