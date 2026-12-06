using System;
using System.Drawing;
using System.IO;
using System.Windows.Forms;
class RemoteInputProbe {
  class ProbeButton : Button {
    public string LogPath;
    protected override CreateParams CreateParams {
      get { var cp = base.CreateParams; cp.ClassStyle |= 0x0008; return cp; } // CS_DBLCLKS
    }
    protected override void WndProc(ref Message msg) {
      if (msg.Msg == 0x0203) { // WM_LBUTTONDBLCLK, classified by Windows
        File.AppendAllText(LogPath, "double\n");
        msg.Msg = 0x0201; // Also record the regular button down/up for this press.
      }
      base.WndProc(ref msg);
    }
  }
  [STAThread] static void Main(string[] args) {
    Application.EnableVisualStyles();
    var form=new Form{Text="YanYi remote input verification",StartPosition=FormStartPosition.Manual,Location=new Point(360,220),Size=new Size(600,420),KeyPreview=true,TopMost=true,BackColor=Color.DarkSlateGray};
    var button=new ProbeButton{LogPath=args[0],Text="Remote test target",Location=new Point(150,150),Size=new Size(260,90)};
    form.Controls.Add(button);
    button.Click+=(s,e)=>File.AppendAllText(args[0],"click\n");
    button.MouseDown+=(s,e)=>File.AppendAllText(args[0],"press:"+e.Button+"\n");
    button.MouseUp+=(s,e)=>{if(e.Button==MouseButtons.Right)File.AppendAllText(args[0],"right\n");};
    button.MouseWheel+=(s,e)=>File.AppendAllText(args[0],"wheel:"+e.Delta+"\n");
    form.KeyPress+=(s,e)=>{if(e.KeyChar>127)File.AppendAllText(args[0],"char:"+(int)e.KeyChar+"\n");};
    form.KeyDown+=(s,e)=>File.AppendAllText(args[0],"down:"+e.KeyCode+"\n");
    form.KeyUp+=(s,e)=>File.AppendAllText(args[0],"up:"+e.KeyCode+"\n");
    form.Shown+=(s,e)=>{
      form.Activate();button.Focus();
      Point at=button.PointToScreen(new Point(button.Width/2,button.Height/2));
      Rectangle bounds=Screen.PrimaryScreen.Bounds;
      File.WriteAllText(args[0]+".json","{\"x\":"+at.X+",\"y\":"+at.Y+",\"w\":"+bounds.Width+",\"h\":"+bounds.Height+"}");
    };
    Application.Run(form);
  }
}
