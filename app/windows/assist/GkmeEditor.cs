using System;
using System.IO;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

class GkmeEditor {
    static void Report(Exception error) {
        try {
            var folder=Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"logs");
            Directory.CreateDirectory(folder);
            File.AppendAllText(Path.Combine(folder,"gkme.log"),DateTime.Now.ToString("o")+Environment.NewLine+error+Environment.NewLine);
        } catch { }
    }
    [STAThread] static int Main(string[] args) {
        Uri url;
        if(args.Length!=1 || !Uri.TryCreate(args[0],UriKind.Absolute,out url) ||
           url.Scheme!="http" || url.Host!="127.0.0.1" || url.Port!=39276)return 2;
        Application.EnableVisualStyles();
        using(var form=new Form()) using(var web=new WebView2()) {
            form.Text="言易 · 远程协助与 GKME";form.Width=1050;form.Height=680;
            web.Dock=DockStyle.Fill;form.Controls.Add(web);
            var toolbar=new ToolStrip { GripStyle=ToolStripGripStyle.Hidden, Dock=DockStyle.Top };
            toolbar.Items.Add("返回言易",null,(s,e)=>form.Close());
            form.Controls.Add(toolbar);
            int result=0;
            form.Shown+=async (s,e)=>{
                try {
                    var profile=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"YanYiStandalone","GKME");
                    await web.EnsureCoreWebView2Async(await CoreWebView2Environment.CreateAsync(null,profile));
                    web.CoreWebView2.NewWindowRequested+=(o,a)=>a.Handled=true;
                    web.CoreWebView2.NavigationStarting+=(o,a)=>{if(a.Uri!=url.AbsoluteUri)a.Cancel=true;};
                    web.Source=url;
                } catch(Exception error) {
                    result=1;
                    Report(error);
                    web.Visible=false;
                    var message=new TextBox { Multiline=true, ReadOnly=true, Dock=DockStyle.Fill,
                        Text="GKME 界面启动失败，请返回言易后重试。"+Environment.NewLine+error.Message,
                        ScrollBars=ScrollBars.Vertical };
                    form.Controls.Add(message);message.BringToFront();toolbar.BringToFront();
                }
            };
            Application.Run(form);
            return result;
        }
    }
}
