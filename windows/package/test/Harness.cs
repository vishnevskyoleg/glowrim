// Тестовое окно, ввод и снимки. Правила безопасности:
// 1. Мышь и клавиши отправляет только метод Send, и только после проверки Guard.
// 2. Снимок берется только с тестового окна. Если над ним что-то есть, снимка нет.
// 3. Esc в любой момент останавливает тест.
// Код рассчитан на компилятор C# 5 из .NET Framework, который есть в Windows 11.
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;

namespace GlowrimTest
{
    // Человек остановил тест.
    public class StoppedException : Exception { public StoppedException(string m) : base(m) { } }
    // Проверить нельзя, но это не ошибка Glowrim.
    public class ObstructedException : Exception { public ObstructedException(string m) : base(m) { } }

    // Glowrim пропал, скрылся или ушел под тестовое окно. Это ошибка программы.
    public class LostException : Exception { public LostException(string m) : base(m) { } }

    public class LaunchResult
    {
        public bool Started, TimedOut, Exited, WarningSeen;
        public int Pid, ExitCode, NativeError;
    }

    public class OverlayInfo
    {
        public IntPtr Handle, Owner;
        public int X, Y, Width, Height, WorkX, WorkY, Style, Dpi;
        public bool Visible, AbovePad, InAltTab;
    }

    public class ClickResult
    {
        public string Kind;
        public int Planned, Sent, Received, OnBranch, OnBulb, OnClear;
        public string FirstMiss;
    }

    public class Usage
    {
        public double CpuSeconds, WorkingSetMb, PrivateMb, SystemBusy, SystemTotal;
        public int Gdi, User;
        public DateTime At;
    }

