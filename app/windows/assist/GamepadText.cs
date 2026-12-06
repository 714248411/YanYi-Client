using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Forms;

// The phone types a framed sequence of reserved HID chords on the current GKME
// connection. Only the start chord is reserved between transfers.
internal sealed class GamepadText : NativeWindow, IDisposable {
    [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr hwnd,int id,uint modifiers,uint key);
    [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr hwnd,int id);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);
    const uint Modifiers=0x4007; // no-repeat, Ctrl, Alt and Shift
    const int Start=40, End=41;
    readonly Timer timer=new Timer { Interval=35 };
    readonly Stopwatch idle=new Stopwatch();
    readonly List<int> digits=new List<int>();
    readonly List<int> registered=new List<int>();
    IntPtr destination;
    string pending;
    public bool Available { get; private set; }
    public GamepadText() {
        CreateHandle(new CreateParams { Caption="言易手柄输入法", Parent=new IntPtr(-3) });
        Available=RegisterHotKey(Handle,Start,Modifiers,0x78); // F9
        timer.Tick+=(s,e)=>Tick();
    }
    void Clear() {
        foreach(int id in registered) UnregisterHotKey(Handle,id);
        registered.Clear(); digits.Clear(); pending=null; destination=IntPtr.Zero;
        timer.Stop();
    }
    bool Reserve(int id,uint key) {
        if(!RegisterHotKey(Handle,id,Modifiers,key)) return false;
        registered.Add(id); return true;
    }
    void Begin() {
        Clear(); destination=GetForegroundWindow();
        if(destination==IntPtr.Zero) return;
        for(int i=0;i<16;i++) if(!Reserve(i+1,(uint)(65+i))) { Clear(); return; }
        if(!Reserve(End,0x79)) { Clear(); return; }
        idle.Restart(); timer.Start();
    }
    void Finish() {
        if(digits.Count<8 || digits.Count%2!=0) { Clear(); return; }
        var frame=new byte[digits.Count/2];
        for(int i=0;i<frame.Length;i++) frame[i]=(byte)(digits[2*i]*16+digits[2*i+1]);
        int length=frame[0];
        if(length==0 || length+3!=frame.Length) { Clear(); return; }
        int checksum=0xffff;
        for(int i=0;i<=length;i++) {
            checksum^=frame[i]<<8;
            for(int j=0;j<8;j++) checksum=(checksum&0x8000)!=0 ? ((checksum<<1)^0x1021)&65535 : (checksum<<1)&65535;
        }
        if(checksum!=frame[length+1]*256+frame[length+2]) { Clear(); return; }
        try { pending=new UTF8Encoding(false,true).GetString(frame,1,length); }
        catch(DecoderFallbackException) { Clear(); }
    }
    protected override void WndProc(ref Message message) {
        if(message.Msg!=0x312) { base.WndProc(ref message); return; }
        int id=message.WParam.ToInt32();
        if(id==Start) { Begin(); return; }
        if(destination==IntPtr.Zero || GetForegroundWindow()!=destination || pending!=null) { Clear(); return; }
        idle.Restart();
        if(id==End) Finish();
        else if(id>=1 && id<=16 && digits.Count<516) digits.Add(id-1);
        else Clear();
    }
    void Tick() {
        if(GetForegroundWindow()!=destination || idle.ElapsedMilliseconds>1800) { Clear(); return; }
        if(pending==null || GetAsyncKeyState(16)<0 || GetAsyncKeyState(17)<0 || GetAsyncKeyState(18)<0) return;
        var text=pending; var target=destination; Clear();
        if(GetForegroundWindow()==target) YanYiText.Type(text);
    }
    public void Dispose() {
        Clear(); timer.Dispose();
        if(Available) UnregisterHotKey(Handle,Start);
        DestroyHandle();
    }
}
