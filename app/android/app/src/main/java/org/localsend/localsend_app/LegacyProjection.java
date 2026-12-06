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

/** Consented, demand-driven capture on Android 7+. Encoding never runs on the input/UI thread. */
public final class LegacyProjection extends Service {
    public static final class Consent extends Activity {
        private int session() { return getIntent().getIntExtra("session",-1); }
        @Override public void onCreate(Bundle state) {
            super.onCreate(state);
            if (!AttendedInput.waiting(session())) { finish(); return; }
            if (state==null) {
                MediaProjectionManager manager=getSystemService(MediaProjectionManager.class);
                // Gesture coordinates refer to the whole display, never a single app window.
                Intent intent=Build.VERSION.SDK_INT>=34
                    ? manager.createScreenCaptureIntent(MediaProjectionConfig.createConfigForDefaultDisplay())
                    : manager.createScreenCaptureIntent();
                startActivityForResult(intent,1);
            }
        }
        @Override protected void onActivityResult(int request,int result,Intent data) {
            super.onActivityResult(request,result,data);
            if (request==1 && AttendedInput.waiting(session())) {
                if (result==RESULT_OK && data!=null) {
                    Intent start=new Intent(this,LegacyProjection.class).putExtra("grant",data).putExtra("session",session());
                    try {if (Build.VERSION.SDK_INT>=26) startForegroundService(start); else startService(start);}
                    catch(RuntimeException error) {AttendedInput.captureDenied(session());}
                } else AttendedInput.captureDenied(session());
            }
            finish();
        }
    }

    private static volatile LegacyProjection current;
    private volatile boolean closed;
    private volatile int fps=30,edge=960,quality=62;
    private MediaProjection projection;
    private VirtualDisplay display;
    private ImageReader reader;
    private Bitmap bitmap;
    private ByteBuffer packed;
    private final ByteArrayOutputStream encoded=new ByteArrayOutputStream(128*1024);
    private int session=-1,width,height;
    private long lastFrame;
    private boolean requested;
    private HandlerThread captureThread;
    private Handler capture;
    private final Handler ui=new Handler(Looper.getMainLooper());

    static boolean configurePreview(String command) {
        LegacyProjection s=current;
        if(s==null || s.closed)return false;
        try {
            String[] p=command.split(" ");
            if(p.length!=4)return false;
            int f=Integer.parseInt(p[1]),e=Integer.parseInt(p[2]),q=Integer.parseInt(p[3]);
            if(f<1 || f>240 || e<480 || e>1280 || q<35 || q>80)return false;
            s.fps=f;s.edge=e;s.quality=q;return true;
        } catch(NumberFormatException error) {return false;}
    }
    static void requestFrame() {
        LegacyProjection s=current;
        if(s!=null && !s.closed)s.capture.post(()->{
            if(s.closed)return;
            s.requested=true;
            s.capture.removeCallbacks(s.drain);
            s.drain.run();
        });
    }
    private final MediaProjection.Callback stopped=new MediaProjection.Callback() {
        @Override public void onStop() {stopSelf();}
    };
    private final Runnable resize=new Runnable() {
        public void run() {
            if(closed || projection==null)return;
            try {configure();capture.postDelayed(this,500);}catch(RuntimeException error){stopSelf();}
        }
    };
    private final Runnable drain=new Runnable() {
        public void run() {
            if(closed || !requested || reader==null)return;
            long delay=1000/fps-(SystemClock.elapsedRealtime()-lastFrame);
            if(delay>0){capture.removeCallbacks(this);capture.postDelayed(this,delay);return;}
            try(Image img=reader.acquireLatestImage()) {
                if(img==null)return;
                requested=false;lastFrame=SystemClock.elapsedRealtime();
                Image.Plane p=img.getPlanes()[0];
                ByteBuffer src=p.getBuffer();
                int stride=p.getRowStride();
                if(p.getPixelStride()!=4)return;
                packed.clear();
                for(int y=0;y<height;y++){
                    src.limit(src.capacity());src.position(y*stride);src.limit(y*stride+width*4);packed.put(src);
                }
                packed.flip();bitmap.copyPixelsFromBuffer(packed);encoded.reset();
                bitmap.compress(Bitmap.CompressFormat.JPEG,quality,encoded);
                if(!closed)AttendedInput.legacyFrame(session,Base64.encodeToString(encoded.toByteArray(),Base64.NO_WRAP));
            } catch(RuntimeException error){stopSelf();}
        }
    };
    @Override public IBinder onBind(Intent intent){return null;}
    @Override public int onStartCommand(Intent intent,int flags,int id) {
        if(projection!=null)return START_NOT_STICKY;
        session=intent==null?-1:intent.getIntExtra("session",-1);
        if(!AttendedInput.waiting(session)){stopSelf();return START_NOT_STICKY;}
        try {
            Notification.Builder n;
            if(Build.VERSION.SDK_INT>=26) {
                getSystemService(NotificationManager.class).createNotificationChannel(new NotificationChannel("assist-capture","远程协助",NotificationManager.IMPORTANCE_LOW));
                n=new Notification.Builder(this,"assist-capture");
            } else n=new Notification.Builder(this);
            startForeground(9042,n.setSmallIcon(android.R.drawable.ic_menu_view).setContentTitle("言易正在共享屏幕").setOngoing(true).build());
            projection=getSystemService(MediaProjectionManager.class).getMediaProjection(Activity.RESULT_OK,intent.getParcelableExtra("grant"));
            projection.registerCallback(stopped,ui);
            captureThread=new HandlerThread("YanYi-capture",android.os.Process.THREAD_PRIORITY_BACKGROUND);
            captureThread.start();capture=new Handler(captureThread.getLooper());current=this;
            if(AttendedInput.startLegacy(session))capture.post(resize);else stopSelf();
        } catch(RuntimeException error){stopSelf();}
        return START_NOT_STICKY;
    }
    private void configure() {
        DisplayMetrics m=new DisplayMetrics();
        getSystemService(WindowManager.class).getDefaultDisplay().getRealMetrics(m);
        double scale=Math.min(1,edge/(double)Math.max(m.widthPixels,m.heightPixels));
        int w=Math.max(1,(int)(m.widthPixels*scale)),h=Math.max(1,(int)(m.heightPixels*scale));
        if(w==width && h==height)return;
        ImageReader next=ImageReader.newInstance(w,h,PixelFormat.RGBA_8888,2);
        if(display==null)display=projection.createVirtualDisplay("言易协助",w,h,m.densityDpi,DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,next.getSurface(),null,capture);
        else {display.resize(w,h,m.densityDpi);display.setSurface(next.getSurface());}
        if(reader!=null)reader.close();
        if(bitmap!=null)bitmap.recycle();
        reader=next;width=w;height=h;
        packed=ByteBuffer.allocate(w*h*4);bitmap=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888);
        next.setOnImageAvailableListener(r->{if(r==reader)drain.run();},capture);
    }
    @Override public void onDestroy(){
        closed=true;
        if(current==this)current=null;
        // Release on the same worker as acquisition, never while an image is being encoded.
        if(capture!=null) {
            capture.removeCallbacksAndMessages(null);
            capture.post(()->{
                if(display!=null){display.release();display=null;}
                if(reader!=null){reader.close();reader=null;}
                if(bitmap!=null){bitmap.recycle();bitmap=null;}
                if(projection!=null){projection.unregisterCallback(stopped);projection.stop();projection=null;}
                captureThread.quitSafely();
            });
        } else if(projection!=null) {projection.unregisterCallback(stopped);projection.stop();projection=null;}
        AttendedInput.legacyStopped(session);
        super.onDestroy();
    }
}
