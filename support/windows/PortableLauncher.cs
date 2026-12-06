using System;
using System.IO;
using System.IO.Compression;
using System.Diagnostics;
using System.Reflection;
using System.Threading;
using System.Windows.Forms;
[assembly: AssemblyVersion("BUILD_VERSION")]
[assembly: AssemblyFileVersion("BUILD_VERSION")]
class PortableLauncher {
    static string LongPath(string path) {
        if(path.StartsWith(@"\\?\",StringComparison.Ordinal))return path;
        return path.StartsWith(@"\\",StringComparison.Ordinal) ? @"\\?\UNC\"+path.Substring(2) : @"\\?\"+path;
    }
    [STAThread] static int Main(string[] args) {
        AppContext.SetSwitch("Switch.System.IO.UseLegacyPathHandling",false);
        AppContext.SetSwitch("Switch.System.IO.BlockLongPaths",false);
        try {
            string root=Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"YanYi","PAYLOAD_HASH");
            using(var mutex=new Mutex(false,"Local\\YanYiPortableExtract")) {
                bool held=false;
                try {
                    try {held=mutex.WaitOne(120000);} catch(AbandonedMutexException) {held=true;}
                    if(!held)throw new IOException("另一个言易正在准备启动，请稍后重试。");
                    if(!Directory.Exists(LongPath(root))) {
                        string temp=root+"-"+Guid.NewGuid().ToString("N");
                        Directory.CreateDirectory(LongPath(temp));
                        try {
                            using(var stream=Assembly.GetExecutingAssembly().GetManifestResourceStream("payload.zip"))
                            using(var zip=new ZipArchive(stream,ZipArchiveMode.Read)) {
                                foreach(var entry in zip.Entries) {
                                    string dest=Path.GetFullPath(Path.Combine(temp,entry.FullName));
                                    if(!dest.StartsWith(temp+Path.DirectorySeparatorChar,StringComparison.OrdinalIgnoreCase))throw new IOException("运行文件路径无效");
                                    Directory.CreateDirectory(LongPath(Path.GetDirectoryName(dest)));
                                    entry.ExtractToFile(LongPath(dest));
                                }
                            }
                            Directory.Move(LongPath(temp),LongPath(root));
                        } finally {if(Directory.Exists(LongPath(temp)))Directory.Delete(LongPath(temp),true);}
                    }
                } finally {if(held)mutex.ReleaseMutex();}
            }
            if(args.Length==1 && args[0]=="--verify-extraction")return 0;
            Process.Start(new ProcessStartInfo(Path.Combine(root,"localsend_app.exe")){WorkingDirectory=root,UseShellExecute=false});
            return 0;
        } catch(Exception e) {
            if(args.Length==1 && args[0]=="--verify-extraction")Console.Error.WriteLine(e);
            else MessageBox.Show(e.Message,"言易启动失败",MessageBoxButtons.OK,MessageBoxIcon.Error);
            return 1;
        }
    }
}
