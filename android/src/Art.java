package io.github.dexsium.novavpn;

import android.content.Context;
import android.view.View;
import android.graphics.*;
import android.os.SystemClock;
import static io.github.dexsium.novavpn.Data.*;
final class Art extends View {
 static final int MINT=0xff77ffe3,BLUE=0xff909cff,WHITE=0xfff6f7ff,GRAY=0xffb3c0d8;
 final Paint p=new Paint(3); final String name; int color,scene; static String[] atlas;
 Art(Context c,String name,int color){super(c);this.name=name;this.color=color;if(atlas==null)try{atlas=txt(read(c.getAssets().open("atlas.txt"),32768)).split("\n");}catch(Exception e){atlas=new String[0];}}
 protected void onDraw(Canvas c){
  float w=getWidth(),h=getHeight();p.setStyle(Paint.Style.FILL);p.setShader(null);
  if(name.equals("sky")){
   c.drawColor(scene==4?0xff09101e:0xff04091a);
   p.setShader(new RadialGradient(w*.53f,h*.27f,w*.85f,scene==4?0x402a5998:0x99152d8e,0x000a1030,Shader.TileMode.CLAMP));c.drawRect(0,0,w,h,p);p.setShader(null);
   if(scene==1&&atlas.length>0){float dot=w*.365f/atlas[0].length();p.setColor(0x641c83b8);for(int i=0;i<atlas.length;i++)for(int j=0;j<atlas[i].length();j++)if(atlas[i].charAt(j)=='1')c.drawCircle(w*.58f+j*dot,h*.025f+i*dot,dot*.2f,p);}
   return;
  }
  if(name.equals("letter")){
   c.translate(w*.5f,h*.53f);float u=Math.min(w/200,h/130);c.scale(u,u);
   p.setShader(new RadialGradient(0,0,85,0xaa536cff,0x002b4a9f,Shader.TileMode.CLAMP));c.drawCircle(0,0,85,p);
   p.setShader(new LinearGradient(-60,-35,60,37,0xff293c7d,0xff0d1a42,Shader.TileMode.CLAMP));c.drawRoundRect(-58,-35,58,38,10,10,p);p.setShader(null);
   p.setStyle(Paint.Style.STROKE);p.setColor(0xff8a9cf5);p.setStrokeWidth(1.2f);c.drawRoundRect(-58,-35,58,38,10,10,p);
   Path fold=new Path();fold.moveTo(-55,-30);fold.lineTo(0,9);fold.lineTo(55,-30);c.drawPath(fold,p);fold.reset();fold.moveTo(-54,34);fold.lineTo(-18,1);fold.moveTo(54,34);fold.lineTo(18,1);c.drawPath(fold,p);
   p.setStyle(Paint.Style.FILL);p.setColor(0xff778dff);Path plane=new Path();plane.moveTo(-17,-14);plane.lineTo(28,-31);plane.lineTo(15,9);plane.lineTo(2,-1);plane.lineTo(19,-23);plane.lineTo(-4,-6);plane.close();c.drawPath(plane,p);return;
  }
  if(name.equals("orb")){
   if(atlas.length>0){float d=w/atlas[0].length();p.setColor(0xff259de6);for(int i=0;i<atlas.length;i++)for(int j=0;j<atlas[i].length();j++)if(atlas[i].charAt(j)=='1')c.drawCircle(j*d,i*d,d*.18f,p);}
   c.translate(w/2,h*.54f);float r=Math.min(w*.255f,h*.36f);c.scale(r/100,r/100);boolean on=Vpn.state==Vpn.ON;
   p.setShader(new RadialGradient(0,0,145,new int[]{on?0x996cffe4:0x998192ff,0x402d7dbe,0x00134385},null,Shader.TileMode.CLAMP));c.drawCircle(0,0,145,p);
   p.setShader(new RadialGradient(-35,-60,180,new int[]{on?0xff205e72:0xff2b3c70,0xff081125,0xff263c64},null,Shader.TileMode.CLAMP));c.drawCircle(0,0,99,p);
   p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(2.7f);p.setShader(new SweepGradient(0,0,new int[]{MINT,BLUE,Color.WHITE,MINT,0xff327fff,Color.WHITE,MINT},null));
   c.drawCircle(0,0,101,p);p.setShader(null);p.setStrokeWidth(.5f);p.setColor(0x9ca5e3ef);
   for(int i=0;i<120;i++){c.drawLine(0,79,0,i%10==0?72:76,p);c.rotate(3);}
   p.setStrokeWidth(6);p.setStrokeCap(Paint.Cap.ROUND);p.setColor(on?MINT:BLUE);c.drawArc(-28,-28,28,28,-45,270,false,p);c.drawLine(0,-32,0,-2,p);return;
  }
  c.translate(getPaddingLeft(),getPaddingTop());w-=getPaddingLeft()+getPaddingRight();h-=getPaddingTop()+getPaddingBottom();
  p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(1.65f);p.setStrokeCap(Paint.Cap.ROUND);p.setStrokeJoin(Paint.Join.ROUND);p.setColor(color);
  c.translate(w*.08f,h*.08f);c.scale(w*.84f/24,h*.84f/24);
  switch(name){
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
