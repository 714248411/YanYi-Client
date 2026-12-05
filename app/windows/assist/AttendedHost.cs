using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;
using System.Collections.Generic;

// Private stdin/stdout transport owned by the running Flutter session. No network listener.
class AttendedHost {
    [DllImport("user32.dll")] static extern void keybd_event(byte key,byte scan,uint flags,UIntPtr extra);
    static readonly HashSet<int> heldKeys=new HashSet<int>();
    static readonly HashSet<int> heldMouse=new HashSet<int>();
    static int VirtualKey(int hid) {
        if(hid>=4 && hid<=29)return 65+hid-4;
        if(hid>=30 && hid<=38)return 49+hid-30;
        if(hid>=58 && hid<=69)return 112+hid-58;
        int[] common={48,13,27,8,9,32,189,187,219,221,220,220,186,222,192,188,190,191,20};
        if(hid>=39 && hid<=57)return common[hid-39];
        int[] nav={44,145,19,45,36,33,46,35,34,39,37,40,38};
        if(hid>=70 && hid<=82)return nav[hid-70];
        int[] modifiers={162,160,164,91,163,161,165,92};
        return hid>=224 && hid<=231 ? modifiers[hid-224] : 0;
    }
    static void Key(int hid,bool down) {
        int vk=VirtualKey(hid);
        if(vk==0 || !(down?heldKeys.Add(hid):heldKeys.Remove(hid)))return;
        uint extended=(hid>=73 && hid<=82)||hid==228||hid==230?1u:0u;
        keybd_event((byte)vk,0,extended|(down?0u:2u),UIntPtr.Zero);
    }
    static void Mouse(int bit,bool down) {
        if(bit<0 || bit>4 || !(down?heldMouse.Add(bit):heldMouse.Remove(bit)))return;
        uint[] flags=down?new uint[]{2,8,32,128,128}:new uint[]{4,16,64,256,256};
        mouse_event(flags[bit],0,0,bit>=3?(uint)(bit-2):0,UIntPtr.Zero);
    }
    static void ReleaseInput() {
        foreach(int hid in new List<int>(heldKeys))Key(hid,false);
        foreach(int bit in new List<int>(heldMouse))Mouse(bit,false);
    }
    static bool DispatchInput(string line) {
        lock(heldKeys){return active && HandleInput(line);}
    }
    static bool HandleInput(string line) {
        if(line=="release-input"){ReleaseInput();return true;}
        string[] p=line.Split(' ');
        if(p.Length==3 && (p[0]=="key" || p[0]=="mb")){
            int code;if(!Int32.TryParse(p[1],out code)||(p[2]!="1" && p[2]!="0"))return false;
            if(p[0]=="key")Key(code,p[2]=="1");else Mouse(code,p[2]=="1");
            return true;
        }
        if(p.Length!=5 || p[0]!="move")return false;
        int[] a=new int[4];for(int i=0;i<4;i++)if(!Int32.TryParse(p[i+1],out a[i])||Math.Abs(a[i])>2000)return false;
        if(a[0]!=0||a[1]!=0)mouse_event(1,(uint)a[0],(uint)a[1],0,UIntPtr.Zero);
        if(a[2]!=0)mouse_event(2048,0,0,(uint)(120*a[2]),UIntPtr.Zero);
        if(a[3]!=0)mouse_event(4096,0,0,(uint)(120*a[3]),UIntPtr.Zero);
        return true;
    }
    [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] static extern void mouse_event(uint flags, uint dx, uint dy, uint data, UIntPtr extra);
    [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);
    static volatile bool active;
    static bool visible;
    static long heartbeat;
    static Point Pixel(Rectangle bounds, string x, string y) {
        int a = Int32.Parse(x), b = Int32.Parse(y);
        if (a < 0 || a > 10000 || b < 0 || b > 10000) throw new ArgumentException();
        return new Point(bounds.Left + (int)((bounds.Width - 1) * a / 10000L),
                         bounds.Top + (int)((bounds.Height - 1) * b / 10000L));
    }
    static string Frame(Rectangle bounds) {
        using (Bitmap raw = new Bitmap(bounds.Width,bounds.Height))
        using (Graphics g = Graphics.FromImage(raw)) {
            g.CopyFromScreen(bounds.Location,Point.Empty,bounds.Size);
            double scale = Math.Min(1,960.0/Math.Max(raw.Width,raw.Height));
            using (Bitmap small = new Bitmap(raw,new Size(Math.Max(1,(int)(raw.Width*scale)),Math.Max(1,(int)(raw.Height*scale)))))
            using (MemoryStream bytes = new MemoryStream()) {
                small.Save(bytes,ImageFormat.Jpeg);
                return Convert.ToBase64String(bytes.ToArray());
            }
        }
    }
    static void Listen(Form banner) {
        try {
            Console.WriteLine("ready"); Console.Out.Flush();
            string line;
            while(active && (line=Console.ReadLine())!=null) {
                Interlocked.Exchange(ref heartbeat, DateTime.UtcNow.Ticks);
                Rectangle bounds=Screen.PrimaryScreen.Bounds;
                string reply="ok";
                if(line=="frame" && visible) reply=Frame(bounds);
                else if(line=="ping" || DispatchInput(line)) { }
                else {
                    string[] p=line.Split(' ');
                    if(p.Length!=5 || p[0]!="gesture") break;
                    Point a=Pixel(bounds,p[1],p[2]), b=Pixel(bounds,p[3],p[4]);
                    if(!active || !SetCursorPos(a.X,a.Y)) break;
                    mouse_event(2,0,0,0,UIntPtr.Zero);
                    try {
                        if(a!=b) for(int i=1;i<=12 && active;i++) {
                            SetCursorPos(a.X+(b.X-a.X)*i/12,a.Y+(b.Y-a.Y)*i/12);
                            Thread.Sleep(16);
                        }
                    } finally { mouse_event(4,0,0,0,UIntPtr.Zero); }
                }
                if (!active) break;
                Console.WriteLine(reply); Console.Out.Flush();
            }
        } catch(Exception) { }
        finally { lock(heldKeys){active=false;ReleaseInput();} try { banner.BeginInvoke((Action)banner.Close); } catch(Exception) {} }
    }
    [STAThread] static void Main(string[] args) {
        if(args.Length!=1 || (args[0]!="screen" && args[0]!="blind")) return;
        visible=args[0]=="screen";
        SetProcessDPIAware();
        Application.EnableVisualStyles();
        using(Form banner=new Form()) using(Button stop=new Button()) using(System.Windows.Forms.Timer timer=new System.Windows.Forms.Timer()) {
            banner.Text="言易 · "+(visible?"正在共享屏幕与操作":"仅共享操作");
            banner.TopMost=true; banner.Size=new Size(300,90);
            banner.FormBorderStyle=FormBorderStyle.FixedToolWindow;
            banner.StartPosition=FormStartPosition.Manual; banner.Location=Screen.PrimaryScreen.WorkingArea.Location;
            stop.Text="结束远程协助（或按 F12）"; stop.Dock=DockStyle.Fill;
            stop.Click+=(s,e)=>banner.Close(); banner.Controls.Add(stop);
            banner.FormClosing+=(s,e)=>{lock(heldKeys){active=false;ReleaseInput();}};
            heartbeat=DateTime.UtcNow.Ticks;
            Microsoft.Win32.SystemEvents.SessionSwitch+=(s,e)=>{
                if(e.Reason==Microsoft.Win32.SessionSwitchReason.SessionLock && active) banner.BeginInvoke((Action)banner.Close);
            };
            timer.Interval=100; timer.Tick+=(s,e)=>{
                if(GetAsyncKeyState(0x7B)<0 || DateTime.UtcNow.Ticks-Interlocked.Read(ref heartbeat)>TimeSpan.FromSeconds(12).Ticks) banner.Close();
            };
            banner.Shown+=(s,e)=>{active=true;timer.Start();new Thread(()=>Listen(banner)){IsBackground=true}.Start();};
            Application.Run(banner);
        }
    }
}
