package io.github.dexsium.novavpn;

import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.hardware.Camera;
import android.os.*;
import android.view.*;
import android.widget.*;
import com.google.zxing.*;
import com.google.zxing.common.HybridBinarizer;
import java.util.*;
public final class Scanner extends Activity implements SurfaceHolder.Callback, Camera.PreviewCallback {
 private Camera camera; private boolean scanning;private SurfaceView surface;
 @Override public void onCreate(Bundle b){super.onCreate(b);getWindow().addFlags(128);surface=new SurfaceView(this);setContentView(surface);surface.getHolder().addCallback(this);if(checkSelfPermission("android.permission.CAMERA")!=PackageManager.PERMISSION_GRANTED)requestPermissions(new String[]{"android.permission.CAMERA"},1);}
 @Override public void onRequestPermissionsResult(int r,String[] p,int[] g){super.onRequestPermissionsResult(r,p,g);if(g.length>0&&g[0]==PackageManager.PERMISSION_GRANTED)start();else finish();}
 void start(){
  if(camera!=null||checkSelfPermission("android.permission.CAMERA")!=PackageManager.PERMISSION_GRANTED)return;
  try{camera=Camera.open();Camera.Parameters p=camera.getParameters();
   if(p.getSupportedFocusModes().contains(Camera.Parameters.FOCUS_MODE_CONTINUOUS_PICTURE))p.setFocusMode(Camera.Parameters.FOCUS_MODE_CONTINUOUS_PICTURE);
   camera.setParameters(p);camera.setDisplayOrientation(90);camera.setPreviewDisplay(surface.getHolder());camera.setPreviewCallback(this);camera.startPreview();
  }catch(Exception e){Toast.makeText(this,"Камера недоступна",Toast.LENGTH_LONG).show();finish();}
 }
 @Override public void surfaceCreated(SurfaceHolder h){start();}
 @Override public void surfaceChanged(SurfaceHolder h,int f,int w,int x){}
 @Override public void surfaceDestroyed(SurfaceHolder h){release();}
 @Override protected void onPause(){release();super.onPause();}
 @Override protected void onResume(){super.onResume();if(surface!=null&&surface.getHolder().getSurface().isValid())start();}
 void release(){if(camera!=null){camera.setPreviewCallback(null);camera.stopPreview();camera.release();camera=null;}}
 @Override public void onPreviewFrame(byte[] frame,Camera c){
  if(scanning)return;scanning=true;Camera.Size size=c.getParameters().getPreviewSize();byte[] image=frame.clone();
  Data.work.execute(()->{
   try{PlanarYUVLuminanceSource source=new PlanarYUVLuminanceSource(image,size.width,size.height,0,0,size.width,size.height,false);
    Map<DecodeHintType,Object> hints=new EnumMap<>(DecodeHintType.class);hints.put(DecodeHintType.POSSIBLE_FORMATS,Collections.singletonList(BarcodeFormat.QR_CODE));
    String value=new MultiFormatReader().decode(new BinaryBitmap(new HybridBinarizer(source)),hints).getText();
    runOnUiThread(()->{setResult(RESULT_OK,new Intent().putExtra("value",value));finish();});
   }catch(Exception e){scanning=false;}
  });
 }
}
