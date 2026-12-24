// Замена Harness.cs для проверки Test.ps1 без Windows. Сценарий задает GLOWRIM_FAKE.
// Кадры ветки берутся из файла GLOWRIM_FRAMES (BGRA с умноженной альфой, 512x224).
using System;
using System.Collections.Generic;
using System.IO;

namespace GlowrimTest
{
    public class StoppedException : Exception { public StoppedException(string m) : base(m) { } }
    public class ObstructedException : Exception { public ObstructedException(string m) : base(m) { } }
    public class LostException : Exception { public LostException(string m) : base(m) { } }
    public class LaunchResult { public bool Started, TimedOut, Exited, WarningSeen; public int Pid, ExitCode, NativeError; }
    public class OverlayInfo { public IntPtr Handle, Owner; public int X, Y, Width, Height, WorkX, WorkY, Style, Dpi; public bool Visible, AbovePad, InAltTab; }
    public class ClickResult { public string Kind; public int Planned, Sent, Received, OnBranch, OnBulb, OnClear; public string FirstMiss; }
    public class Usage { public double CpuSeconds, WorkingSetMb, PrivateMb, SystemBusy, SystemTotal; public int Gdi, User; public DateTime At; }

    public static class Harness
    {
        static string mode = Environment.GetEnvironmentVariable("GLOWRIM_FAKE") ?? "ok";
        static byte[] raw = File.ReadAllBytes(Environment.GetEnvironmentVariable("GLOWRIM_FRAMES"));
        static int state = 0, ground = -1, frames = 100, shot = 0, clicks = 0; static bool grid, running;
        static DateTime clock = DateTime.UtcNow; static double cpu = 1, total = 100;
        public static int FocusToGlowrim, FocusToOther, UserMoves, Pauses;
        public static string ProgressFile; public static bool Stopped; public static string StopReason;
        public static List<string> Trace = new List<string>();
        static bool Is(string s) { return mode == s; }
        public static void Dpi() { } public static void Open() { } public static void Begin() { } public static void Close() { File.WriteAllLines(ProgressFile + ".trace", Trace); }
        public static void EscStops(bool b) { } public static void WatchFocus(bool b) { } public static void MoveAside(bool b) { }
        public static string[] Monitors() { return Is("nodesktop") ? new string[0] : new[] { "1920x1080, масштаб 100%, основной, положение 0;0" }; }
        public static bool RemoteSession() { return false; } public static bool AlreadyRunning() { return Is("running"); }
        public static string Ask(string head, string text, string[] names, bool withNote, int seconds, out string note)
        {
            note = withNote ? "Путь C:\\Users\\Ivan Petrov\\x.txt <b>" : "";
            if (Is("cancel")) return "Отменить"; if (Is("noconsent")) return null;
            if (names[0] == "Начать") return names[0];
            if (Is("userexit") && head.StartsWith("3")) running = false;
            if (Is("silent")) return null;
            return head.Contains("Alt+Tab") ? "Нет" : "Да";
        }
        public static void Say(string a, string b) { } public static void Wait(double s, string a, string b) { clock = clock.AddSeconds(s); total += s * 8; if (state == 2) { cpu += s * (Is("hot") ? 0.4 : 0.05); frames += (int)(s * 15); } }
        public static void Finish(string a, string b, string[] n, int s, out string answer) { answer = "Закрыть"; Trace.Add("finish"); }
        public static LaunchResult Launch(string exe, string args, int a, int b, bool keep)
        {
            Trace.Add("launch " + args);
            var r = new LaunchResult();
            if (Is("smartscreen")) { r.NativeError = 1223; return r; }
            if (Is("defender")) { r.NativeError = 225; return r; }
            if (Is("waiting")) { r.TimedOut = true; return r; }
            r.Started = true; r.Exited = !keep;
            if (keep) { running = true; state = 1; if (Is("dies")) { running = false; r.Exited = true; r.ExitCode = 1; } }
            if (args == "--self-test" && Is("render")) r.ExitCode = 2;
            if (args == "--hide") state = 3; if (args == "--show") state = 2; if (args == "--steady") state = 1; if (args == "--twinkle") state = 2;
            if (args == "--exit") running = false;
            return r;
        }
        public static OverlayInfo Find() { return running ? new OverlayInfo { Width = 512, Height = 224, Style = 0x8080088 | (Is("nopass") ? 0 : 0x20), Dpi = 96, Visible = state != 3, AbovePad = true } : null; }
        public static bool ForeignLayer;
        public static void Checkpoint() { }
        public static bool Cleanup(int s) { Trace.Add("cleanup"); return !Is("waiting"); }
        public static void Require(int s)
        {
            if (Is("crash") && clicks >= 7) running = false;
            if (!running) throw new LostException("Glowrim закрылся сам посреди теста");
            if (Is("sinks") && clicks >= 2 && clicks < 6) throw new LostException("Окно Glowrim ушло под тестовое окно");
            if (s != 0 && state != s) throw new LostException("Glowrim не переключился в нужный режим");
        }
        public static int[] Processes() { return running ? new[] { 1 } : new int[0]; }
        public static int State() { return state; } public static int Skipped() { return 0; }
        public static int Frames() { if (state == 2) frames += 1; return frames; }
        public static bool Command(int c) { Trace.Add("command " + c); if (Is("deaf") && c == 1) return false; if (c == 4) running = false; else state = c == 5 ? 2 : c; return true; }
        public static Usage Measure() { return new Usage { CpuSeconds = cpu, WorkingSetMb = 40, PrivateMb = 30, SystemTotal = total, SystemBusy = total / 10, Gdi = 20, User = 8, At = clock }; }
        public static bool EnsureGone(int ms) { Trace.Add("gone"); return !Is("stuck"); }
        public static void Ground(int argb, bool g) { ground = argb; grid = g; }
        public static int[] Ideal(int w, int h, int argb, bool g)
        {
            var r = new int[w * h];
            for (int i = 0; i < r.Length; i++) r[i] = g && ((i % w / 16 + i / w / 16) & 1) == 0 ? unchecked((int)0xFFDDDDDD) : argb;
            return r;
        }
        public static int[] Grab(int w, int h)
        {
            if (Is("covered")) throw new ObstructedException("Поверх тестового окна стоит другое окно, снимок не сделан");
            var r = Ideal(w, h, ground, grid);
            if (Is("foreign")) for (int i = 0; i < 900; i++) r[i * 7] = 0x123456;
            if (state == 3) return r;
            int f = 0; if (state == 2 && !Is("frozen")) f = 1 + (shot++ / 2) % 40;
            if (Is("blink") && state == 2 && shot % 10 == 0) return r;
            for (int y = 0; y < 224; y++) for (int x = 0; x < 512; x++)
            {
                int at = (f * 512 * 224 + y * 512 + x) * 4, i = y * w + x, a = raw[at + 3], p = 255 << 24;
                if (Is("box")) a = Math.Max(a, 60);
                for (int c = 0; c < 3; c++) p |= Math.Min(255, raw[at + c] + (((r[i] >> 8 * c) & 255) * (255 - a) + 127) / 255) << 8 * c;
                r[i] = p;
            }
            return r;
        }
        public static int[][] Series(int w, int h, int n, int d) { var t = System.Diagnostics.Stopwatch.StartNew(); var r = new int[n][]; for (int i = 0; i < n; i++) r[i] = Grab(w, h); if (state == 2) { System.Threading.Thread.Sleep(1000); frames += (int)(t.Elapsed.TotalSeconds * 15); } return r; }
        public static string Png(int[] d, int w, int h)
        {   // BMP, чтобы посмотреть отчет без System.Drawing
            var m = new MemoryStream(); var b = new BinaryWriter(m);
            b.Write((short)0x4D42); b.Write(54 + d.Length * 4); b.Write(0); b.Write(54); b.Write(40); b.Write(w); b.Write(-h); b.Write((short)1); b.Write((short)32);
            b.Write(new byte[24]); foreach (int p in d) b.Write(p); return Convert.ToBase64String(m.ToArray());
        }
        public static ClickResult Click(string kind, int[] points, int[] where, int width, string label)
        {
            clicks++;
            Require(0);
            if (Is("esc") && clicks == 3) { Stopped = true; throw new StoppedException("Тест остановлен клавишей Esc"); }
            if (Is("focus") && clicks == 2) FocusToGlowrim++;
            var r = new ClickResult { Kind = kind, Planned = points.Length, Sent = points.Length };
            foreach (int p in points) if (p % width > 511 || p / width > 223) throw new Exception("point outside");
            for (int i = 0; i < points.Length; i++) { if (Is("eats") && where[i] == 1) { r.FirstMiss = "лампа"; continue; } r.Received++; if (where[i] == 0) r.OnBranch++; else if (where[i] == 1) r.OnBulb++; else if (where[i] == 2) r.OnClear++; }
            return r;
        }
        public static string AltTab() { return Is("alttab") ? "other" : "ok"; }
    }
}