    static class Native
    {
        [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
        [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
        [StructLayout(LayoutKind.Sequential)]
        public struct MOUSEINPUT { public int dx, dy; public int mouseData; public uint dwFlags, time; public IntPtr extra; }
        [StructLayout(LayoutKind.Sequential)]
        public struct KEYBDINPUT { public ushort wVk, wScan; public uint dwFlags, time; public IntPtr extra; }
        [StructLayout(LayoutKind.Explicit)]
        public struct UNION { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
        [StructLayout(LayoutKind.Sequential)] public struct INPUT { public uint type; public UNION u; }
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        public struct MONITORINFO { public int cbSize; public RECT rcMonitor, rcWork; public uint dwFlags; }
        public delegate bool EnumProc(IntPtr h, IntPtr l);
        public delegate bool MonitorProc(IntPtr m, IntPtr dc, ref RECT r, IntPtr l);
        public delegate void WinEventProc(IntPtr hook, uint ev, IntPtr h, int obj, int child, uint thread, uint time);

        [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr c);
        [DllImport("user32.dll", SetLastError = true)] public static extern uint SendInput(uint n, INPUT[] i, int size);
        [DllImport("user32.dll")] public static extern bool GetCursorPos(out POINT p);
        [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
        [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int k);
        [DllImport("user32.dll")] public static extern int GetSystemMetrics(int i);
        [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(POINT p);
        [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h, uint f);
        [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
        [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
        [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc p, IntPtr l);
        [DllImport("user32.dll")] public static extern bool EnumDisplayMonitors(IntPtr dc, IntPtr r, MonitorProc p, IntPtr l);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern bool GetMonitorInfoW(IntPtr m, ref MONITORINFO i);
        [DllImport("user32.dll")] public static extern IntPtr MonitorFromPoint(POINT p, uint f);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowW(string c, string t);
        [DllImport("user32.dll", EntryPoint = "GetWindowLongW")] public static extern int GetWindowLong(IntPtr h, int i);
        [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr h, uint c);
        [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
        [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
        [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeoutW(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint ms, out IntPtr r);
        [DllImport("user32.dll")] public static extern int GetGuiResources(IntPtr p, int f);
        [DllImport("user32.dll")] public static extern IntPtr SetWinEventHook(uint a, uint b, IntPtr m, WinEventProc p, uint pid, uint tid, uint f);
        [DllImport("user32.dll")] public static extern bool UnhookWinEvent(IntPtr h);
        [DllImport("kernel32.dll")] public static extern bool GetSystemTimes(out long idle, out long kernel, out long user);
        [DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint f);
        [DllImport("shcore.dll")] public static extern int GetDpiForMonitor(IntPtr m, int t, out uint x, out uint y);
        [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h, int a, out int v, int n);
        [DllImport("dwmapi.dll")] public static extern int DwmFlush();
        [DllImport("user32.dll")] public static extern IntPtr GetDC(IntPtr h);
        [DllImport("user32.dll")] public static extern int ReleaseDC(IntPtr h, IntPtr dc);
        [DllImport("gdi32.dll", SetLastError = true)]
        public static extern bool BitBlt(IntPtr to, int x, int y, int w, int h, IntPtr from, int sx, int sy, uint op);
        [StructLayout(LayoutKind.Sequential)]
        public struct JOBLIMITS
        {
            public long ProcessTime, JobTime; public uint Flags; public UIntPtr MinSet, MaxSet; public uint Active;
            public UIntPtr Affinity; public uint Priority, Scheduling;
            public ulong Read, Write, Other, ReadBytes, WriteBytes, OtherBytes;
            public UIntPtr ProcessMemory, JobMemory, PeakProcess, PeakJob;
        }
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr CreateJobObjectW(IntPtr a, string n);
        [DllImport("kernel32.dll")] public static extern bool SetInformationJobObject(IntPtr j, int c, ref JOBLIMITS l, int n);
        [DllImport("kernel32.dll")] public static extern bool AssignProcessToJobObject(IntPtr j, IntPtr p);
    }

    class Hit { public int Message, X, Y, Delta; public bool Left; }

    // Окно теста: сверху поле для снимков и кликов, снизу текст и кнопки.
    class PadForm : Form
    {
        public const int PadHeight = 260;
        public readonly List<Hit> Hits = new List<Hit>();
        public volatile string Answer;
        public bool Closing2;
        Color ground = Color.White;
        bool checker;
        readonly FlowLayoutPanel flow = new FlowLayoutPanel();
        readonly Label title = new Label(), body = new Label();
        readonly TextBox note = new TextBox();
        readonly FlowLayoutPanel buttons = new FlowLayoutPanel();
        readonly float scale;

        public PadForm(Rectangle area, float scale)
        {
            this.scale = scale;
            Text = "Окно теста";
            FormBorderStyle = FormBorderStyle.None;
            AutoScaleMode = AutoScaleMode.None;
            StartPosition = FormStartPosition.Manual;
            KeyPreview = true;
            DoubleBuffered = true;
            BackColor = Color.FromArgb(247, 246, 242);
            ForeColor = Color.FromArgb(38, 38, 36);
            Bounds = area;
            Font = new Font("Segoe UI", 16 * scale, FontStyle.Regular, GraphicsUnit.Pixel);
            int gap = (int)(24 * scale);
            flow.FlowDirection = FlowDirection.TopDown;
            flow.WrapContents = false;
            flow.AutoScroll = true;
            flow.Bounds = new Rectangle(gap, PadHeight + gap / 2, area.Width - 2 * gap, area.Height - PadHeight - gap);
            int textWidth = Math.Min(flow.Width - gap, (int)(720 * scale));
            title.AutoSize = body.AutoSize = true;
            title.Font = new Font("Segoe UI Semibold", 24 * scale, FontStyle.Regular, GraphicsUnit.Pixel);
            title.MaximumSize = body.MaximumSize = new Size(textWidth, 0);
            title.Margin = new Padding(0, 0, 0, (int)(8 * scale));
            body.Margin = new Padding(0, 0, 0, (int)(14 * scale));
            title.UseMnemonic = body.UseMnemonic = false;
            note.Width = Math.Min(textWidth, (int)(560 * scale));
            note.MaxLength = 400;
            note.AccessibleName = "Комментарий";
            note.Margin = new Padding(0, 0, 0, (int)(14 * scale));
            buttons.AutoSize = true;
            buttons.Margin = Padding.Empty;
            flow.Controls.AddRange(new Control[] { title, body, note, buttons });
            Controls.Add(flow);
        }

        public string Note { get { return note.Text; } }

        public void Page(string head, string text, string[] names, bool withNote)
        {
            Answer = null;
            title.Text = head;
            body.Text = text;
            note.Visible = withNote;
            note.Text = "";
            // Во время кликов в окне нет кнопок, фокус держит само окно.
            while (buttons.Controls.Count > 0) buttons.Controls[0].Dispose();
            foreach (string name in names)
            {
                Button b = new Button();
                b.Text = name;
                b.AutoSize = true;
                b.UseMnemonic = false;
                b.FlatStyle = FlatStyle.System;
                b.Padding = new Padding((int)(12 * scale), (int)(4 * scale), (int)(12 * scale), (int)(4 * scale));
                b.MinimumSize = new Size((int)(110 * scale), (int)(38 * scale));
                b.Margin = new Padding(0, 0, (int)(10 * scale), 0);
                b.Click += delegate(object s, EventArgs e) { Answer = ((Button)s).Text; };
                buttons.Controls.Add(b);
            }
            buttons.Visible = names.Length > 0;
            if (names.Length == 0) { ActiveControl = null; Focus(); }
            else if (withNote) note.Focus();
        }

        public void Body(string text) { body.Text = text; }

        public void Ground(Color c, bool grid)
        {
            ground = c; checker = grid;
            Invalidate(new Rectangle(0, 0, Width, PadHeight));
            Update();
        }

        public static Color GroundAt(Color c, bool grid, int x, int y)
        {
            if (!grid) return c;
            return ((x / 16 + y / 16) & 1) == 0 ? Color.FromArgb(221, 221, 221) : Color.White;
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            e.Graphics.SmoothingMode = SmoothingMode.None;
            using (SolidBrush b = new SolidBrush(ground)) e.Graphics.FillRectangle(b, 0, 0, Width, PadHeight);
            if (!checker) return;
            using (SolidBrush b = new SolidBrush(GroundAt(ground, true, 0, 0)))
                for (int y = 0; y < PadHeight; y += 16)
                    for (int x = (y / 16 % 2) * 16; x < Width; x += 32)
                        e.Graphics.FillRectangle(b, x, y, 16, Math.Min(16, PadHeight - y));
        }

        protected override void WndProc(ref Message m)
        {
            if ((m.Msg >= 0x200 && m.Msg <= 0x206) || m.Msg == 0x20A)
            {
                Hit hit = new Hit();
                long l = m.LParam.ToInt64(), w = m.WParam.ToInt64();
                hit.Message = m.Msg;
                hit.X = (short)(l & 0xFFFF);
                hit.Y = (short)((l >> 16) & 0xFFFF);
                hit.Left = (w & 1) != 0;
                if (m.Msg == 0x20A) hit.Delta = (short)((w >> 16) & 0xFFFF);
                lock (Hits) { if (Hits.Count < 10000) Hits.Add(hit); }
            }
            base.WndProc(ref m);
        }

        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Escape) Harness.Escape();
            base.OnKeyDown(e);
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            bool system = e.CloseReason == CloseReason.WindowsShutDown || e.CloseReason == CloseReason.TaskManagerClosing;
            if (system) Harness.RequestStop("Windows закрывает программы");
            else if (!Closing2) { e.Cancel = true; Harness.RequestStop("Окно теста закрыли"); }
            base.OnFormClosing(e);
        }
    }

    public static class Harness
    {
        const string OwnerClass = "Glowrim.Tray.Stage1";
        const uint ControlMessage = 0x8002, StatusMessage = 0x8003;
        static readonly IntPtr PerMonitorV2 = new IntPtr(-4);

        static PadForm pad;
        static Form second;
        static Thread ui;
        static Rectangle work;
        static volatile string stop;
        static volatile bool escEnabled = true, done;
        static Native.POINT startCursor, lastCursor;
        static bool cursorKnown;
        static int glowPid;
        static Native.WinEventProc hookProc;
        static IntPtr hook;
        static volatile bool watchFocus, abandoned;
        static volatile Thread launching;
        static IntPtr job;

        public static int FocusToGlowrim, FocusToOther, UserMoves, Pauses;
        public static string ProgressFile;

        // ---------- окно теста ----------

        public static void RequestStop(string why) { if (stop == null) stop = why; }
        public static void EscStops(bool on) { escEnabled = on; }
        internal static void Escape() { if (escEnabled) RequestStop("Тест остановлен клавишей Esc"); }
        public static bool Stopped { get { return stop != null; } }
        public static string StopReason { get { return stop; } }

        public static void Checkpoint() { Check(); }
        static void Check() { if (stop != null) throw new StoppedException(stop); }

        public static void Dpi() { try { Native.SetThreadDpiAwarenessContext(PerMonitorV2); } catch (EntryPointNotFoundException) { } }

        public static int WorkWidth { get { return work.Width; } }
        public static int WorkHeight { get { return work.Height; } }

        public static void Open()
        {
            Dpi();
            Native.POINT zero = new Native.POINT();
            IntPtr monitor = Native.MonitorFromPoint(zero, 1);
            Native.MONITORINFO info = new Native.MONITORINFO();
            info.cbSize = Marshal.SizeOf(typeof(Native.MONITORINFO));
            if (!Native.GetMonitorInfoW(monitor, ref info)) throw new ObstructedException("Windows не отдала размеры экрана");
            Native.RECT r = info.rcWork;
            work = Rectangle.FromLTRB(r.Left, r.Top, r.Right, r.Bottom);
            float scale = MonitorDpi(monitor) / 96f;
            Rectangle area = new Rectangle(work.X, work.Y,
                Math.Min(work.Width, Math.Max(620, (int)(900 * scale))),
                Math.Min(work.Height, PadForm.PadHeight + (int)(400 * scale)));
            if (area.Width < 560 || area.Height < 400) throw new ObstructedException("Экран слишком мал для теста");
            Native.GetCursorPos(out startCursor);

            ManualResetEvent ready = new ManualResetEvent(false);
            Exception failure = null;
            ui = new Thread(delegate()
            {
                try
                {
                    Dpi();
                    Application.EnableVisualStyles();
                    pad = new PadForm(area, scale);
                    pad.TopMost = true;
                    pad.Shown += delegate { ready.Set(); };
                    hookProc = OnForeground;
                    hook = Native.SetWinEventHook(3, 3, IntPtr.Zero, hookProc, 0, 0, 0);
                    Application.Run(pad);
                }
                catch (Exception e) { failure = e; ready.Set(); }
                finally { if (hook != IntPtr.Zero) Native.UnhookWinEvent(hook); }
            });
            ui.SetApartmentState(ApartmentState.STA);
            ui.IsBackground = true;
            ui.Start();
            if (!ready.WaitOne(20000)) throw new ObstructedException("Тестовое окно не открылось");
            if (failure != null) throw new ObstructedException("Тестовое окно не открылось: " + failure.GetType().Name);

            Thread keys = new Thread(delegate()
            {
                Native.GetAsyncKeyState(27);
                while (!done)
                {
                    bool pressed = (Native.GetAsyncKeyState(27) & 0x8001) != 0; // читаем всегда, чтобы нажатие не накопилось
                    if (pressed && escEnabled) RequestStop("Тест остановлен клавишей Esc");
                    Thread.Sleep(15);
                }
            });
            keys.IsBackground = true;
            keys.Start();
        }

        static int MonitorDpi(IntPtr monitor)
        {
            uint x = 96, y;
            try { if (Native.GetDpiForMonitor(monitor, 0, out x, out y) != 0) x = 96; }
            catch (Exception) { x = 96; }
            return (int)x;
        }

        static void Ui(MethodInvoker action)
        {
            if (pad == null || pad.IsDisposed) throw new StoppedException("Окно теста закрыто");
            pad.Invoke(action);
        }

        static void OnForeground(IntPtr h, uint ev, IntPtr window, int obj, int child, uint thread, uint time)
        {
            if (!watchFocus || window == IntPtr.Zero) return;
            uint pid;
            Native.GetWindowThreadProcessId(window, out pid);
            if (pid == glowPid && glowPid != 0) Interlocked.Increment(ref FocusToGlowrim);
            else if (pid != Process.GetCurrentProcess().Id) Interlocked.Increment(ref FocusToOther);
        }

        // Страница с вопросом. Возвращает текст кнопки или null, если ответа не было.
        public static string Ask(string head, string text, string[] names, bool withNote, int seconds, out string note)
        {
            string answer = null, comment = "";
            Ui(delegate { pad.Page(head, text, names, withNote); });
            DateTime end = DateTime.UtcNow.AddSeconds(seconds);
            while (DateTime.UtcNow < end && pad.Answer == null) { Check(); Thread.Sleep(50); }
            answer = pad.Answer;
            Ui(delegate { comment = pad.Note; });
            note = comment;
            return answer;
        }

        public static void Say(string head, string text)
        {
            Ui(delegate { pad.Page(head, text, new string[0], false); });
            Log(head + ". " + text.Replace("\r\n", " "));
        }

        static void Log(string line)
        {
            if (ProgressFile == null) return;
            try { File.AppendAllText(ProgressFile, DateTime.Now.ToString("HH:mm:ss") + " " + line + "\r\n", Encoding.UTF8); }
            catch (IOException) { }
        }

        // После нажатия «Начать» окно уже активно. Убираем его под Glowrim.
        public static void Begin()
        {
            Ui(delegate { pad.TopMost = false; pad.Activate(); });
            Thread.Sleep(300);
            Native.GetCursorPos(out lastCursor);
            cursorKnown = false;
            Native.SetThreadExecutionState(0x80000003); // экран не гаснет, пока идет тест
        }

        public static void WatchFocus(bool on) { Thread.Sleep(150); watchFocus = on; }

        // Для вопросов про трей и другие окна тестовое окно отодвигается от ветки.
        public static void MoveAside(bool aside)
        {
            Ui(delegate
            {
                pad.TopMost = aside;
                pad.Location = aside ? new Point(work.Right - pad.Width, Math.Max(work.Top, work.Bottom - pad.Height))
                                     : work.Location;
            });
        }

        public static void Close()
        {
            done = true;
            watchFocus = false;
            Native.SetThreadExecutionState(0x80000000);
            try
            {
                if (cursorKnown) Native.SetCursorPos(startCursor.X, startCursor.Y);
                if (pad != null && !pad.IsDisposed)
                    pad.Invoke((MethodInvoker)delegate
                    {
                        if (second != null) second.Dispose();
                        pad.Closing2 = true;
                        pad.Close();
                    });
            }
            catch (InvalidOperationException) { }
            if (ui != null) ui.Join(3000);
        }

        // Последняя страница должна открыться и после остановки.
        public static void Finish(string head, string text, string[] names, int seconds, out string answer)
        {
            stop = null;
            escEnabled = false;
            string note;
            answer = null;
            try
            {
                Ui(delegate { pad.TopMost = true; });
                answer = Ask(head, text, names, false, seconds, out note);
            }
            catch (StoppedException) { }
        }

        public static void Wait(double seconds, string head, string text)
        {
            DateTime end = DateTime.UtcNow.AddSeconds(seconds);
            string last = null;
            Ui(delegate { pad.Page(head, text, new string[0], false); });
            Log(head);
            while (true)
            {
                Check();
                double left = (end - DateTime.UtcNow).TotalSeconds;
                if (left <= 0) return;
                string now = text + "\r\nОсталось " + (int)Math.Ceiling(left) + " с. Esc останавливает тест.";
                if (now != last) { last = now; Ui(delegate { pad.Body(now); }); }
                Thread.Sleep(100);
            }
        }

        // ---------- Glowrim ----------

        public static bool AlreadyRunning() { return Native.FindWindowW(OwnerClass, null) != IntPtr.Zero; }

        // Запуск через оболочку Windows, как двойным щелчком: SmartScreen и другие проверки
        // срабатывают как обычно. Предупреждение тест не закрывает и не нажимает.
        public static LaunchResult Launch(string exe, string args, int waitStart, int waitExit, bool keep)
        {
            LaunchResult r = new LaunchResult();
            Process p = null;
            Thread t = new Thread(delegate()
            {
                try
                {
                    ProcessStartInfo i = new ProcessStartInfo(exe, args);
                    i.UseShellExecute = true;
                    i.WorkingDirectory = Path.GetDirectoryName(exe);
                    Process started = Process.Start(i);
                    // Тест уже остановлен, а человек разрешил запуск позже. Закрываем сразу.
                    if (abandoned && started != null) started.Kill(); else { Tie(started); p = started; }
                }
                catch (Win32Exception e) { r.NativeError = e.NativeErrorCode; }
                catch (Exception) { r.NativeError = -1; }
            });
            t.SetApartmentState(ApartmentState.STA);
            t.IsBackground = true;
            launching = t;
            t.Start();
            IntPtr main = padHandle;
            DateTime end = DateTime.UtcNow.AddMilliseconds(waitStart);
            while (!t.Join(100))
            {
                Check();
                // Пока Windows не вернула управление, любое окно поверх нашего считаем предупреждением.
                IntPtr front = Native.GetForegroundWindow();
                if (front != IntPtr.Zero && front != main) r.WarningSeen = true;
                if (DateTime.UtcNow > end) { r.TimedOut = true; return r; }
            }
            if (p == null) return r;
            r.Started = true;
            r.Pid = p.Id;
            if (keep) glowPid = p.Id;
            end = DateTime.UtcNow.AddMilliseconds(waitExit);
            while (DateTime.UtcNow < end)
            {
                Check();
                if (p.WaitForExit(50)) { r.Exited = true; r.ExitCode = p.ExitCode; return r; }
                OverlayInfo shown = keep ? Find() : null;
                if (shown != null && shown.Visible) { Settle(); return r; }
            }
            r.TimedOut = !keep;
            return r;
        }

        // Если тест закроют снаружи, Windows сама закроет запущенный им Glowrim.
        static void Tie(Process p)
        {
            if (p == null) return;
            try
            {
                if (job == IntPtr.Zero)
                {
                    Native.JOBLIMITS l = new Native.JOBLIMITS();
                    l.Flags = 0x2000;
                    job = Native.CreateJobObjectW(IntPtr.Zero, null);
                    Native.SetInformationJobObject(job, 9, ref l, Marshal.SizeOf(typeof(Native.JOBLIMITS)));
                }
                Native.AssignProcessToJobObject(job, p.Handle);
            }
            catch (InvalidOperationException) { }
            catch (Win32Exception) { }
        }

        // После остановки: предупреждение Windows могло остаться открытым. Ждем его закрытия.
        public static bool Cleanup(int seconds)
        {
            abandoned = true;
            Thread t = launching;
            if (t == null || !t.IsAlive) return true;
            try { Ui(delegate { pad.Page("Закрой предупреждение Windows", "Выбери «Не выполнять». После этого тест запишет отчет.", new string[0], false); }); }
            catch (Exception) { }
            return t.Join(seconds * 1000);
        }

        // Проверка перед шагом и после него. state 0 означает любой режим.
        public static void Require(int state)
        {
            OverlayInfo i = Find();
            if (i == null) throw new LostException(ProcessAlive() ? "Окно Glowrim пропало" : "Glowrim закрылся сам посреди теста");
            if (state != 0 && State() != state) throw new LostException("Glowrim не переключился в нужный режим");
            if (state != 3 && !i.Visible) throw new LostException("Окно Glowrim стало невидимым");
            if (state != 3 && !i.AbovePad) throw new LostException("Окно Glowrim ушло под тестовое окно");
        }

        public static bool ProcessAlive()
        {
            try { using (Process p = Process.GetProcessById(glowPid)) return glowPid != 0 && !p.HasExited; }
            catch (Exception) { return false; }
        }

        static string ClassOf(IntPtr h)
        {
            StringBuilder s = new StringBuilder(256);
            Native.GetClassNameW(h, s, 256);
            return s.ToString();
        }

        // Окна нашего процесса Glowrim. Окна других программ не перечисляются в отчете.
        public static OverlayInfo Find()
        {
            Dpi();
            OverlayInfo r = new OverlayInfo();
            if (glowPid == 0) return null;
            Native.EnumWindows(delegate(IntPtr h, IntPtr l)
            {
                uint pid;
                Native.GetWindowThreadProcessId(h, out pid);
                if (pid != glowPid) return true;
                string c = ClassOf(h);
                if (c == OwnerClass) r.Owner = h;
                else if (c == "Static") r.Handle = h;
                return true;
            }, IntPtr.Zero);
            if (r.Handle == IntPtr.Zero || r.Owner == IntPtr.Zero) return null;
            Native.RECT b;
            Native.GetWindowRect(r.Handle, out b);
            r.X = b.Left; r.Y = b.Top; r.Width = b.Right - b.Left; r.Height = b.Bottom - b.Top;
            r.WorkX = work.X; r.WorkY = work.Y;
            r.Style = Native.GetWindowLong(r.Handle, -20);
            r.Visible = Native.IsWindowVisible(r.Handle);
            Native.POINT zero = new Native.POINT();
            r.Dpi = MonitorDpi(Native.MonitorFromPoint(zero, 1));
            r.InAltTab = AltTabRule(r.Handle) || AltTabRule(r.Owner);
            for (IntPtr h = Native.GetWindow(r.Handle, 2); h != IntPtr.Zero; h = Native.GetWindow(h, 2))
                if (pad != null && h == padHandle) { r.AbovePad = true; break; }
            return r;
        }

        static IntPtr padHandle { get { IntPtr h = IntPtr.Zero; Ui(delegate { h = pad.Handle; }); return h; } }

        // Правило Windows: в Alt+Tab попадают видимые окна без WS_EX_TOOLWINDOW и WS_EX_NOACTIVATE
        // либо с явным WS_EX_APPWINDOW.
        static bool AltTabRule(IntPtr h)
        {
            if (!Native.IsWindowVisible(h)) return false;
            int style = Native.GetWindowLong(h, -20);
            if ((style & 0x40000) != 0) return true;
            return (style & 0x80) == 0 && (style & 0x08000000) == 0;
        }

        static int Message(uint message, int w)
        {
            OverlayInfo i = Find();
            IntPtr answer;
            if (i == null) return -1;
            if (Native.SendMessageTimeoutW(i.Owner, message, new IntPtr(w), IntPtr.Zero, 2, 5000, out answer) == IntPtr.Zero) return -1;
            return (int)answer.ToInt64();
        }

        // 1 ровно, 2 мерцание, 3 скрыто
        public static int State() { return Message(StatusMessage, 0); }
        public static int Frames() { return Message(StatusMessage, 1); }
        public static int Skipped() { return Message(StatusMessage, 2); }
        // 1 ровно, 2 мерцание, 3 скрыть, 4 выйти, 5 показать
        public static bool Command(int c) { bool ok = Message(ControlMessage, c) == 1; Settle(); return ok; }

        public static Usage Measure()
        {
            Usage u = new Usage();
            using (Process p = Process.GetProcessById(glowPid))
            {
                u.CpuSeconds = p.TotalProcessorTime.TotalSeconds;
                u.WorkingSetMb = p.WorkingSet64 / 1048576.0;
                u.PrivateMb = p.PrivateMemorySize64 / 1048576.0;
                u.Gdi = Native.GetGuiResources(p.Handle, 0);
                u.User = Native.GetGuiResources(p.Handle, 1);
            }
            long idle, kernel, user;
            if (Native.GetSystemTimes(out idle, out kernel, out user))
            {
                u.SystemTotal = (kernel + user) / 1e7;
                u.SystemBusy = (kernel + user - idle) / 1e7;
            }
            u.At = DateTime.UtcNow;
            return u;
        }

        // Выход обычной командой. Kill только для процесса, который запустил сам тест.
        public static bool EnsureGone(int milliseconds)
        {
            if (glowPid == 0) return true;
            try
            {
                using (Process p = Process.GetProcessById(glowPid))
                {
                    if (!string.Equals(p.ProcessName, "Glowrim", StringComparison.OrdinalIgnoreCase)) return true;
                    if (p.WaitForExit(milliseconds)) return true;
                    p.Kill();
                    p.WaitForExit(3000);
                    return false;
                }
            }
            catch (ArgumentException) { return true; }
            catch (InvalidOperationException) { return true; }
            catch (Win32Exception) { return false; }
        }

        // ---------- снимки ----------

        static void Settle() { try { Native.DwmFlush(); Native.DwmFlush(); } catch (Exception) { } Thread.Sleep(120); }

        public static void Ground(int argb, bool grid)
        {
            Ui(delegate { pad.Ground(Color.FromArgb(argb), grid); });
            Settle();
        }

        public static int[] Ideal(int w, int h, int argb, bool grid)
        {
            int[] r = new int[w * h];
            Color c = Color.FromArgb(argb);
            for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) r[y * w + x] = PadForm.GroundAt(c, grid, x, y).ToArgb();
            return r;
        }

        // Точка принадлежит тестовому окну или Glowrim, выше ничего нет.
        static bool Ours(int x, int y)
        {
            Native.POINT p = new Native.POINT();
            p.X = x; p.Y = y;
            IntPtr root = Native.GetAncestor(Native.WindowFromPoint(p), 2);
            uint pid;
            Native.GetWindowThreadProcessId(root, out pid);
            return root == padHandle || (glowPid != 0 && pid == glowPid);
        }

        // Есть ли чужой прозрачный для мыши слой, например панель видеокарты. Такие окна Windows
        // не отдает по координатам, поэтому перебираем все, что лежит выше тестового окна.
        public static bool ForeignLayer;

        static bool AreaFree(int w, int h)
        {
            Rectangle area = new Rectangle(work.X, work.Y, w, h);
            IntPtr main = padHandle;
            for (IntPtr q = Native.GetWindow(main, 0); q != IntPtr.Zero && q != main; q = Native.GetWindow(q, 2))
            {
                Native.RECT r;
                int cloaked;
                uint pid;
                if (!Native.IsWindowVisible(q) || !Native.GetWindowRect(q, out r)) continue;
                if (!area.IntersectsWith(Rectangle.FromLTRB(r.Left, r.Top, r.Right, r.Bottom))) continue;
                if (Native.DwmGetWindowAttribute(q, 14, out cloaked, 4) == 0 && cloaked != 0) continue;
                Native.GetWindowThreadProcessId(q, out pid);
                if (glowPid != 0 && pid == glowPid) continue;
                if ((Native.GetWindowLong(q, -20) & 0x20) == 0) return false;
                ForeignLayer = true;
            }
            return Ours(work.X + w / 2, work.Y + h / 2) && Ours(work.X + 1, work.Y + 1);
        }

        public static int[] Grab(int w, int h)
        {
            Dpi();
            Check();
            for (int tries = 0; ; tries++)
            {
                if (AreaFree(w, h))
                {
                    int[] data;
                    using (Bitmap b = new Bitmap(w, h, PixelFormat.Format32bppRgb))
                    {
                        using (Graphics g = Graphics.FromImage(b))
                        {
                            // Graphics.CopyFromScreen в .NET Framework не принимает SourceCopy вместе с CaptureBlt.
                            IntPtr screen = Native.GetDC(IntPtr.Zero), to = g.GetHdc();
                            bool ok = Native.BitBlt(to, 0, 0, w, h, screen, work.X, work.Y, 0x40CC0020);
                            g.ReleaseHdc(to);
                            Native.ReleaseDC(IntPtr.Zero, screen);
                            if (!ok) throw new ObstructedException("Windows не дала снять тестовое окно");
                        }
                        data = Read(b);
                    }
                    if (AreaFree(w, h)) return data;
                }
                if (tries >= 20) throw new ObstructedException("Поверх тестового окна стоит другое окно, снимок не сделан");
                Check();
                Thread.Sleep(250);
            }
        }

        // Несколько кадров подряд. Время в миллисекундах от первого.
        public static int[][] Series(int w, int h, int count, int delay)
        {
            int[][] r = new int[count][];
            for (int i = 0; i < count; i++) { r[i] = Grab(w, h); Thread.Sleep(delay); }
            return r;
        }

        static int[] Read(Bitmap b)
        {
            int[] data = new int[b.Width * b.Height];
            BitmapData d = b.LockBits(new Rectangle(0, 0, b.Width, b.Height), ImageLockMode.ReadOnly, PixelFormat.Format32bppRgb);
            try { for (int y = 0; y < b.Height; y++) Marshal.Copy(new IntPtr(d.Scan0.ToInt64() + (long)y * d.Stride), data, y * b.Width, b.Width); }
            finally { b.UnlockBits(d); }
            return data;
        }

        public static string Png(int[] data, int w, int h)
        {
            using (Bitmap b = new Bitmap(w, h, PixelFormat.Format24bppRgb))
            using (Bitmap full = new Bitmap(w, h, PixelFormat.Format32bppRgb))
            using (MemoryStream s = new MemoryStream())
            {
                BitmapData d = full.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.WriteOnly, PixelFormat.Format32bppRgb);
                try { for (int y = 0; y < h; y++) Marshal.Copy(data, y * w, new IntPtr(d.Scan0.ToInt64() + (long)y * d.Stride), w); }
                finally { full.UnlockBits(d); }
                using (Graphics g = Graphics.FromImage(b)) g.DrawImageUnscaled(full, 0, 0);
                b.Save(s, ImageFormat.Png);
                return Convert.ToBase64String(s.ToArray());
            }
        }

        // ---------- ввод ----------

        static Native.INPUT Mouse(uint flags, int x, int y, int data)
        {
            Native.INPUT i = new Native.INPUT();
            int vx = Native.GetSystemMetrics(76), vy = Native.GetSystemMetrics(77);
            int vw = Math.Max(1, Native.GetSystemMetrics(78)), vh = Math.Max(1, Native.GetSystemMetrics(79));
            i.u.mi.dx = (int)(((x - vx) * 65536L + 32768) / vw);
            i.u.mi.dy = (int)(((y - vy) * 65536L + 32768) / vh);
            i.u.mi.mouseData = data;
            i.u.mi.dwFlags = flags | 0xC001; // движение, абсолютные координаты, весь рабочий стол
            return i;
        }

        static Native.INPUT Key(ushort key, bool up)
        {
            Native.INPUT i = new Native.INPUT();
            i.type = 1;
            i.u.ki.wVk = key;
            i.u.ki.dwFlags = up ? 2u : 0u;
            return i;
        }

        static void Send(params Native.INPUT[] list)
        {
            if (Native.SendInput((uint)list.Length, list, Marshal.SizeOf(typeof(Native.INPUT))) != list.Length)
                throw new ObstructedException("Windows не приняла ввод от теста");
        }

        // Перед каждым действием: Esc не нажат, окно активно, под точкой наше окно, мышь никто не взял.
        static void Guard(int x, int y)
        {
            Rectangle zone = new Rectangle(work.X, work.Y, pad.Width, PadForm.PadHeight);
            for (int tries = 0; ; tries++)
            {
                Check();
                if (!zone.Contains(x, y)) throw new ObstructedException("Точка вне тестового окна");
                Native.POINT now;
                Native.GetCursorPos(out now);
                if (cursorKnown && (Math.Abs(now.X - lastCursor.X) > 3 || Math.Abs(now.Y - lastCursor.Y) > 3))
                {
                    UserMoves++;
                    if (UserMoves > 40) throw new ObstructedException("Во время теста мышь двигал человек");
                    lastCursor = now;
                    Thread.Sleep(700);
                    continue;
                }
                IntPtr f = Native.GetForegroundWindow();
                if (f == padHandle && Ours(x, y)) return;
                if (tries < 8) { Thread.Sleep(150); continue; }
                Resume();
                tries = 0;
            }
        }

        // Вперед вышло чужое окно. Сами его не трогаем, ждем человека.
        static void Resume()
        {
            Pauses++;
            if (Pauses > 5) throw new ObstructedException("Тестовое окно пять раз перекрывали другие окна");
            bool watched = watchFocus;
            watchFocus = false;
            Ui(delegate { pad.TopMost = true; });
            string note;
            string a = Ask("Тест на паузе", "Вперед вышло другое окно. Закрой его или сдвинь и нажми «Продолжить».",
                           new string[] { "Продолжить" }, false, 180, out note);
            if (a == null) throw new ObstructedException("Тестовое окно перекрыто другим окном");
            Ui(delegate { pad.Page("Проверяю клики", "Esc останавливает тест.", new string[0], false); pad.TopMost = false; pad.Activate(); });
            Thread.Sleep(300);
            cursorKnown = false;
            watchFocus = watched;
        }

        static List<Hit> Await(Predicate<List<Hit>> ready)
        {
            DateTime end = DateTime.UtcNow.AddMilliseconds(800);
            while (true)
            {
                List<Hit> copy;
                lock (pad.Hits) copy = new List<Hit>(pad.Hits);
                if (ready(copy) || DateTime.UtcNow > end) return copy;
                Thread.Sleep(1);
            }
        }

        static bool At(Hit h, int x, int y) { return Math.Abs(h.X - x) <= 2 && Math.Abs(h.Y - y) <= 2; }

        // kind: left, right, double, wheel, drag.
        // where: 0 ветка, 1 лампа, 2 пустое место внутри окна Glowrim, 3 неизвестно.
        public static ClickResult Click(string kind, int[] points, int[] where, int width, string label)
        {
            Dpi();
            ClickResult r = new ClickResult();
            r.Kind = kind;
            r.Planned = points.Length;
            bool swap = Native.GetSystemMetrics(23) != 0;
            uint ld = swap ? 8u : 2u, lu = swap ? 16u : 4u, rd = swap ? 2u : 8u, ru = swap ? 4u : 16u;
            for (int n = 0; n < points.Length; n++)
            {
                int x = points[n] % width, y = points[n] / width, sx = work.X + x, sy = work.Y + y;
                if (n % 10 == 0) Require(0);
                if (n % 10 == 0) { string s = label + ": " + n + " из " + points.Length + ". Esc останавливает тест."; Ui(delegate { pad.Body(s); }); }
                Guard(sx, sy);
                lock (pad.Hits) pad.Hits.Clear();
                r.Sent++;
                bool ok;
                if (kind == "drag") ok = Drag(x, y, ld, lu);
                else
                {
                    int delta = n % 2 == 0 ? 120 : -120;
                    if (kind == "left") Send(Mouse(0, sx, sy, 0), Mouse(ld, sx, sy, 0), Mouse(lu, sx, sy, 0));
                    else if (kind == "right") Send(Mouse(0, sx, sy, 0), Mouse(rd, sx, sy, 0), Mouse(ru, sx, sy, 0));
                    else if (kind == "double") Send(Mouse(0, sx, sy, 0), Mouse(ld, sx, sy, 0), Mouse(lu, sx, sy, 0), Mouse(ld, sx, sy, 0), Mouse(lu, sx, sy, 0));
                    else Send(Mouse(0, sx, sy, 0), Mouse(0x800, sx, sy, delta));
                    List<Hit> got = Await(delegate(List<Hit> h) { return Matches(kind, h, x, y, delta); });
                    ok = Matches(kind, got, x, y, delta);
                }
                Native.GetCursorPos(out lastCursor);
                cursorKnown = true;
                Thread.Sleep(30); // серия должна захватить много кадров мерцания
                if (ok)
                {
                    r.Received++;
                    if (where[n] == 0) r.OnBranch++; else if (where[n] == 1) r.OnBulb++; else if (where[n] == 2) r.OnClear++;
                }
                else if (r.FirstMiss == null)
                    r.FirstMiss = "x=" + x + " y=" + y + (where[n] == 0 ? ", ветка" : where[n] == 1 ? ", лампа" : where[n] == 2 ? ", пустое место" : "");
            }
            Require(0);
            return r;
        }

        static bool Matches(string kind, List<Hit> hits, int x, int y, int delta)
        {
            int down = 0, up = 0, dbl = 0, wheel = 0;
            foreach (Hit h in hits)
            {
                if (h.Message == 0x20A) { if (h.Delta == delta && At(h, x + work.X, y + work.Y)) wheel++; continue; }
                if (!At(h, x, y)) continue;
                if (kind == "right") { if (h.Message == 0x204 || h.Message == 0x206) down++; if (h.Message == 0x205) up++; }
                else { if (h.Message == 0x201) down++; if (h.Message == 0x203) dbl++; if (h.Message == 0x202) up++; }
            }
            if (kind == "wheel") return wheel == 1;
            if (kind == "double") return dbl == 1 && down == 1 && up == 2;
            return down + dbl == 1 && up == 1;
        }

        static bool Drag(int x, int y, uint down, uint up)
        {
            int ex = x > 256 ? x - 48 : x + 48, ey = y > 112 ? y - 24 : y + 24;
            bool held = false;
            try
            {
                Send(Mouse(0, work.X + x, work.Y + y, 0), Mouse(down, work.X + x, work.Y + y, 0));
                held = true;
                for (int i = 1; i <= 4; i++)
                {
                    Thread.Sleep(8);
                    Check();
                    Send(Mouse(0, work.X + x + (ex - x) * i / 4, work.Y + y + (ey - y) * i / 4, 0));
                }
                Thread.Sleep(8);
            }
            finally { if (held) Send(Mouse(up, work.X + ex, work.Y + ey, 0)); }
            List<Hit> hits = Await(delegate(List<Hit> h) { return h.Exists(delegate(Hit q) { return q.Message == 0x202; }); });
            bool began = hits.Exists(delegate(Hit h) { return (h.Message == 0x201 || h.Message == 0x203) && At(h, x, y); });
            bool moved = hits.Exists(delegate(Hit h) { return h.Message == 0x200 && h.Left && !At(h, x, y); });
            bool ended = hits.Exists(delegate(Hit h) { return h.Message == 0x202 && At(h, ex, ey); });
            return began && moved && ended;
        }

        // Alt+Tab между двумя окнами самого теста. "ok", "glowrim" или "other".
        public static string AltTab()
        {
            Dpi();
            IntPtr main = padHandle, other = IntPtr.Zero;
            Ui(delegate
            {
                second = new Form();
                second.Text = "Окно теста 2";
                second.AutoScaleMode = AutoScaleMode.None;
                second.StartPosition = FormStartPosition.Manual;
                second.Bounds = new Rectangle(work.X + 40, work.Y + PadForm.PadHeight + 60, 420, 160);
                second.Show();
                second.Activate();
                other = second.Handle;
            });
            try
            {
                Thread.Sleep(400);
                Ui(delegate { pad.Activate(); });
                Thread.Sleep(400);
                Guard(work.X + 5, work.Y + 5);
                Send(Key(0x12, false), Key(0x09, false), Key(0x09, true), Key(0x12, true));
                DateTime end = DateTime.UtcNow.AddSeconds(3);
                IntPtr now = IntPtr.Zero;
                while (DateTime.UtcNow < end)
                {
                    now = Native.GetForegroundWindow();
                    if (now == other) return "ok";
                    Thread.Sleep(30);
                }
                uint pid;
                Native.GetWindowThreadProcessId(now, out pid);
                return pid == glowPid ? "glowrim" : "other";
            }
            finally
            {
                Send(Key(0x12, true)); // Alt не должен остаться нажатым
                Ui(delegate { second.Close(); second = null; pad.Activate(); });
                Thread.Sleep(300);
            }
        }

        // ---------- сведения о компьютере ----------

        public static string[] Monitors()
        {
            Dpi();
            List<string> list = new List<string>();
            Native.EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, delegate(IntPtr m, IntPtr dc, ref Native.RECT r, IntPtr l)
            {
                Native.MONITORINFO i = new Native.MONITORINFO();
                i.cbSize = Marshal.SizeOf(typeof(Native.MONITORINFO));
                Native.GetMonitorInfoW(m, ref i);
                list.Add((i.rcMonitor.Right - i.rcMonitor.Left) + "x" + (i.rcMonitor.Bottom - i.rcMonitor.Top)
                    + ", масштаб " + MonitorDpi(m) * 100 / 96 + "%" + ((i.dwFlags & 1) != 0 ? ", основной" : "")
                    + ", положение " + i.rcMonitor.Left + ";" + i.rcMonitor.Top);
                return true;
            }, IntPtr.Zero);
            return list.ToArray();
        }

        public static bool RemoteSession() { return Native.GetSystemMetrics(0x1000) != 0; }
        public static bool HighContrast() { return SystemInformation.HighContrast; }
    }
}
