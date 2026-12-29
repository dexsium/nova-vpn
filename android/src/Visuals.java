package io.github.dexsium.novavpn;
import android.content.Context;
import android.graphics.*;
import android.graphics.drawable.Drawable;
import android.os.SystemClock;
final class Visuals{
 static final int INK=0xff050815,VIOLET=0xff8c8fff,ICE=0xff73d9ff,MINT=0xff6bfad4,MUTED=0xffadb8d4,PROFILE=0xff090e17,SERVER_MINT=0xff87f5e0;
 static Path stars;
 static int alpha(int c,float a){return (c&0xffffff)|Math.round(255*a)<<24;}
 static void init(String[] atlas){
  if(stars!=null)return;Path path=new Path();
  for(int row=0;row<atlas.length;row++)for(int col=0;col<atlas[row].length();col++)if(atlas[row].charAt(col)=='1'){
   float d=(row+col)%5==0?.51f:.40f;path.addOval(col+.5f-d/2,row+.5f-d/2,col+.5f+d/2,row+.5f+d/2,Path.Direction.CW);
  }stars=path;
 }
 static void map(Canvas c,Paint p,float left,float top,float width,float height,float opacity){
  if(stars==null)return;c.save();c.translate(left,top);c.scale(width/144,height/68);
  p.setStyle(Paint.Style.FILL);p.setColor(-1);p.setShader(new LinearGradient(0,0,144,68,new int[]{ICE,0xff3678ff,ICE,0xff007aff,ICE},null,Shader.TileMode.CLAMP));
  p.setAlpha(Math.round(255*opacity));c.drawPath(stars,p);p.setAlpha(255);p.setShader(null);c.restore();
 }
 static void radial(Canvas c,Paint p,float x,float y,float radius,int...colors){
  p.setStyle(Paint.Style.FILL);p.setColor(Color.WHITE);p.setShader(new RadialGradient(x,y,Math.max(1,radius),colors,null,Shader.TileMode.CLAMP));c.drawCircle(x,y,radius,p);p.setShader(null);
 }
 static void sky(Canvas c,Paint p,float w,float h,float density,int scene){
  if(scene==4){c.drawColor(PROFILE);return;}
  if(scene==5){
   c.drawColor(0xff040914);radial(c,p,w*.58f,h*.11f,w*.6f,0x2e007aff,0x00007aff);
   c.save();c.translate(w*.69f,w*.235f);c.rotate(-33);c.scale(1,.20f);
   radial(c,p,0,0,w*.5f,0x52007aff,0x22007aff,0x00007aff);c.restore();return;
  }
  if(scene==6){c.drawColor(0xff09101e);radial(c,p,w,0,300*density,0x33007aff,0x00007aff);return;}
  if(scene==1){
   c.drawColor(0xff050c1e);radial(c,p,w*.5f,h*.225f,w*.68f,0xff0e2469,0xff081338,0x00081338);
   c.save();c.translate(w*.5f,h*.67f);c.scale(.81f,2.7f);radial(c,p,0,0,w*.46f,0x21007aff,0x00007aff);c.restore();
   float mapW=w*.365f;map(c,p,w-22*density-mapW,26*density,mapW,mapW*68/144,.32f);return;
  }
  c.drawColor(INK);radial(c,p,w*.51f,h*.295f,w*.68f,0xff213d9e,0xff0a1740,0x000a1740);
  radial(c,p,w*.5f,h*.81f,w*.44f,0x21007aff,0x00007aff);
  p.setShader(new LinearGradient(0,h*.5f,0,h,0x00000000,0x2b000000,Shader.TileMode.CLAMP));c.drawRect(0,h*.5f,w,h,p);p.setShader(null);
 }
 static SweepGradient sweep(int[] colors,float degrees){
  SweepGradient gradient=new SweepGradient(0,0,colors,null);Matrix m=new Matrix();m.setRotate(degrees);gradient.setLocalMatrix(m);return gradient;
 }
 static void orb(Canvas c,Paint p,float w,float h,float density){
  float diameter=Math.min(w*.49f,h*.84f),top=Math.min(w*.16f,Math.max(0,h-diameter));
  float mapH=Math.min(h,w*.46f),stackH=Math.max(mapH,diameter+top),stackTop=(h-stackH)/2,r=diameter/2;
  map(c,p,w*.015f,stackTop,w*.97f,mapH,.85f);
  c.save();c.translate(w/2,stackTop+top+r);
  boolean on=Vpn.state==Vpn.ON,waiting=Vpn.state==Vpn.CONNECTING||Vpn.state==Vpn.CLOSING;
  int glow=on?MINT:waiting?0xffff9500:0xff6180ff;
  p.setStyle(Paint.Style.FILL);p.setColor(INK);p.setShadowLayer(14*density,0,0,alpha(glow,.65f));c.drawCircle(0,0,r,p);p.clearShadowLayer();
  p.setShader(sweep(new int[]{-1,glow,0xff5856d6,glow,-1,0xff007aff,ICE,0xff5856d6,glow,-1,0xff5856d6,0xff007aff,-1},-95));
  p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(3.5f*density);c.drawCircle(0,0,Math.max(0,r-1.75f*density),p);
  p.setShader(null);p.setColor(0xccffffff);p.setStrokeWidth(.6f*density);c.drawCircle(0,0,r-.3f*density,p);
  p.setStyle(Paint.Style.FILL);p.setColor(Color.WHITE);p.setShader(sweep(new int[]{INK,0xff2e4275,INK,0xff21366b,INK},-35));c.drawCircle(0,0,Math.max(0,r-6*density),p);
  p.setShader(null);p.setStyle(Paint.Style.STROKE);p.setColor(alpha(glow,.65f));p.setStrokeWidth(.7f*density);c.drawCircle(0,0,Math.max(0,r-6.35f*density),p);
  p.setStyle(Paint.Style.FILL);p.setColor(Color.WHITE);p.setShader(new RadialGradient(0,0,Math.max(1,diameter*.52f),new int[]{0x00050815,0x40050815,0xb5050815},null,Shader.TileMode.CLAMP));c.drawCircle(0,0,Math.max(0,r-9*density),p);
  p.setShader(new LinearGradient(-r,-r,0,0,alpha(glow,.38f),alpha(glow,0),Shader.TileMode.CLAMP));c.drawCircle(0,0,Math.max(0,r-9*density),p);p.setShader(null);
  p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(.65f*density);
  for(int i=0;i<120;i++){
   double a=i*Math.PI/60;float length=(i%5==0?6:3)*density,outer=diameter*.394f;
   p.setColor(i%5==0?0xb3ffffff:0x57ffffff);
   c.drawLine((float)Math.cos(a)*outer,(float)Math.sin(a)*outer,(float)Math.cos(a)*(outer-length),(float)Math.sin(a)*(outer-length),p);
  }
  p.setColor(0x09ffffff);p.setStrokeWidth(.25f*density);
  for(int n=0;n<19;n++){float rr=r-(10+n*.63f)*density;if(rr>0)c.drawCircle(0,0,rr,p);}
  p.setStrokeCap(Paint.Cap.ROUND);
  if(waiting){p.setColor(-1);p.setStrokeWidth(2.5f*density);float rr=11*density;c.drawArc(-rr,-rr,rr,rr,(SystemClock.uptimeMillis()%1000)*.36f,275,false,p);}
  else{
   p.setColor(Color.WHITE);p.setShader(new LinearGradient(0,-diameter*.17f,0,diameter*.15f,-1,on?MINT:ICE,Shader.TileMode.CLAMP));p.setStrokeWidth(diameter*.026f);p.setShadowLayer(8*density,0,0,glow);
   float rr=diameter*.14f;c.drawArc(-rr,-rr,rr,rr,-48,276,false,p);c.drawLine(0,-diameter*.17f,0,-diameter*.005f,p);p.clearShadowLayer();p.setShader(null);
  }
  p.setStrokeCap(Paint.Cap.BUTT);c.restore();
 }
 static Path polygon(float...v){Path x=new Path();x.moveTo(v[0],v[1]);for(int i=2;i<v.length;i+=2)x.lineTo(v[i],v[i+1]);x.close();return x;}
 static void wing(Canvas c,Paint p,Path shape,float x,float y,float ex,float ey,int...colors){
  p.setStyle(Paint.Style.FILL);p.setColor(Color.WHITE);p.setShader(new LinearGradient(x,y,ex,ey,colors,null,Shader.TileMode.CLAMP));c.drawPath(shape,p);p.setShader(null);
  p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(.72f);p.setColor(0xb8ffffff);c.drawPath(shape,p);
 }
 static void letter(Canvas c,Paint p,float w,float h){
  float fitted=Math.min(w,h*144/68),left=(w-fitted)/2,top=(h-fitted*68/144)/2;
  map(c,p,left,top,fitted,fitted*68/144,1);
  c.save();c.translate(left,top);c.scale(fitted/390,(fitted*68/144)/184);
  Path trail=new Path();trail.moveTo(38,167);trail.cubicTo(88,201,150,163,135,148);trail.cubicTo(132,119,92,153,110,166);trail.cubicTo(129,189,163,172,193,151);
  p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(1.55f);p.setStrokeCap(Paint.Cap.ROUND);p.setColor(0xedffffff);p.setPathEffect(new DashPathEffect(new float[]{.2f,5.3f},0));p.setShadowLayer(2,0,0,0xff007aff);c.drawPath(trail,p);p.clearShadowLayer();p.setPathEffect(null);
  Path plane=new Path();plane.moveTo(162,100);plane.lineTo(275,60);plane.quadTo(284,56,282,66);plane.lineTo(249,154);plane.quadTo(245,164,237,158);plane.lineTo(217,139);plane.lineTo(198,154);plane.quadTo(191,158,191,151);plane.lineTo(191,121);plane.lineTo(160,110);plane.quadTo(150,106,162,100);plane.close();
  p.setStyle(Paint.Style.FILL);p.setColor(Color.WHITE);p.setShader(new LinearGradient(214,79,236,148,new int[]{-1,ICE,0xff2b61db,ICE,-1},null,Shader.TileMode.CLAMP));p.setShadowLayer(6,0,0,0xff007aff);c.drawPath(plane,p);p.clearShadowLayer();p.setShader(null);
  p.setStyle(Paint.Style.STROKE);p.setColor(-1);p.setStrokeWidth(1.15f);c.drawPath(plane,p);
  wing(c,p,polygon(192,121,280,62,209,134,193,153),192,121,280,62,ICE,0xff007aff,INK,ICE);
  wing(c,p,polygon(193,153,217,139,209,134),193,153,217,139,ICE,0xff007aff,0xff5856d6);
  wing(c,p,polygon(242,159,280,62,209,134),242,159,280,62,ICE,0xff1a45ba,ICE,-1);
  p.setStrokeCap(Paint.Cap.BUTT);c.restore();
 }
 static final class Glass extends Drawable{
  final Paint p=new Paint(3);final float radius,stroke;final int style;
  Glass(Context c,int radius,int style){this.radius=radius;this.style=style;stroke=.75f*c.getResources().getDisplayMetrics().density;}
  public void draw(Canvas canvas){
   Rect b=getBounds();RectF r=new RectF(b.left+stroke/2,b.top+stroke/2,b.right-stroke/2,b.bottom-stroke/2);
   p.setStyle(Paint.Style.FILL);
   int[] fill=style==2?new int[]{0x10ffffff,0x07ffffff}:style==3?new int[]{0x16ffffff,0x295856d6,0x0bffffff}:new int[]{0x8c1a2542,0xa60e1426};
   p.setShader(new LinearGradient(r.left,r.top,r.right,r.bottom,fill,null,Shader.TileMode.CLAMP));canvas.drawRoundRect(r,radius,radius,p);
   int[] border=style==2?new int[]{0x8f8aabff,0x8f8aabff}:style==3?new int[]{0xaa788fd1,0xaa788fd1}:new int[]{style==1?0xe68cadff:0x948cadff,0x1cffffff,style==1?0xb08c8fff:0x428c8fff};
   p.setShader(new LinearGradient(r.left,r.top,r.right,r.bottom,border,null,Shader.TileMode.CLAMP));p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(stroke);canvas.drawRoundRect(r,radius,radius,p);p.setShader(null);
  }
  public void setAlpha(int a){} public void setColorFilter(ColorFilter f){}public int getOpacity(){return PixelFormat.TRANSLUCENT;}
 }
 static final class Sheet extends Drawable{
  final Paint p=new Paint(3);final float scale;Sheet(Context c){scale=c.getResources().getDisplayMetrics().density;}
  public void draw(Canvas c){Rect b=getBounds();RectF r=new RectF(b);c.save();Path clip=new Path();clip.addRoundRect(r,19*scale,19*scale,Path.Direction.CW);c.clipPath(clip);p.setStyle(Paint.Style.FILL);p.setColor(Color.WHITE);p.setShader(new LinearGradient(0,b.top,0,b.bottom,0xff111726,0xff0a1125,Shader.TileMode.CLAMP));c.drawRect(r,p);p.setShader(null);radial(c,p,b.centerX(),b.top,220*scale,0x217a87ff,0x007a87ff);p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(.8f*scale);p.setShader(new LinearGradient(0,b.top,0,b.top+b.height()*.08f,0x577a87ff,0x007a87ff,Shader.TileMode.CLAMP));c.drawRoundRect(r,19*scale,19*scale,p);p.setShader(null);c.restore();}
  public void setAlpha(int a){}public void setColorFilter(ColorFilter f){}public int getOpacity(){return PixelFormat.TRANSLUCENT;}
 }
 static final class Waves extends Drawable{
  final Paint p=new Paint(3);final float scale;Waves(Context c){scale=c.getResources().getDisplayMetrics().density;}
  public void draw(Canvas c){
   Rect b=getBounds();float w=b.width(),h=b.height();c.save();c.translate(b.left,b.top);Path clip=new Path();clip.addRoundRect(new RectF(0,0,w,h),16*scale,16*scale,Path.Direction.CW);c.clipPath(clip);
   p.setStyle(Paint.Style.FILL);p.setColor(Color.WHITE);p.setShader(new LinearGradient(0,0,w,h,new int[]{0xff1a3063,0xff09132b,0xff162654},null,Shader.TileMode.CLAMP));c.drawRect(0,0,w,h,p);p.setShader(null);
   for(int k=0;k<3;k++){
    float tx=w*(.83f+k*.075f),ty=-.05f*h,bx=w*(.48f-k*.08f),by=1.15f*h;Path edge=new Path();edge.moveTo(bx,by);edge.cubicTo(.62f*w,(.31f+k*.15f)*h,(.65f+k*.09f)*w,(.85f-k*.22f)*h,tx,ty);
    p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(18*scale);p.setColor(0x16007aff);c.drawPath(edge,p);p.setStrokeWidth(6*scale);p.setColor(0x478aabff);c.drawPath(edge,p);
    Path band=new Path(edge);band.lineTo(1.05f*w,-.05f*h);band.lineTo(1.05f*w,1.15f*h);band.close();p.setStyle(Paint.Style.FILL);p.setColor(Color.WHITE);p.setShader(new LinearGradient(tx,ty,.91f*w,h,0xff040917,0xff122145,Shader.TileMode.CLAMP));c.drawPath(band,p);
    p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(.85f*scale);p.setShader(new LinearGradient(tx,ty,bx,by,new int[]{-1,0xff8aabff,0x14007aff,0xff8aabff,-1},null,Shader.TileMode.CLAMP));c.drawPath(edge,p);p.setShader(null);
   }
   p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(.45f*scale);for(int i=0;i<180;i++){float y=i/90f-.9f;p.setColor(i%3==0?0x09ffffff:0x04ffffff);c.drawLine(0,y*h,w,(y+.88f)*h,p);}p.setStrokeWidth(.65f*scale);p.setColor(0x618aabff);c.drawRoundRect(new RectF(.5f,.5f,w-.5f,h-.5f),16*scale,16*scale,p);c.restore();
  }
  public void setAlpha(int a){}public void setColorFilter(ColorFilter f){}public int getOpacity(){return PixelFormat.TRANSLUCENT;}
 }
}
