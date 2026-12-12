using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.ComponentModel;
using System.Threading;
using System.Windows.Forms;

internal static class Launcher
{
    // Own only this launcher's process tree, never unrelated FFmpeg sessions.
    private sealed class CaptureJob : IDisposable
    {
        [StructLayout(LayoutKind.Sequential)]
        private struct BasicLimits {
            public long ProcessTime, JobTime;
            public uint Flags;
            public UIntPtr MinimumWorkingSet, MaximumWorkingSet;
            public uint ActiveProcessLimit;
            public UIntPtr Affinity;
            public uint PriorityClass, SchedulingClass;
        }
        [StructLayout(LayoutKind.Sequential)]
        private struct IoCounters { public ulong Read, Write, Other, ReadBytes, WriteBytes, OtherBytes; }
        [StructLayout(LayoutKind.Sequential)]
        private struct ExtendedLimits {
            public BasicLimits Basic;
            public IoCounters Io;
            public UIntPtr ProcessMemoryLimit, JobMemoryLimit, PeakProcessMemory, PeakJobMemory;
        }
        [DllImport("kernel32.dll", SetLastError=true)]
        private static extern IntPtr CreateJobObject(IntPtr attributes, string name);
        [DllImport("kernel32.dll", SetLastError=true)]
        private static extern bool SetInformationJobObject(IntPtr job, int infoClass, ref ExtendedLimits limits, uint size);
        [DllImport("kernel32.dll", SetLastError=true)]
        private static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
        [DllImport("kernel32.dll")]
        private static extern bool CloseHandle(IntPtr handle);
        private IntPtr handle;
        public CaptureJob() {
            handle = CreateJobObject(IntPtr.Zero, null);
            if (handle == IntPtr.Zero) throw new Win32Exception();
            var limits = new ExtendedLimits();
            limits.Basic.Flags = 0x2000; // JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
            if (!SetInformationJobObject(handle, 9, ref limits, (uint)Marshal.SizeOf(typeof(ExtendedLimits)))) {
                var error = new Win32Exception(); Dispose(); throw error;
            }
        }
        public void Attach(Process process) {
            if (!AssignProcessToJobObject(handle, process.Handle)) throw new Win32Exception();
        }
        public void Dispose() {
            if (handle != IntPtr.Zero) { CloseHandle(handle); handle = IntPtr.Zero; }
        }
    }
    // Tester builds never ship FFmpeg, and must not use leftover bundled files.
    private static bool HasTools(string directory) {
        if (String.IsNullOrWhiteSpace(directory) || !Path.IsPathRooted(directory)) return false;
        try {
            return File.Exists(Path.Combine(directory, "ffmpeg.exe")) &&
                   File.Exists(Path.Combine(directory, "ffprobe.exe"));
        } catch (ArgumentException) { return false; }
    }
    private static string FindExternalTools(bool smoke) {
        // The installer records a validated path, including its own downloaded
        // dependency directory. No system PATH change or sign-out is required.
        if (!smoke) {
            string state = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "GoopClip");
            string location = Path.Combine(state, "ffmpeg-location.txt");
            try {
                if (File.Exists(location)) {
                    string selected = File.ReadAllText(location).Trim();
                    if (HasTools(selected)) return selected;
                }
            } catch (IOException) { } catch (UnauthorizedAccessException) { }
        }
        string path = Environment.GetEnvironmentVariable("PATH") ?? "";
        foreach (string entry in path.Split(';')) {
            string directory = Environment.ExpandEnvironmentVariables(entry.Trim().Trim('"'));
            if (HasTools(directory)) return directory;
        }
        throw new FileNotFoundException("Compatible FFmpeg not found. Run the GoopClip tester installer again to repair the dependency.");
    }
    [STAThread]
    private static int Main(string[] args)
    {
        bool smoke = args.Length == 1 && args[0] == "--smoke-test";
        bool startup = args.Length == 1 && args[0] == "--startup";
        using (var show = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\GoopClip.ShowWindow"))
        using (var mutex = new Mutex(false, @"Local\GoopClip.Desktop"))
        {
            bool acquired = false;
            try
            {
                try { acquired = mutex.WaitOne(0); }
                catch (AbandonedMutexException) { acquired = true; }
                if (!acquired) {
                    if (smoke) return 1;
                    if (!startup) show.Set(); // Restore existing window instead of starting a second capture.
                    return 0;
                }
                string root = AppDomain.CurrentDomain.BaseDirectory;
                string ui = Path.Combine(root, "desktop", "GoopClip.ps1");
                #if EXTERNAL_FFMPEG
                string tools = FindExternalTools(smoke);
#else
                string tools = Path.Combine(root, "tools");
#endif
                foreach (string path in new[] { ui, Path.Combine(root, "engine", "goopclip.exe"),
                        Path.Combine(tools, "ffmpeg.exe"), Path.Combine(tools, "ffprobe.exe") })
                    if (!File.Exists(path)) throw new FileNotFoundException("Missing application component: " + path);
                string state = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "GoopClip");
                bool preview = File.Exists(Path.Combine(root, "GOOPCLIP-DEV.txt"));
                if (preview) state = Path.Combine(Path.GetDirectoryName(state), "GoopClip-Dev");
                Directory.CreateDirectory(state);
                string logPath = Path.Combine(state, "launcher.log");
                if (startup) {
                    try { File.WriteAllText(Path.Combine(state, "startup-timing.log"), DateTimeOffset.Now.ToString("o") + " Windows startup launcher invoked" + Environment.NewLine, System.Text.Encoding.UTF8); } catch { }
                }
                string updateRequest = Path.Combine(state, "update-request-" + Guid.NewGuid().ToString("N") + ".txt");
                var info = new ProcessStartInfo {
                    FileName = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), @"System32\WindowsPowerShell\v1.0\powershell.exe"),
                    Arguments = "-NoProfile -STA -ExecutionPolicy Bypass -File \"" + ui + "\"" + (smoke ? " -SmokeTest" : startup ? " -StartInTray" : ""),
                    WorkingDirectory = root, UseShellExecute = false, CreateNoWindow = true,
                    RedirectStandardOutput = true, RedirectStandardError = true
                };
                // The smoke test intentionally does not inherit developer-tool PATH entries.
                // A missing bundled dependency must fail on the build machine too.
                string windows = Environment.GetFolderPath(Environment.SpecialFolder.Windows);
                info.EnvironmentVariables["PATH"] = smoke
                    ? tools + ";" + Path.Combine(windows, "System32") + ";" + windows
                    : tools + ";" + Environment.GetEnvironmentVariable("PATH");
                #if EXTERNAL_FFMPEG
                info.EnvironmentVariables["GOOPCLIP_EXTERNAL_FFMPEG"] = "1";
#else
                info.EnvironmentVariables.Remove("GOOPCLIP_EXTERNAL_FFMPEG");
#endif
                if (!smoke && !preview) info.EnvironmentVariables["GOOPCLIP_UPDATE_REQUEST"] = updateRequest;
                else info.EnvironmentVariables.Remove("GOOPCLIP_UPDATE_REQUEST");
                using (var job = new CaptureJob())
                using (var log = new StreamWriter(logPath, false))
                using (var process = new Process { StartInfo = info })
                {
                    object sync = new object();
                    log.AutoFlush = true;
                    process.OutputDataReceived += (sender, e) => { if (e.Data != null) lock (sync) log.WriteLine(e.Data); };
                    process.ErrorDataReceived += (sender, e) => { if (e.Data != null) lock (sync) log.WriteLine(e.Data); };
                    process.Start();
                    try { job.Attach(process); } catch { if (!process.HasExited) process.Kill(); throw; }
                    process.BeginOutputReadLine();
                    process.BeginErrorReadLine();
                    while (!process.WaitForExit(1000)) { }
                    job.Dispose(); // Release any descendants holding redirected pipes open.
                    process.WaitForExit();
                    if (process.ExitCode != 0 && !smoke && !startup)
                        MessageBox.Show("GoopClip could not start or exited unexpectedly. See " + logPath, "GoopClip");
                    if (!smoke && process.ExitCode == 0 && File.Exists(updateRequest)) {
                        try {
                            string[] request = File.ReadAllLines(updateRequest);
                            if (request.Length != 2 ||
                                !System.Text.RegularExpressions.Regex.IsMatch(request[0], @"^GoopClip-(Tester-)?Setup-\d+\.\d+\.\d+(?:-(?:beta|rc)\.\d{1,6})?\.exe$") ||
                                !System.Text.RegularExpressions.Regex.IsMatch(request[1], @"^[a-fA-F0-9]{64}$"))
                                throw new InvalidDataException("Invalid update request.");
#if EXTERNAL_FFMPEG
                            if (!request[0].StartsWith("GoopClip-Tester-Setup-", StringComparison.Ordinal)) throw new InvalidDataException("Wrong installer flavor.");
#else
                            if (!request[0].StartsWith("GoopClip-Setup-", StringComparison.Ordinal)) throw new InvalidDataException("Wrong installer flavor.");
#endif
                            string installer = Path.Combine(state, "updates", request[0]);
                            string digest;
                            using (var sha = System.Security.Cryptography.SHA256.Create())
                            using (var file = File.OpenRead(installer))
                                digest = BitConverter.ToString(sha.ComputeHash(file)).Replace("-", "");
                            if (!String.Equals(digest, request[1], StringComparison.OrdinalIgnoreCase))
                                throw new InvalidDataException("Update checksum changed; installer not launched.");
                            File.Delete(updateRequest);
                            // The UI and capture job have exited. Release the app mutex before Setup checks it.
                            mutex.ReleaseMutex(); acquired = false;
                            Process.Start(new ProcessStartInfo { FileName = installer, Arguments = "/SILENT /SUPPRESSMSGBOXES /NORESTART /GOOPUPDATE=1", UseShellExecute = true });
                        } catch (Exception e) {
                            MessageBox.Show("GoopClip update could not start: " + e.Message, "GoopClip");
                        }
                    }
                    return process.ExitCode;
                }
            }
            catch (Exception e) {
                if (!smoke && !startup) MessageBox.Show(e.Message, "GoopClip");
                if (startup) {
                    try { File.AppendAllText(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "GoopClip", "launcher.log"), e.ToString() + Environment.NewLine); } catch { }
                }
                return 1;
            }
            finally { if (acquired) mutex.ReleaseMutex(); }
        }
    }
}
