using System;
using System.Drawing;
using System.IO;
using System.Windows.Forms;
class RemoteInputProbe {
  [STAThread] static void Main(string[] args) {
    Application.EnableVisualStyles();
    var form=new Form{Text="YanYi remote input verification",StartPosition=FormStartPosition.Manual,Location=new Point(360,220),Size=new Size(600,420),KeyPreview=true,BackColor=Color.DarkSlateGray};
    var button=new Button{Text="Remote test target",Location=new Point(150,150),Size=new Size(260,90)};
    form.Controls.Add(button);
    button.Click+=(s,e)=>File.AppendAllText(args[0],"click\n");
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
