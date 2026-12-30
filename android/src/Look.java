package io.github.dexsium.novavpn;

import android.content.*;
import android.graphics.*;
import android.graphics.drawable.*;
import android.os.SystemClock;
import android.view.*;
import android.widget.*;
import android.text.TextUtils;
import static io.github.dexsium.novavpn.Art.*;
final class Look {
 static final int RULE=0xa8788fd1,LILAC=0xffb0b8fc,SECONDARY=0xffcfd6eb,NIGHT=0xff09101e;
 static int d(Context c,float x){return (int)(x*c.getResources().getDisplayMetrics().density+.5f);}
 static GradientDrawable panel(int radius){
  GradientDrawable g=new GradientDrawable(GradientDrawable.Orientation.TL_BR,new int[]{0xc024304a,0xc1141f37,0xc01b2845});
  g.setCornerRadius(radius);g.setStroke(1,0xaa788fd1);return g;
 }
 static Drawable glass(Context c,int radius,boolean emphasized){return new Visuals.Glass(c,d(c,radius),emphasized?1:0);}
 static Drawable settings(Context c){return new Visuals.Glass(c,d(c,13),2);}
 static Drawable subscription(Context c){return new Visuals.Glass(c,d(c,13),3);}
 static final class SubscriptionCard extends Drawable {
  final Paint p=new Paint(3); final float radius;
  SubscriptionCard(Context c){radius=d(c,18);}
  public void draw(Canvas c){Rect r=getBounds();RectF box=new RectF(r.left+.75f,r.top+.75f,r.right-.75f,r.bottom-.75f);
   p.setStyle(Paint.Style.FILL);p.setColor(0xff070e23);c.drawRoundRect(box,radius,radius,p);
   c.save();Path clip=new Path();clip.addRoundRect(box,radius,radius,Path.Direction.CW);c.clipPath(clip);
   float glow=Math.max(1,r.width()*.6f);p.setShader(new RadialGradient(r.right*.8f,r.top,glow,new int[]{0x663456c0,0x11223b88,0x00223b88},null,Shader.TileMode.CLAMP));c.drawRect(box,p);c.restore();
   p.setStyle(Paint.Style.STROKE);p.setShader(new LinearGradient(r.left,r.bottom,r.right,r.top,new int[]{0xff8d7ece,0xff596398,0xff477ea6},null,Shader.TileMode.CLAMP));
   p.setAlpha(45);p.setStrokeWidth(5);c.drawRoundRect(box,radius,radius,p);p.setAlpha(255);p.setStrokeWidth(1.5f);c.drawRoundRect(box,radius,radius,p);p.setShader(null);p.setStyle(Paint.Style.FILL);
  }
  public void setAlpha(int alpha){} public void setColorFilter(ColorFilter filter){} public int getOpacity(){return PixelFormat.TRANSLUCENT;}
 }
 static Drawable dock(Context c){
  GradientDrawable base=new GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM,new int[]{0xf31c243a,0xf010172a});base.setCornerRadius(d(c,24));base.setStroke(Math.max(1,d(c,.7f)),0x3b007aff);return base;
 }
 static void line(LinearLayout p,int inset){
  View v=new View(p.getContext());v.setBackgroundColor(RULE);LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-1,1);lp.leftMargin=inset;p.addView(v,lp);
 }
 static GradientDrawable modal(int radius){
  GradientDrawable g=new GradientDrawable(GradientDrawable.Orientation.TL_BR,new int[]{0xfa20345b,0xf7101c32,0xfa151f36});
  g.setCornerRadius(radius);g.setStroke(1,0xff9eafff);return g;
 }
 static TextView label(Context c,String title,int size,int color){
  TextView t=new TextView(c);t.setText(title);t.setTextSize(size);t.setTextColor(color);t.setGravity(Gravity.CENTER_VERTICAL);return t;
 }
 static final class Toggle extends Switch{
  final Paint p=new Paint(3);
  Toggle(Context c){super(c);setPadding(0,0,0,0);}
  public void onMeasure(int w,int h){super.onMeasure(w,h);setMeasuredDimension(resolveSize(d(getContext(),52),w),resolveSize(d(getContext(),44),h));}
  protected void onDraw(Canvas c){
   float scale=getResources().getDisplayMetrics().density,cy=getHeight()/2f,left=(getWidth()-50*scale)/2;
   p.setColor(isChecked()?0xff087eff:0xff384052);c.drawRoundRect(left,cy-14*scale,left+50*scale,cy+14*scale,14*scale,14*scale,p);
   p.setColor(0x22000000);float x=left+(isChecked()?36:14)*scale;c.drawCircle(x,cy+scale,12.5f*scale,p);
   p.setColor(Color.WHITE);c.drawCircle(x,cy,12.2f*scale,p);
  }
 }
 static final class Slider extends SeekBar{
  final Paint p=new Paint(3);
  Slider(Context c){super(c);setPadding(d(c,8),0,d(c,8),0);}
  protected void onDraw(Canvas c){
   float start=getPaddingLeft(),end=getWidth()-getPaddingRight(),y=getHeight()/2f,half=d(getContext(),2);
   p.setColor(0xff515b70);c.drawRoundRect(start,y-half,end,y+half,half,half,p);
   float x=start+(end-start)*getProgress()/Math.max(1f,getMax());p.setColor(BLUE);c.drawRoundRect(start,y-half,x,y+half,half,half,p);
   p.setColor(0x33000000);c.drawCircle(x,y+d(getContext(),1),d(getContext(),12.5f),p);p.setColor(Color.WHITE);c.drawCircle(x,y,d(getContext(),12),p);
  }
 }
 static LinearLayout row(MainActivity a,LinearLayout parent,String name,String icon,String detail,Runnable action){
  LinearLayout r=new LinearLayout(a);r.setGravity(Gravity.CENTER_VERTICAL);r.setMinimumHeight(a.dp(48));
  if(icon!=null){
   Art im=new Art(a,icon,name.equals("Выйти из аккаунта")?0xffff7064:a.tab==4?0xff8aabff:LILAC);r.addView(im,new LinearLayout.LayoutParams(a.dp(25),a.dp(25)));
   View line=new View(a);boolean separator=a.screen.equals("profile-settings");line.setBackgroundColor(separator?RULE:0x00000000);LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(separator?1:a.dp(16),a.dp(29));if(separator)lp.setMargins(a.dp(14),0,a.dp(14),0);r.addView(line,lp);
  }
  TextView t=label(a,name,a.screen.equals("ping")||a.tab!=4?17:15,name.equals("Выйти из аккаунта")?0xffff7064:WHITE);r.addView(t,new LinearLayout.LayoutParams(0,-2,1));
  if(detail!=null){TextView val=label(a,detail,a.screen.equals("ping")?17:14,a.screen.equals("ping")?BLUE:SECONDARY);val.setGravity(Gravity.RIGHT|Gravity.CENTER_VERTICAL);r.addView(val);}
  if(action!=null){TextView arrow=label(a,"›",24,LILAC);arrow.setPadding(a.dp(10),0,0,0);r.addView(arrow);r.setOnClickListener(v->action.run());r.setFocusable(true);}
  parent.addView(r,new LinearLayout.LayoutParams(-1,-2));return r;
 }
 static void method(MainActivity a,LinearLayout parent,String name,String icon,Runnable action){
  LinearLayout row=new LinearLayout(a);row.setGravity(Gravity.CENTER_VERTICAL);row.setMinimumHeight(a.dp(44));row.setPadding(0,a.dp(7),0,a.dp(7));Art glyph=new Art(a,icon,BLUE);row.addView(glyph,new LinearLayout.LayoutParams(a.dp(26),a.dp(23)));TextView title=a.text(name,15,WHITE);LinearLayout.LayoutParams text=new LinearLayout.LayoutParams(0,-2,1);text.leftMargin=a.dp(17);row.addView(title,text);row.addView(a.text("›",21,0xad9ca6c2));row.setOnClickListener(v->action.run());parent.addView(row,new LinearLayout.LayoutParams(-1,-2));
 }
 static Drawable inline(MainActivity a,String name,int color,int size){
  return new Drawable(){final Art art=new Art(a,name,color);public int getIntrinsicWidth(){return a.dp(size);}public int getIntrinsicHeight(){return a.dp(size);}public void draw(Canvas c){Rect b=getBounds();c.save();c.translate(b.left,b.top);art.layout(0,0,b.width(),b.height());art.draw(c);c.restore();}public void setAlpha(int alpha){}public void setColorFilter(ColorFilter f){}public int getOpacity(){return PixelFormat.TRANSLUCENT;}};
 }
 static final class Border extends android.graphics.drawable.Drawable {
  final Paint p=new Paint(3);final Path path=new Path(),segment=new Path();final PathMeasure measure=new PathMeasure();
  final int radius,color;boolean busy;int fill;
  Border(Context c,int r,int color,int fill){radius=d(c,r);this.color=color;this.fill=fill;}
  void busy(boolean b){busy=b;invalidateSelf();}
  public void draw(Canvas c){
   Rect b=getBounds();RectF box=new RectF(b.left+.75f,b.top+.75f,b.right-.75f,b.bottom-.75f);
   p.setStyle(Paint.Style.FILL);p.setColor(fill);c.drawRoundRect(box,radius,radius,p);
   path.reset();path.addRoundRect(box,radius,radius,Path.Direction.CW);
   p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(1.3f);p.setColor(color);c.drawPath(path,p);
   if(busy&&isVisible()){
    measure.setPath(path,false);float len=measure.getLength();float end=len*(SystemClock.uptimeMillis()%1250)/1250f;
    p.setStrokeCap(Paint.Cap.ROUND);
    for(int i=0;i<8;i++){
     float start=end-len*(.3f-.035f*i);segment.reset();measure.getSegment(Math.max(0,start),end,segment,true);if(start<0)measure.getSegment(len+start,len,segment,true);
     p.setStrokeWidth(2+i*.14f);p.setColor(Color.argb(55+i*20,119,255,227));c.drawPath(segment,p);
    }
    segment.reset();measure.getSegment(Math.max(0,end-len*.025f),end,segment,true);p.setColor(Color.WHITE);p.setStrokeWidth(2);c.drawPath(segment,p);
    scheduleSelf(frame,SystemClock.uptimeMillis()+33);
   }
  }
  final Runnable frame=()->invalidateSelf();
  public boolean setVisible(boolean visible,boolean restart){if(!visible)unscheduleSelf(frame);return super.setVisible(visible,restart);}
  public void setAlpha(int a){} public void setColorFilter(ColorFilter f){}public int getOpacity(){return PixelFormat.TRANSLUCENT;}
 }
 static final class Action extends LinearLayout {
  final TextView label;final Art icon;final Border border;boolean busy;String normal;
  Action(MainActivity a,String image,String name,boolean telegram,Runnable run){
   super(a);setGravity(Gravity.CENTER);setPadding(a.dp(7),0,a.dp(7),0);setMinimumHeight(a.dp(32));setFocusable(true);
   border=new Border(a,telegram?10:7,telegram?0xff61cde3:LILAC,telegram?0x201ab5d9:0x10060b22);setBackground(border);
   icon=new Art(a,image,telegram?0xff61cde3:LILAC);addView(icon,new LinearLayout.LayoutParams(a.dp(16),a.dp(16)));
   label=Look.label(a,name,12,WHITE);LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-2,-2);lp.leftMargin=name.isEmpty()?0:a.dp(7);addView(label,lp);
   label.setMaxLines(1);label.setEllipsize(TextUtils.TruncateAt.END);normal=name;setContentDescription(name.isEmpty()?image:name);setOnClickListener(v->run.run());
  }
  void loading(boolean value){busy=value;border.busy(value);if(value){icon.setVisibility(GONE);label.setVisibility(VISIBLE);label.setText("Стоп");}else{icon.setVisibility(VISIBLE);label.setText(normal);}}
  void result(String text,boolean symbol){
   busy=false;border.busy(false);icon.setVisibility(GONE);label.setVisibility(VISIBLE);
   boolean ok=text.endsWith("мс");label.setText(symbol?(ok?"●":"×"):text);label.setTextColor(ok?MINT:0xffff8c81);setContentDescription("Пинг · "+text);
  }
 }
 static class Flag extends View {
  final String flag;final Paint p=new Paint(3);
  Flag(Context c,String flag){super(c);this.flag=flag;setContentDescription(flag);}
  protected void onDraw(Canvas c){
   float w=getWidth(),h=getHeight();Path mask=new Path();mask.addRoundRect(new RectF(0,0,w,h),d(getContext(),4.5f),d(getContext(),4.5f),Path.Direction.CW);c.clipPath(mask);
   int[] colors;
   if(flag.equals("🇦🇹"))colors=new int[]{0xffed2939,-1,0xffed2939};
   else if(flag.equals("🇩🇪"))colors=new int[]{0xff131313,0xffdc252f,0xffffce32};
   else if(flag.equals("🇷🇺"))colors=new int[]{-1,0xff275bb9,0xffdf3542};
   else if(flag.equals("🇫🇮")){c.drawColor(-1);p.setColor(0xff003978);c.drawRect(0,h*.36f,w,h*.64f,p);c.drawRect(w*.32f,0,w*.5f,h,p);return;}
   else if(flag.equals("🇰🇿")){c.drawColor(0xff04b3d2);p.setColor(0xffffd750);c.drawCircle(w*.53f,h*.43f,h*.19f,p);p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(h*.05f);c.drawArc(w*.25f,h*.25f,w*.8f,h*.88f,25,130,false,p);p.setStyle(Paint.Style.FILL);return;}
   else if(!flag.isEmpty()){p.setTextSize(h*1.05f);p.setTextAlign(Paint.Align.CENTER);Paint.FontMetrics metrics=p.getFontMetrics();c.drawText(flag,w/2,(h-metrics.ascent-metrics.descent)/2,p);return;}
   else {p.setColor(LILAC);p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(2);c.drawCircle(w/2,h/2,h*.45f,p);c.drawOval(w*.3f,h*.05f,w*.7f,h*.95f,p);c.drawLine(w*.13f,h/2,w*.87f,h/2,p);return;}
   for(int i=0;i<colors.length;i++){p.setColor(colors[i]);c.drawRect(0,h*i/colors.length,w,h*(i+1)/colors.length,p);}
  }
 }
 static String flag(String name){
  java.util.regex.Matcher emoji=java.util.regex.Pattern.compile("[\\x{1F1E6}-\\x{1F1FF}]{2}").matcher(name);if(emoji.find())return emoji.group();
  String s=name.toLowerCase(java.util.Locale.ROOT);
  if(s.contains("австр")||s.contains("austria"))return "🇦🇹";if(s.contains("финл")||s.contains("helsinki"))return "🇫🇮";
  if(s.contains("герман")||s.contains("germany"))return "🇩🇪";if(s.contains("казах"))return "🇰🇿";if(s.contains("великобрит")||s.contains("united kingdom"))return "🇬🇧";if(s.contains("корея")||s.contains("korea"))return "🇰🇷";if(s.contains("сша")||s.contains("united states"))return "🇺🇸";return "";
 }
 static final class Stripe extends android.graphics.drawable.Drawable{
  final Paint p=new Paint();final boolean selected;final int width;
  Stripe(boolean on,int width){selected=on;this.width=width;}
  public void draw(Canvas c){
   Rect b=getBounds();
   p.setColor(0xff070e23);c.drawRect(b,p);
   if(selected){p.setShader(new LinearGradient(b.left,0,b.right,0,new int[]{0x302a3b61,0xaf26387a,0x302a3b61},null,Shader.TileMode.CLAMP));c.drawRect(b,p);p.setShader(null);}
   p.setColor(RULE);c.drawRect(b.left,b.bottom-1,b.right,b.bottom,p);
   if(selected){p.setColor(Visuals.SERVER_MINT);c.drawRect(b.left,b.top,b.left+width,b.bottom,p);}
  }
  public void setAlpha(int a){} public void setColorFilter(ColorFilter f){} public int getOpacity(){return PixelFormat.TRANSLUCENT;}
 }
 static final class SwipeSymbol extends View{
  final Paint ink=new Paint(Paint.ANTI_ALIAS_FLAG);final Path outline=new Path();final RectF bounds=new RectF();
  SwipeSymbol(Context context,String name){
   super(context);ink.setColor(WHITE);ink.setStyle(Paint.Style.STROKE);ink.setStrokeWidth(1.6f);ink.setStrokeCap(Paint.Cap.ROUND);ink.setStrokeJoin(Paint.Join.ROUND);
   if(name.equals("trash")){
    outline.moveTo(-8,-6.5f);outline.lineTo(8,-6.5f);outline.addRoundRect(new RectF(-3,-10,3,-6.5f),.9f,.9f,Path.Direction.CW);
    outline.moveTo(-6.4f,-6.5f);outline.lineTo(-5.7f,9);outline.quadTo(-5.6f,10.5f,-4.1f,10.5f);outline.lineTo(4.1f,10.5f);outline.quadTo(5.6f,10.5f,5.7f,9);outline.lineTo(6.4f,-6.5f);
    outline.moveTo(-2.4f,-3);outline.lineTo(-2.4f,7);outline.moveTo(2.4f,-3);outline.lineTo(2.4f,7);
   }else{
    for(int i=0;i<10;i++){double angle=-Math.PI/2+i*Math.PI/5;float radius=i%2==0?10.4f:4.8f;float x=radius*(float)Math.cos(angle),y=radius*(float)Math.sin(angle);if(i==0)outline.moveTo(x,y);else outline.lineTo(x,y);}outline.close();
    if(name.equals("star-off")){outline.moveTo(-10,-10);outline.lineTo(10,10);}
   }
   outline.computeBounds(bounds,true);
  }
  protected void onDraw(Canvas canvas){float scale=Math.min(getWidth(),getHeight())/24f;canvas.save();canvas.translate(getWidth()*.5f,getHeight()*.5f);canvas.scale(scale,scale);canvas.translate(-bounds.centerX(),-bounds.centerY());canvas.drawPath(outline,ink);canvas.restore();}
 }
 static final class Swipe extends FrameLayout{
  final MainActivity a;final LinearLayout content;final int span,slop;final boolean leading;final FrameLayout leftAction,rightAction;final Runnable favorite,delete;
  float x,y,start;boolean horizontal,vertical,closeTap,armed,allowFullDelete=true;android.animation.ValueAnimator motion;VelocityTracker velocity;
  Swipe(MainActivity a,LinearLayout content,Runnable favorite,Runnable delete){
   super(a);this.a=a;this.content=content;this.favorite=favorite;this.delete=delete;span=a.dp(82);slop=ViewConfiguration.get(a).getScaledTouchSlop();leading=favorite!=null;setClipChildren(true);
   leftAction=action(a,"star","В избранное",0xffff9500);if(leading){addView(leftAction,new FrameLayout.LayoutParams(-1,-1));leftAction.setOnClickListener(v->complete(1));}
   rightAction=action(a,"trash","Удалить",0xffff3b30);rightAction.setContentDescription(leading?"Удалить сервер":"Удалить запись");addView(rightAction,new FrameLayout.LayoutParams(-1,-1));rightAction.setOnClickListener(v->complete(-1));
   addView(content,new FrameLayout.LayoutParams(-1,-2));setBackgroundColor(0xff070e23);shift(0);
  }
  static FrameLayout action(MainActivity a,String image,String name,int color){
   FrameLayout box=new FrameLayout(a){protected void onLayout(boolean changed,int l,int t,int r,int b){
    super.onLayout(changed,l,t,r,b);if(getChildCount()<2)return;View icon=getChildAt(0),title=getChildAt(1);int width=r-l,height=b-t;boolean captions=height>=a.dp(76);title.setVisibility(captions?VISIBLE:INVISIBLE);
    int group=icon.getMeasuredHeight()+(captions?a.dp(4)+title.getMeasuredHeight():0),top=(height-group)/2;
    int left=(width-icon.getMeasuredWidth())/2;icon.layout(left,top,left+icon.getMeasuredWidth(),top+icon.getMeasuredHeight());
    int titleTop=top+icon.getMeasuredHeight()+a.dp(4),titleLeft=(width-title.getMeasuredWidth())/2;title.layout(titleLeft,titleTop,titleLeft+title.getMeasuredWidth(),titleTop+title.getMeasuredHeight());
   }};
   box.setBackgroundColor(color);box.setContentDescription(name);box.setFocusable(true);
   box.addView(new SwipeSymbol(a,image),new FrameLayout.LayoutParams(a.dp(25),a.dp(27),Gravity.CENTER));TextView title=label(a,name,11,WHITE);title.setGravity(Gravity.CENTER);title.setMaxLines(2);box.addView(title,new FrameLayout.LayoutParams(a.dp(78),-2,Gravity.CENTER));return box;
  }
  void favoriteState(boolean selected){if(!leading)return;SwipeSymbol icon=new SwipeSymbol(a,selected?"star-off":"star");leftAction.removeViewAt(0);leftAction.addView(icon,0,new FrameLayout.LayoutParams(a.dp(25),a.dp(27),Gravity.CENTER));((TextView)leftAction.getChildAt(1)).setText(selected?"Убрать":"В избранное");leftAction.setContentDescription(selected?"Убрать из избранного":"Добавить в избранное");}
  void stopMotion(){if(motion!=null){motion.cancel();motion=null;}}
  void paintAction(FrameLayout action,boolean shown,int exposed,boolean left){
   action.setVisibility(shown?VISIBLE:INVISIBLE);int width=getWidth();action.setClipBounds(left?new Rect(0,0,exposed,getHeight()):new Rect(width-exposed,0,width,getHeight()));
   float offset=(width-exposed)*.5f*(left?-1:1),alpha=Math.min(1,exposed/(float)a.dp(40));
   for(int i=0;i<action.getChildCount();i++){View child=action.getChildAt(i);child.setTranslationX(offset);child.setAlpha(alpha);}
  }
  void shift(float amount){
   amount=Math.max(-getWidth(),Math.min(leading?getWidth():0,amount));content.setTranslationX(amount);int exposed=Math.min(getWidth(),(int)Math.ceil(Math.abs(amount)));
   paintAction(rightAction,amount<0,exposed,false);if(leading)paintAction(leftAction,amount>0,exposed,true);invalidate();
  }
  void drag(float raw){
   boolean full=raw>0?leading:allowFullDelete;float distance=Math.abs(raw);
   if(distance>span)distance=span+(distance-span)*(full?.85f:.20f);
   shift(Math.signum(raw)*distance);boolean next=full&&distance>getWidth()*.65f;
   if(next&&!armed)performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK);armed=next;
  }
  void settle(float to){settle(to,null);}
  void settle(float to,Runnable completion){
   stopMotion();motion=android.animation.ValueAnimator.ofFloat(content.getTranslationX(),to);motion.setDuration(300);
   motion.setInterpolator(input->{double rate=10,frequency=4.8;double value=1-Math.exp(-rate*input)*(Math.cos(frequency*input)+rate/frequency*Math.sin(frequency*input));double end=1-Math.exp(-rate)*(Math.cos(frequency)+rate/frequency*Math.sin(frequency));return (float)(value/end);});
   motion.addUpdateListener(v->shift((Float)v.getAnimatedValue()));motion.addListener(new android.animation.AnimatorListenerAdapter(){boolean cancelled;public void onAnimationCancel(android.animation.Animator animation){cancelled=true;}public void onAnimationEnd(android.animation.Animator animation){if(motion==animation)motion=null;if(!cancelled&&completion!=null)completion.run();}});motion.start();
  }
  void complete(int direction){settle(direction*getWidth(),()->{if(a.openSwipe==this)a.openSwipe=null;if(direction>0)favorite.run();else delete.run();});}
  void reset(){if(a.openSwipe==this)a.openSwipe=null;settle(0);}
  void releaseParent(){if(getParent()!=null)getParent().requestDisallowInterceptTouchEvent(false);}
  void recycleVelocity(){if(velocity!=null){velocity.recycle();velocity=null;}}
  void beginHorizontal(){horizontal=true;if(a.openSwipe!=null&&a.openSwipe!=this)a.openSwipe.reset();a.openSwipe=this;if(getParent()!=null)getParent().requestDisallowInterceptTouchEvent(true);}
  public boolean onInterceptTouchEvent(MotionEvent e){
   switch(e.getActionMasked()){
    case MotionEvent.ACTION_DOWN:
     stopMotion();recycleVelocity();velocity=VelocityTracker.obtain();velocity.addMovement(e);x=e.getX();y=e.getY();start=content.getTranslationX();horizontal=vertical=armed=false;
     closeTap=start>0&&x>start||start<0&&x<getWidth()+start;
     if(getParent()!=null)getParent().requestDisallowInterceptTouchEvent(true);return closeTap;
    case MotionEvent.ACTION_MOVE:
     float dx=e.getX()-x,dy=e.getY()-y;
     if(!vertical&&Math.abs(dx)>slop&&Math.abs(dx)>Math.abs(dy)*1.2f){beginHorizontal();return true;}
     if(!horizontal&&Math.abs(dy)>slop){vertical=true;releaseParent();}break;
    case MotionEvent.ACTION_UP:case MotionEvent.ACTION_CANCEL:releaseParent();recycleVelocity();break;
   }
   return false;
  }
  public boolean onTouchEvent(MotionEvent e){
   if(velocity!=null)velocity.addMovement(e);
   switch(e.getActionMasked()){
    case MotionEvent.ACTION_MOVE:
     if(!horizontal&&!vertical&&Math.abs(e.getX()-x)>slop&&Math.abs(e.getX()-x)>Math.abs(e.getY()-y)*1.2f)beginHorizontal();
     if(horizontal)drag(start+e.getX()-x);else if(Math.abs(e.getY()-y)>slop){vertical=true;releaseParent();}return true;
    case MotionEvent.ACTION_UP:
     releaseParent();float speed=0;if(velocity!=null){velocity.computeCurrentVelocity(1000);speed=velocity.getXVelocity();}recycleVelocity();
     if(closeTap&&!horizontal||vertical){reset();return true;}float amount=content.getTranslationX();
     if(armed){complete(amount>0?1:-1);return true;}
     boolean quick=Math.abs(speed)>a.dp(600),opening=Math.signum(speed)==Math.signum(amount);
     settle(quick?(opening?Math.signum(amount)*span:0):Math.abs(amount)>span*.35f?Math.signum(amount)*span:0);return true;
    case MotionEvent.ACTION_CANCEL:releaseParent();recycleVelocity();if(vertical)reset();else settle(Math.abs(start)>span*.5f?Math.signum(start)*span:0);return true;
   }
   return true;
  }
  protected void onSizeChanged(int w,int h,int oldw,int oldh){super.onSizeChanged(w,h,oldw,oldh);shift(content.getTranslationX());}
  protected void onDetachedFromWindow(){stopMotion();recycleVelocity();if(a.openSwipe==this)a.openSwipe=null;super.onDetachedFromWindow();}
 }
}
