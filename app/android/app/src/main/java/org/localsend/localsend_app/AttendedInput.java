package org.localsend.localsend_app;

import android.accessibilityservice.AccessibilityService;
import android.accessibilityservice.GestureDescription;
import android.app.KeyguardManager;
import android.content.Context;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.Path;
import android.graphics.PixelFormat;
import android.graphics.Rect;
import android.hardware.HardwareBuffer;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.util.Base64;
import android.util.DisplayMetrics;
import android.view.Gravity;
import android.view.WindowManager;
import android.view.accessibility.AccessibilityEvent;
import android.widget.Button;
import java.io.ByteArrayOutputStream;

public final class AttendedInput extends AccessibilityService {
    private static volatile AttendedInput service;
    private final Handler ui = new Handler(Looper.getMainLooper());
    private volatile boolean active, screen, capturing;
    private volatile String frame = "";
    private volatile long heartbeat;
    private volatile int generation;
    private volatile boolean pendingCapture;
    static boolean waiting(int id) {return service!=null && service.pendingCapture && service.generation==id;}
    static void captureDenied(int id) {if(waiting(id))service.end();}
    static boolean startLegacy(int id) {
        if(!waiting(id))return false;
        service.pendingCapture=false;
        service.activate(true);
        return service.active;
    }
    static void legacyStopped(int id) {if(service!=null && service.generation==id)service.end();}
    static void legacyFrame(int id,String data) {if(service!=null && service.active && service.generation==id)service.frame=data;}
    private Button stop;
    private final Runnable watchdog = new Runnable() {
        public void run() {
            if (!active) return;
            if (locked() || SystemClock.elapsedRealtime() - heartbeat > 10000) end();
            else ui.postDelayed(this, 1000);
        }
    };
    private boolean locked() {return getSystemService(KeyguardManager.class).isKeyguardLocked();}
    @Override protected void onServiceConnected() {service=this;}
    @Override public void onInterrupt() {end();}
    @Override public void onDestroy() {end();service=null;super.onDestroy();}
    @Override public void onAccessibilityEvent(AccessibilityEvent event) {}

    public static String command(String value) {
        AttendedInput s=service;
        if (s==null) return "disabled";
        if (value.equals("status")) return s.active ? "active" : s.pendingCapture ? "awaitingConsent" : "ready";
        if (value.equals("end")) {s.active=false;s.ui.post(s::end);return "ok";}
        if (value.equals("screen") || value.equals("blind")) {
            s.ui.post(()->s.begin(value.equals("screen")));return "ok";
        }
        if (!s.active || s.locked()) return "ended";
        s.heartbeat=SystemClock.elapsedRealtime();
        if (value.equals("ping")) return "ok";
        if (value.equals("frame") && s.screen) {
            String result=s.frame;s.frame="";
            s.ui.post(()->{if(s.active && s.screen && !s.capturing && Build.VERSION.SDK_INT>=30)s.capture();});
            return result;
        }
        if(value.startsWith("gesture ")) {
            String[] words=value.split(" ");
            if(words.length!=5) return "invalid";
            int[] v=new int[4];
            try {for(int i=0;i<4;i++){v[i]=Integer.parseInt(words[i+1]);if(v[i]<0 || v[i]>10000)return "invalid";}}
            catch(NumberFormatException e){return "invalid";}
            s.ui.post(()->s.gesture(v));return "ok";
        }
        return "invalid";
    }
    private void begin(boolean withScreen) {
        end();
        if(locked())return;
        if(withScreen && Build.VERSION.SDK_INT<30) {
            pendingCapture=true;
            try {startActivity(new Intent(this,LegacyProjection.Consent.class)
                .putExtra("session",generation).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));}
            catch(RuntimeException error){end();}
            return;
        }
        activate(withScreen);
    }
    private void activate(boolean withScreen) {
        if(locked())return;
        screen=withScreen; heartbeat=SystemClock.elapsedRealtime();
        WindowManager wm=(WindowManager)getSystemService(WINDOW_SERVICE);
        stop=new Button(this);stop.setText(withScreen?"结束屏幕协助":"结束仅操作协助");
        stop.setOnClickListener(v->end());
        WindowManager.LayoutParams lp=new WindowManager.LayoutParams(-2,-2,
            WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,PixelFormat.TRANSLUCENT);
        lp.gravity=Gravity.TOP|Gravity.END;
        try {wm.addView(stop,lp);active=true;ui.post(watchdog);} catch(RuntimeException ex){end();}
    }
    private void end() {
        active=false;screen=false;generation++;pendingCapture=false;capturing=false;frame="";
        if(Build.VERSION.SDK_INT<30)stopService(new Intent(this,LegacyProjection.class));
        ui.removeCallbacks(watchdog);
        if(stop!=null){try{((WindowManager)getSystemService(WINDOW_SERVICE)).removeView(stop);}catch(RuntimeException ignored){}stop=null;}
    }
    private void gesture(int[] v) {
        if(!active || locked())return;
        DisplayMetrics d=new DisplayMetrics();
        ((WindowManager)getSystemService(WINDOW_SERVICE)).getDefaultDisplay().getRealMetrics(d);
        float x=(d.widthPixels-1)*v[0]/10000f,y=(d.heightPixels-1)*v[1]/10000f;
        float xx=(d.widthPixels-1)*v[2]/10000f,yy=(d.heightPixels-1)*v[3]/10000f;
        Path path=new Path();path.moveTo(x,y);
        boolean tap=v[0]==v[2] && v[1]==v[3];
        if(!tap)path.lineTo(xx,yy);
        dispatchGesture(new GestureDescription.Builder().addStroke(new GestureDescription.StrokeDescription(path,0,tap?65:240)).build(),null,null);
    }
    @android.annotation.TargetApi(30)
    private void capture() {
        capturing=true;final int session=generation;
        takeScreenshot(android.view.Display.DEFAULT_DISPLAY,getMainExecutor(),new TakeScreenshotCallback(){
            public void onFailure(int error){if(session==generation)capturing=false;}
            public void onSuccess(ScreenshotResult shot){
                try(HardwareBuffer h=shot.getHardwareBuffer()) {
                    if(!active || !screen || generation!=session)return;
                    Bitmap hw=Bitmap.wrapHardwareBuffer(h,shot.getColorSpace());
                    if(hw==null)return;
                    Bitmap raw=hw.copy(Bitmap.Config.ARGB_8888,false);hw.recycle();
                    if(raw==null)return;
                    double k=Math.min(1,960.0/Math.max(raw.getWidth(),raw.getHeight()));
                    Bitmap small=Bitmap.createScaledBitmap(raw,Math.max(1,(int)(raw.getWidth()*k)),Math.max(1,(int)(raw.getHeight()*k)),true);
                    ByteArrayOutputStream out=new ByteArrayOutputStream();small.compress(Bitmap.CompressFormat.JPEG,65,out);
                    small.recycle();if(small!=raw)raw.recycle();
                    frame=Base64.encodeToString(out.toByteArray(),Base64.NO_WRAP);
                } finally {if(session==generation)capturing=false;}
            }
        });
    }
}
