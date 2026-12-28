package io.github.dexsium.novavpn;

import android.content.Context;
import android.view.View;
import android.graphics.*;
import android.os.SystemClock;
import static io.github.dexsium.novavpn.Data.*;
final class Art extends View {
 static final int MINT=0xff77ffe3,BLUE=0xff909cff,WHITE=0xfff6f7ff,GRAY=0xffb3c0d8;
 final Paint p=new Paint(3); final String name; int color; static String[] atlas;
 Art(Context c,String name,int color){super(c);this.name=name;this.color=color;if(atlas==null)try{atlas=txt(read(c.getAssets().open("atlas.txt"),32768)).split("\n");}catch(Exception e){atlas=new String[0];}}
 protected void onDraw(Canvas c){
  float w=getWidth(),h=getHeight();p.setStyle(Paint.Style.FILL);p.setShader(null);
  if(name.equals("sky")){c.drawColor(0xff04091a);p.setShader(new RadialGradient(w*.5f,h*.3f,w*.9f,0x99152d8e,0x000a1030,Shader.TileMode.CLAMP));c.drawRect(0,0,w,h,p);return;}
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
  p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(Math.min(w,h)*.065f);p.setStrokeCap(Paint.Cap.ROUND);p.setColor(color);
  c.translate(w*.08f,h*.08f);c.scale(w*.84f/24,h*.84f/24);
  switch(name){
   case "power":c.drawArc(2,2,22,22,-55,290,false,p);c.drawLine(12,1,12,12,p);break;
   case "ping":Path a=new Path();a.moveTo(0,13);a.lineTo(7,13);a.lineTo(9,2);a.lineTo(13,22);a.lineTo(16,7);a.lineTo(18,13);a.lineTo(24,13);c.drawPath(a,p);break;
   case "servers":for(int i=0;i<3;i++){c.drawRoundRect(1,2+7*i,23,8+7*i,1,1,p);c.drawPoint(19,5+7*i,p);}break;
   case "profile":c.drawCircle(12,6,5,p);c.drawArc(2,14,22,28,180,180,true,p);break;
   case "gear":for(int i=0;i<8;i++){c.drawLine(12,0,12,4,p);c.rotate(45,12,12);}c.drawCircle(12,12,8,p);c.drawCircle(12,12,3,p);break;
   case "refresh":c.drawArc(2,2,22,22,0,305,false,p);c.drawLine(18,5,12,5,p);c.drawLine(18,5,18,0,p);break;
   default:c.drawRoundRect(2,3,22,21,2,2,p);for(int i=7;i<=17;i+=5)c.drawLine(6,i,18,i,p);
  }
 }
}
