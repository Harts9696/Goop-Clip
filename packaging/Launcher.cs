using System;
using System.Diagnostics;
using System.IO;
using System.Threading;
using System.Windows.Forms;

internal static class Launcher
{
    [STAThread]
    private static int Main(string[] args)
    {
        bool smoke = args.Length == 1 && args[0] == "--smoke-test";
        using (var mutex = new Mutex(false, @"Local\GoopClip.Desktop"))
        {
            bool acquired = false;
            try
            {
                try { acquired = mutex.WaitOne(0); }
                catch (AbandonedMutexException) { acquired = true; }
                if (!acquired) {
                    MessageBox.Show("GoopClip is already running. Check the system tray.", "GoopClip");
                    return 1;
                }
                string root = AppDomain.CurrentDomain.BaseDirectory;
                string ui = Path.Combine(root, "desktop", "GoopClip.ps1");
                string tools = Path.Combine(root, "tools");
                foreach (string path in new[] { ui, Path.Combine(root, "engine", "goopclip.exe"),
                        Path.Combine(tools, "ffmpeg.exe"), Path.Combine(tools, "ffprobe.exe") })
                    if (!File.Exists(path)) throw new FileNotFoundException("Missing application component: " + path);
                string state = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "GoopClip");
                Directory.CreateDirectory(state);
                string logPath = Path.Combine(state, "launcher.log");
                var info = new ProcessStartInfo {
                    FileName = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), @"System32\WindowsPowerShell\v1.0\powershell.exe"),
                    Arguments = "-NoProfile -STA -ExecutionPolicy Bypass -File \"" + ui + "\"" + (smoke ? " -SmokeTest" : ""),
                    WorkingDirectory = root, UseShellExecute = false, CreateNoWindow = true,
                    RedirectStandardOutput = true, RedirectStandardError = true
                };
                info.EnvironmentVariables["PATH"] = tools + ";" + Environment.GetEnvironmentVariable("PATH");
                using (var log = new StreamWriter(logPath, false))
                using (var process = new Process { StartInfo = info })
                {
                    object sync = new object();
                    log.AutoFlush = true;
                    process.OutputDataReceived += (sender, e) => { if (e.Data != null) lock (sync) log.WriteLine(e.Data); };
                    process.ErrorDataReceived += (sender, e) => { if (e.Data != null) lock (sync) log.WriteLine(e.Data); };
                    process.Start();
                    process.BeginOutputReadLine();
                    process.BeginErrorReadLine();
                    process.WaitForExit();
                    if (process.ExitCode != 0 && !smoke)
                        MessageBox.Show("GoopClip could not start or exited unexpectedly. See " + logPath, "GoopClip");
                    return process.ExitCode;
                }
            }
            catch (Exception e) {
                if (!smoke) MessageBox.Show(e.Message, "GoopClip");
                return 1;
            }
            finally { if (acquired) mutex.ReleaseMutex(); }
        }
    }
}
