// Подставные Harness, Panel, Pixels и Video. Окон не открывают. Поведение задает STAND_CASE.
using System; using System.Collections.Generic; using System.Diagnostics; using System.IO; using System.Threading;
namespace System.Windows.Forms { public enum Line { Online } public class Power { public Line PowerLineStatus = Line.Online; } public static class SystemInformation { public static Power PowerStatus = new Power(); } }
namespace GlowrimTest {
    public class StoppedException : Exception { public StoppedException(string m) : base(m) { } }
    public class ObstructedException : Exception { public ObstructedException(string m) : base(m) { } }
    public class LostException : Exception { public LostException(string m) : base(m) { } }
    public class LaunchResult { public bool Started, Exited, TimedOut, WarningSeen; public int ExitCode, NativeError, Pid; }
    public class Strip { public bool Visible = true; public int Monitor, X, Width; }
    public class Overlay { public bool Visible = true; public int Shown = 4; public Strip[] Strips = new Strip[0]; }
    public class Monitor { public int Width = 1920, Height = 1080, WorkX, WorkWidth = 1920; }
    public class Usage { public int Gdi = 40, User = 29, Handles = 200; public double PrivateMb = 50; }
    public static class Harness {
        static readonly string Case = Environment.GetEnvironmentVariable("STAND_CASE") ?? "";
        static readonly string Programs = Environment.GetEnvironmentVariable("LOCALAPPDATA") + "/Programs/Glowrim";
        static string stop; static int percent = 101, mode = 3, model = 2, status0 = 2; static double frames; static Stopwatch clock = Stopwatch.StartNew();
        static bool alive;
        public static int FocusToGlowrim, FocusToOther; public static string ProgressFile, Profile;
        public static int WorkWidth = 1920, WorkHeight = 1080, WorkX, WorkY;
        public static bool Stopped { get { return stop != null; } } public static string StopReason { get { return stop; } }
        public static void RequestStop(string why) { if (stop != null) return; stop = why; File.AppendAllText(ProgressFile, DateTime.Now.ToString("HH:mm:ss.fff") + " СТЕНД-ESC\n"); }
        public static void Checkpoint() { if (stop != null) throw new StoppedException(stop); }
        static void EscAt(string name) { if (Case == "esc-" + name) RequestStop("Тест остановлен клавишей Esc"); }
        public static void Pause(int ms) { Checkpoint(); Thread.Sleep(Math.Min(ms, Case == "rate" ? ms : 5)); Checkpoint(); }
        public static void Dpi() { } public static string PowerSaver() { return "выключена"; }
        public static string[] Monitors() { return new string[] { "1920x1080, масштаб 100%" }; } public static Monitor[] Screens() { return new Monitor[] { new Monitor() }; }
        public static bool RemoteSession() { return false; } public static bool AnimationsOn() { return true; }
        public static void Open() { } public static void Close() { } public static void Begin() { } public static void WatchFocus(bool b) { }
        public static void Wait(double s, string h, string t) { Checkpoint(); EscAt("start"); Checkpoint(); } public static void Say(string h, string t) { Checkpoint(); File.AppendAllText(ProgressFile, h + "\n"); }
        public static string CloseRunning() { return null; } public static int Layers() { return 0; }
        public static string Arguments(string o) { return o; } public static void Store(string s) { }
        public static LaunchResult Launch(string exe, string args, int a, int b, bool keep) {
            Checkpoint();
            var r = new LaunchResult { Started = true, Exited = !keep };
            if (args == "--self-test" && Case == "blocked") { r.Started = false; r.Exited = false; r.NativeError = 4551; return r; }
            if (exe.EndsWith("Setup.exe") && Case.StartsWith("esc-setup")) {
                Directory.CreateDirectory(Programs); File.WriteAllText(Programs + "/Glowrim.exe", "stub");
                if (Case == "esc-setup") File.Copy(Environment.GetEnvironmentVariable("STAND_UNINSTALL"), Programs + "/unins000.exe", true);
                RequestStop("Тест остановлен клавишей Esc"); Checkpoint();
            }
            if (keep) alive = true;
            if (args == "--exit") alive = false;
            return r;
        }
        public static Overlay Find() { return new Overlay(); } public static string Geometry(int n) { return null; } public static void Require(int n) { }
        public static bool ProcessAlive() { return alive; } public static bool EnsureGone(int ms) { alive = false; return true; } public static bool Cleanup(int s) { return true; }
        public static bool Command(int c) { return true; } public static bool Command(int c, int v) { return true; } public static bool Freeze(bool b) { return true; }
        public static bool Configure(string s) { Checkpoint(); foreach (var p in s.Split(';')) if (p.StartsWith("mode=")) mode = int.Parse(p.Substring(5)); return true; }
        public static bool Battery(int p) { Tick(); if (Case == "saver") return true; percent = p; return true; }
        public static bool Mode(int m) { Checkpoint(); mode = m; if (m == 4) EscAt("mode"); return true; }
        public static bool Model(int m) { Checkpoint(); model = m; if (Case == "hang" && m == 3) Thread.Sleep(Timeout.Infinite); if (Case == "crash" && m == 3) { alive = false; throw new LostException("Glowrim не отвечает: C:\\Users\\Anton Testov\\AppData\\Glowrim.exe, ПК ANTON-PC, anton"); } return true; }
        // saver: программа не слушает подставное питание и живет в настоящем режиме экономии, как в отчете 26.12.
        static double Rate { get { return Case == "saver" || percent <= 100 ? 10 : 15; } }
        static void Tick() { frames += clock.Elapsed.TotalSeconds * Rate; clock.Restart(); }
        public static int Status(int n) { if (n == 1) { Tick(); return (int)frames; } if (n == 5) return model; if (n == 6 || n == 10) return mode; if (n == 12) return Case == "saver" || percent <= 100 ? 1 : 0; if (n == 9) return 1; if (n == 0) return status0; if (n == 4) return 120; if (n == 8) return 1; return 0; }
        public static Usage Measure() { return new Usage(); } public static void Ground(int c, bool g) { } public static void Clean(bool b) { } public static void Rest() { }
        public static int[] Grab() { return new int[4]; }
        public static int[][] Series(int h, int n, int d) { var f = new int[n][]; for (int i = 0; i < n; i++) { f[i] = new int[1]; if (Case == "rate" || Case == "saver") Thread.Sleep(d); } return f; }
        public static void Finish(string h, string t, string[] n, int s, out string a) { a = null; }
    }
    public static class Pixels { public static int CountDifferent(int[] a, int[] b, int c) { return 1; } }
    public static class Panel { public static bool Wait(bool b, int ms) { return false; } }
    public static class Video { public static double Seconds; }
}
