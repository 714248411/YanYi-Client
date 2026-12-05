package org.localsend.localsend_app;

import android.app.*;
import android.content.*;
import android.graphics.*;
import android.hardware.display.*;
import android.media.*;
import android.media.projection.*;
import android.os.*;
import android.util.*;
import android.view.WindowManager;
import java.io.ByteArrayOutputStream;
import java.nio.ByteBuffer;

/** Consented display capture for devices without AccessibilityService.takeScreenshot. */
public final class LegacyProjection extends Service {
    public static final class Consent extends Activity {
        private int session() { return getIntent().getIntExtra("session",-1); }
        @Override public void onCreate(Bundle state) {
            super.onCreate(state);
            if (!AttendedInput.waiting(session())) { finish(); return; }
            if (state==null) startActivityForResult(getSystemService(MediaProjectionManager.class).createScreenCaptureIntent(),1);
        }
        @Override protected void onActivityResult(int request,int result,Intent data) {
            super.onActivityResult(request,result,data);
            if (request==1 && AttendedInput.waiting(session())) {
                if (result==RESULT_OK && data!=null) {
                    Intent start=new Intent(this,LegacyProjection.class).putExtra("grant",data).putExtra("session",session());
                    if (Build.VERSION.SDK_INT>=26) startForegroundService(start); else startService(start);
                } else AttendedInput.captureDenied(session());
            }
            finish();
        }
    }

    private MediaProjection projection;
    private VirtualDisplay display;
    private ImageReader reader;
    private int session=-1,width,height;
    private long lastFrame;
    private final Handler ui=new Handler(Looper.getMainLooper());
    private final MediaProjection.Callback stopped=new MediaProjection.Callback() {
        @Override public void onStop() {stopSelf();}
    };
    private final Runnable resize=new Runnable() {
        public void run() {
            if(projection==null)return;
            try {configure();ui.postDelayed(this,500);}catch(RuntimeException error){stopSelf();}
        }
    };
    @Override public IBinder onBind(Intent intent){return null;}
    @Override public int onStartCommand(Intent intent,int flags,int id) {
        Notification.Builder n;
        if(Build.VERSION.SDK_INT>=26) {
            getSystemService(NotificationManager.class).createNotificationChannel(new NotificationChannel("assist-capture","远程协助",NotificationManager.IMPORTANCE_LOW));
            n=new Notification.Builder(this,"assist-capture");
        } else n=new Notification.Builder(this);
        startForeground(9042,n.setSmallIcon(android.R.drawable.ic_menu_view).setContentTitle("言易正在共享屏幕").setOngoing(true).build());
        session=intent==null?-1:intent.getIntExtra("session",-1);
        if(!AttendedInput.waiting(session)){stopSelf();return START_NOT_STICKY;}
        try {
            projection=getSystemService(MediaProjectionManager.class).getMediaProjection(Activity.RESULT_OK,intent.getParcelableExtra("grant"));
            projection.registerCallback(stopped,ui);
            if(AttendedInput.startLegacy(session))resize.run();else stopSelf();
        } catch(RuntimeException error){stopSelf();}
        return START_NOT_STICKY;
    }
    private void configure() {
        DisplayMetrics m=new DisplayMetrics();
        getSystemService(WindowManager.class).getDefaultDisplay().getRealMetrics(m);
        double scale=Math.min(1,960.0/Math.max(m.widthPixels,m.heightPixels));
        int w=Math.max(1,(int)(m.widthPixels*scale)),h=Math.max(1,(int)(m.heightPixels*scale));
        if(w==width && h==height)return;
        ImageReader next=ImageReader.newInstance(w,h,PixelFormat.RGBA_8888,2);
        if(display==null)display=projection.createVirtualDisplay("言易协助",w,h,m.densityDpi,DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,next.getSurface(),null,ui);
        else {display.resize(w,h,m.densityDpi);display.setSurface(next.getSurface());}
        if(reader!=null)reader.close();
        reader=next;width=w;height=h;
        next.setOnImageAvailableListener(r -> {
            if(r!=reader)return;
            try(Image img=r.acquireLatestImage()) {
                if(img==null || SystemClock.elapsedRealtime()-lastFrame<300)return;
                lastFrame=SystemClock.elapsedRealtime();
                Image.Plane p=img.getPlanes()[0];
                int stride=p.getRowStride();
                ByteBuffer src=p.getBuffer();
                ByteBuffer packed=ByteBuffer.allocate(w*h*4);
                for(int y=0;y<h;y++){
                    src.limit(src.capacity());src.position(y*stride);src.limit(y*stride+w*4);packed.put(src);
                }
                packed.flip();
                Bitmap b=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888);
                b.copyPixelsFromBuffer(packed);
                ByteArrayOutputStream out=new ByteArrayOutputStream();
                b.compress(Bitmap.CompressFormat.JPEG,65,out);b.recycle();
                AttendedInput.legacyFrame(session,Base64.encodeToString(out.toByteArray(),Base64.NO_WRAP));
            } catch(RuntimeException error){stopSelf();}
        },ui);
    }
    @Override public void onDestroy(){
        ui.removeCallbacks(resize);
        if(display!=null)display.release();
        if(reader!=null){reader.close();reader=null;}
        if(projection!=null){projection.unregisterCallback(stopped);projection.stop();projection=null;}
        AttendedInput.legacyStopped(session);
        super.onDestroy();
    }
}
