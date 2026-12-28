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

    // Одно окно-полоса гирлянды.
    public class StripInfo
    {
        public IntPtr Handle;
        public int X, Y, Width, Height, Style, Monitor;
        public bool Visible, AbovePad;
    }

    // Гирлянда целиком. Поля Visible, AbovePad и Style относятся к полосам на экране теста.
    public class OverlayInfo
    {
        public IntPtr Owner;
        public StripInfo[] Strips;
        public int Count, Shown, Style;
        public bool Visible, AbovePad, InAltTab;
    }

    public class MonitorData
    {
        public int X, Y, Width, Height, WorkX, WorkY, WorkWidth, WorkHeight, Dpi;
        public bool Primary;
    }

    public class ClickResult
    {
        public string Kind;
        public int Planned, Sent, Received, OnBranch, OnBulb, OnClear;
        public string FirstMiss;
        public int[] Edges = new int[4]; // дошло у верхнего, правого, нижнего и левого края
    }

    public class Usage
    {
        public double CpuSeconds, WorkingSetMb, PrivateMb, SystemBusy, SystemTotal;
        public int Gdi, User, Handles;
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
        [DllImport("user32.dll")] public static extern bool AllowSetForegroundWindow(int process);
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
        [DllImport("kernel32.dll")] public static extern ulong GetTickCount64();
        [DllImport("kernel32.dll")] public static extern bool QueryUnbiasedInterruptTime(out ulong t);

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

    // Окно теста на всю рабочую область. Края свободны для гирлянды, текст и кнопки в середине.
    class PadForm : Form
    {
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

        // Окно начинается на 8 точек выше рабочей области, за краем экрана. Ровно по краю Glowrim счел бы его
        // развернутым и увел бы верхнюю ветку. Все координаты теста считаются от рабочей области.
        public const int Lift = 8;
        public static Rectangle Raised(Rectangle r) { return new Rectangle(r.X, r.Y - Lift, r.Width, r.Height + Lift); }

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
            Bounds = Raised(area);
            Font = new Font("Segoe UI", 16 * scale, FontStyle.Regular, GraphicsUnit.Pixel);
            int gap = (int)(24 * scale);
            flow.FlowDirection = FlowDirection.TopDown;
            flow.WrapContents = false;
            flow.AutoScroll = true;
            flow.Padding = new Padding(gap);
            Middle();
            int textWidth = flow.Width - 3 * gap;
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

        // Гирлянда занимает до 12% высоты экрана и запас на отсвет, середина всегда свободна.
        void Middle()
        {
            int w = Math.Min((int)(760 * scale), ClientSize.Width * 6 / 10), h = Math.Min((int)(440 * scale), ClientSize.Height * 6 / 10);
            flow.Bounds = new Rectangle((ClientSize.Width - w) / 2, (ClientSize.Height - h) / 2, w, h);
        }

        public Rectangle Panel { get { Rectangle r = flow.Bounds; r.Offset(0, -Lift); return r; } }
        public bool PanelShown { get { return flow.Visible; } }
        public Color GroundColor { get { return ground; } }
        public void PanelVisible(bool on) { flow.Visible = on; Update(); }
        protected override void OnSizeChanged(EventArgs e) { base.OnSizeChanged(e); if (flow != null) { Middle(); Invalidate(); } }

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
            Invalidate();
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
            using (SolidBrush b = new SolidBrush(ground)) e.Graphics.FillRectangle(b, 0, 0, Width, Height);
            if (!checker) return;
            using (SolidBrush b = new SolidBrush(GroundAt(ground, true, 0, 0)))
                for (int y = 0; y < Height; y += 16)
                    for (int x = (y / 16 % 2) * 16; x < Width; x += 32)
                        e.Graphics.FillRectangle(b, x, y, 16, 16);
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
                if (m.Msg != 0x20A) hit.Y -= Lift; // у колеса координаты экрана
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
        const string OwnerClass = "Glowrim.Main", OldClass = "Glowrim.Tray.Stage1";
        const uint ControlMessage = 0x8002, StatusMessage = 0x8003;
        static readonly IntPtr PerMonitorV2 = new IntPtr(-4);

        static PadForm pad;
        static Form second, big;
        static Thread ui;
        static Rectangle work;     // место тестового окна
        static MonitorData[] screens = new MonitorData[0];
        static int current;        // экран, на котором стоит окно теста
        static readonly object stopLock = new object();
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

        public static void RequestStop(string why)
        {
            lock (stopLock) { if (stop != null) return; stop = why; }
            try
            {
                pad.BeginInvoke((MethodInvoker)delegate {
                    if (stop == null) return;
                    if (big != null) big.Hide();
                    pad.PanelVisible(true);
                    pad.TopMost = true;
                    pad.Page(why, "Проверки остановлены. Закрываю тестовые окна и сохраняю отчет.", new string[0], false);
                    pad.Update();
                    Log("Остановка показана");
                });
            }
            catch (InvalidOperationException) { }
            Log(why);
        }

        public static void Pause(int milliseconds)
        {
            var clock = Stopwatch.StartNew();
            for (;;)
            {
                Check();
                int left = milliseconds - (int)clock.ElapsedMilliseconds;
                if (left <= 0) return;
                Thread.Sleep(Math.Min(50, left));
            }
        }
        public static void EscStops(bool on) { escEnabled = on; }
        internal static void Escape() { if (escEnabled) RequestStop("Тест остановлен клавишей Esc"); }
        public static bool Stopped { get { return stop != null; } }
        public static string StopReason { get { return stop; } }

        public static void Checkpoint() { Check(); }
        static void Check() { if (stop != null) throw new StoppedException(stop); }

        [DllImport("kernel32.dll")] static extern bool GetSystemPowerStatus([Out] byte[] state);
        public static string PowerSaver()
        {
            byte[] state = new byte[12];
            return GetSystemPowerStatus(state) ? (state[3] == 1 ? "включена" : "выключена") : "неизвестно";
        }
        public static void Dpi() { try { Native.SetThreadDpiAwarenessContext(PerMonitorV2); } catch (EntryPointNotFoundException) { } }

        public static int WorkWidth { get { return work.Width; } }
        public static int WorkHeight { get { return work.Height; } }
        public static int WorkX { get { return work.X; } }
        public static int WorkY { get { return work.Y; } }
        public static int Current { get { return current; } }

        static MonitorData ReadMonitor(IntPtr monitor)
        {
            Native.MONITORINFO i = new Native.MONITORINFO();
            i.cbSize = Marshal.SizeOf(typeof(Native.MONITORINFO));
            if (!Native.GetMonitorInfoW(monitor, ref i)) return null;
            MonitorData m = new MonitorData();
            m.X = i.rcMonitor.Left; m.Y = i.rcMonitor.Top;
            m.Width = i.rcMonitor.Right - i.rcMonitor.Left; m.Height = i.rcMonitor.Bottom - i.rcMonitor.Top;
            m.WorkX = i.rcWork.Left; m.WorkY = i.rcWork.Top;
            m.WorkWidth = i.rcWork.Right - i.rcWork.Left; m.WorkHeight = i.rcWork.Bottom - i.rcWork.Top;
            m.Primary = (i.dwFlags & 1) != 0;
            m.Dpi = MonitorDpi(monitor);
            return m;
        }

        // Экраны заново: после смены разрешения, масштаба или сна. Основной всегда первый.
        public static MonitorData[] Screens()
        {
            Dpi();
            List<MonitorData> list = new List<MonitorData>();
            Native.EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, delegate(IntPtr m, IntPtr dc, ref Native.RECT r, IntPtr l)
            {
                MonitorData d = ReadMonitor(m);
                if (d != null) { if (d.Primary) list.Insert(0, d); else list.Add(d); }
                return true;
            }, IntPtr.Zero);
            screens = list.ToArray();
            return screens;
        }

        // Рабочая область экрана. Если панели задач нет, окно чуть меньше экрана: иначе Glowrim примет его за полноэкранное.
        static Rectangle Place(MonitorData m)
        {
            Rectangle r = new Rectangle(m.WorkX, m.WorkY, m.WorkWidth, m.WorkHeight);
            if (r.Width == m.Width && r.Height == m.Height) r.Height -= 16;
            return r;
        }

        // Ставит окно теста на экран с этим номером.
        public static void MoveTo(int index)
        {
            Screens();
            if (index >= screens.Length) throw new ObstructedException("Такого экрана сейчас нет");
            current = index;
            work = Place(screens[index]);
            Ui(delegate { pad.Bounds = PadForm.Raised(work); pad.Activate(); });
            cursorKnown = false;
            Settle();
        }

        public static void Open()
        {
            Dpi();
            if (Screens().Length == 0) throw new ObstructedException("Windows не отдала размеры экрана");
            current = 0;
            work = Place(screens[0]);
            float scale = screens[0].Dpi / 96f;
            Rectangle area = work;
            if (area.Width < 780 || area.Height < 480) throw new ObstructedException("Экран слишком мал для теста");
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
            Check();
            Ui(delegate { if (!Stopped) pad.Page(head, text, new string[0], false); });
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

        // Для вопросов про трей и другие программы тестовое окно сжимается и встает в середину экрана.
        public static void MoveAside(bool aside)
        {
            Ui(delegate
            {
                pad.TopMost = aside;
                Rectangle p = pad.Panel;
                if (aside && pad.Size == PadForm.Raised(work).Size) pad.Bounds = new Rectangle(work.X + p.X, work.Y + p.Y, p.Width * 10 / 6, p.Height * 10 / 6);
                else if (!aside) pad.Bounds = PadForm.Raised(work);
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
                        if (big != null) big.Dispose();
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
            Check();
            Ui(delegate { if (!Stopped) pad.Page(head, text, new string[0], false); });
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

        public static bool AlreadyRunning() { return Native.FindWindowW(OwnerClass, null) != IntPtr.Zero || Native.FindWindowW(OldClass, null) != IntPtr.Zero; }

        // Просит работающий у человека Glowrim выйти, как пунктом «Выход». Возвращает путь к нему, null если он не запущен.
        // После теста программу запускают снова.
        public static string CloseRunning()
        {
            string path = null;
            foreach (string name in new string[] { OwnerClass, OldClass })
            {
                IntPtr answer, h = Native.FindWindowW(name, null);
                if (h == IntPtr.Zero) continue;
                uint pid;
                Native.GetWindowThreadProcessId(h, out pid);
                try
                {
                    using (Process p = Process.GetProcessById((int)pid))
                    {
                        path = p.MainModule.FileName;
                        Native.SendMessageTimeoutW(h, ControlMessage, new IntPtr(4), IntPtr.Zero, 2, 5000, out answer);
                        for (int i = 0; !p.WaitForExit(100); i++)
                        {
                            if (Stopped) return path;
                            if (i >= 59) throw new ObstructedException("Glowrim уже запущен и не закрылся по просьбе теста");
                        }
                    }
                }
                catch (ArgumentException) { }
                catch (Win32Exception) { throw new ObstructedException("Glowrim уже запущен с другими правами"); }
            }
            return path;
        }

        // Запуск через оболочку Windows, как двойным щелчком: SmartScreen и другие проверки
        // срабатывают как обычно. Предупреждение тест не закрывает и не нажимает.
        public static LaunchResult Launch(string exe, string args, int waitStart, int waitExit, bool keep)
        {
            Check();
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
                if (shown != null && (shown.Visible || State() == 3)) { Settle(); return r; }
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

        // Верхнее видимое окно запущенного тестом Glowrim с таким классом.
        internal static IntPtr OwnWindow(string name)
        {
            IntPtr found = IntPtr.Zero;
            Native.EnumWindows(delegate(IntPtr h, IntPtr l)
            {
                uint pid;
                Native.GetWindowThreadProcessId(h, out pid);
                if (pid != glowPid || glowPid == 0 || !Native.IsWindowVisible(h) || ClassOf(h) != name) return true;
                found = h;
                return false;
            }, IntPtr.Zero);
            return found;
        }

        // Полосы нашего процесса Glowrim: окна с прозрачным слоем, которые пропускают мышь. Класс не важен.
        // Окна других программ в отчете не перечисляются.
        public static OverlayInfo Find()
        {
            Dpi();
            OverlayInfo r = new OverlayInfo();
            if (glowPid == 0) return null;
            List<StripInfo> strips = new List<StripInfo>();
            IntPtr main = pad == null ? IntPtr.Zero : padHandle;
            bool below = false;
            // EnumWindows идет сверху вниз, поэтому все до окна теста лежит выше него.
            Native.EnumWindows(delegate(IntPtr h, IntPtr l)
            {
                if (h == main) { below = true; return true; }
                uint pid;
                Native.GetWindowThreadProcessId(h, out pid);
                if (pid != glowPid) return true;
                if (ClassOf(h) == OwnerClass) { r.Owner = h; return true; }
                int style = Native.GetWindowLong(h, -20);
                if ((style & 0x80020) != 0x80020) return true;
                Native.RECT b;
                Native.GetWindowRect(h, out b);
                StripInfo s = new StripInfo();
                s.Handle = h; s.Style = style; s.AbovePad = !below; s.Visible = Native.IsWindowVisible(h);
                s.X = b.Left; s.Y = b.Top; s.Width = b.Right - b.Left; s.Height = b.Bottom - b.Top;
                s.Monitor = MonitorOf(b.Left + s.Width / 2, b.Top + s.Height / 2);
                strips.Add(s);
                return true;
            }, IntPtr.Zero);
            if (r.Owner == IntPtr.Zero) return null;
            r.Strips = strips.ToArray();
            r.Style = -1;
            r.AbovePad = true;
            r.InAltTab = AltTabRule(r.Owner);
            foreach (StripInfo s in strips)
            {
                if (AltTabRule(s.Handle)) r.InAltTab = true;
                if (s.Monitor != current) continue;
                r.Count++;
                r.Style &= s.Style;
                if (!s.Visible) continue;
                r.Shown++;
                if (!s.AbovePad) r.AbovePad = false;
            }
            r.Visible = r.Shown > 0;
            return r;
        }

        // Видимые полосы на экране теста в координатах окна теста: левый, верхний, ширина, высота.
        public static int[][] Zones()
        {
            OverlayInfo i = Find();
            List<int[]> r = new List<int[]>();
            if (i != null) foreach (StripInfo s in i.Strips)
                if (s.Visible && s.Monitor == current) r.Add(new int[] { s.X - work.X, s.Y - work.Y, s.Width, s.Height });
            return r.ToArray();
        }

        static int MonitorOf(int x, int y)
        {
            for (int i = 0; i < screens.Length; i++)
            {
                MonitorData m = screens[i];
                if (x >= m.X && y >= m.Y && x < m.X + m.Width && y < m.Y + m.Height) return i;
            }
            return -1;
        }

        // Видимые полосы на экране с этим номером.
        public static int ShownOn(int screen)
        {
            OverlayInfo i = Find();
            int n = 0;
            if (i != null) foreach (StripInfo s in i.Strips) if (s.Visible && s.Monitor == screen) n++;
            return n;
        }

        // Ждет, пока на экране станет видно или не видно гирлянды. false, если не дождались.
        public static bool WaitShown(int screen, bool shown, int milliseconds)
        {
            DateTime end = DateTime.UtcNow.AddMilliseconds(milliseconds);
            while (true)
            {
                Check();
                if ((ShownOn(screen) > 0) == shown) return true;
                if (DateTime.UtcNow > end) return false;
                Thread.Sleep(50);
            }
        }

        // Полосы должны лежать внутри экрана вплотную к краям рабочей области и не накрывать друг друга. null, если все верно.
        public static string Geometry(int screen)
        {
            Screens();
            OverlayInfo i = Find();
            if (i == null) return "окон Glowrim нет";
            if (screen >= screens.Length) return "экрана нет";
            MonitorData m = screens[screen];
            Rectangle area = new Rectangle(m.WorkX, m.WorkY, m.WorkWidth, m.WorkHeight), all = Rectangle.Empty;
            List<Rectangle> list = new List<Rectangle>();
            foreach (StripInfo s in i.Strips)
            {
                if (!s.Visible) continue;
                if (s.Monitor == -1) return "полоса вне всех экранов: " + s.X + ";" + s.Y;
                if (s.Monitor != screen) continue;
                Rectangle q = new Rectangle(s.X, s.Y, s.Width, s.Height);
                if (!new Rectangle(m.X, m.Y, m.Width, m.Height).Contains(q)) return "полоса " + q + " выходит за экран";
                foreach (Rectangle o in list) if (o.IntersectsWith(q)) return "полосы " + o + " и " + q + " накрывают друг друга";
                list.Add(q);
                all = all.IsEmpty ? q : Rectangle.Union(all, q);
            }
            if (list.Count == 0) return "видимых полос нет";
            if (Math.Abs(all.Left - area.Left) > 1 || Math.Abs(all.Top - area.Top) > 1 || Math.Abs(all.Right - area.Right) > 1 || Math.Abs(all.Bottom - area.Bottom) > 1)
                return "гирлянда занимает " + all + ", рабочая область " + area;
            return null;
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

        // Отдельный профиль: настройки человека тест не видит и не меняет.
        public static string Profile;
        static readonly Dictionary<string, string> chosen = new Dictionary<string, string>();

        public static string Arguments(string option) { return "--profile \"" + Profile + "\"" + (option == "" ? "" : " " + option); }

        // Записывает настройки в тестовый профиль: "model=0;mode=3". Остальное сохраняется с прошлого раза.
        public static void Store(string changes)
        {
            if (chosen.Count == 0)
                foreach (string d in "welcomed=true;language=1;snow=false;dimAtCursor=false;enabled=true;brightness=1;hotkeyKey=0".Split(';')) Remember(d);
            foreach (string c in changes.Split(';')) Remember(c);
            StringBuilder b = new StringBuilder("{\n  \"app\": \"Glowrim\",\n  \"format\": 1");
            foreach (KeyValuePair<string, string> c in chosen) b.Append(",\n  \"" + c.Key + "\": " + c.Value);
            Directory.CreateDirectory(Profile);
            File.WriteAllText(Path.Combine(Profile, "settings.json"), b.Append("\n}\n").ToString(), new UTF8Encoding(false));
        }
        static void Remember(string pair) { string[] p = pair.Split('='); if (p.Length == 2) chosen[p[0]] = p[1]; }

        // То же и сразу в работающую программу. Glowrim сам сохраняет файл через 0,4 с после команды, поэтому сначала ждем.
        public static bool Configure(string changes)
        {
            Pause(500);
            Store(changes);
            return Command(10);
        }

        static int Message(uint message, int w, int l)
        {
            uint pid;
            IntPtr answer, owner = Native.FindWindowW(OwnerClass, null);
            if (owner == IntPtr.Zero) return -1;
            Native.GetWindowThreadProcessId(owner, out pid);
            if (pid != glowPid) return -1;
            if (Native.SendMessageTimeoutW(owner, message, new IntPtr(w), new IntPtr(l), 2, 5000, out answer) == IntPtr.Zero) return -1;
            return (int)answer.ToInt64();
        }

        // 1 ровно, 2 любой живой режим, 3 скрыто на всех экранах
        public static int State() { return Status(0); }
        public static int Frames() { return Status(1); }
        public static int Skipped() { return Status(2); }
        // Status из win/host.hpp: 0 режим, 1 кадры, 2 отказы, 3 окна, 4 лампы, 5 модель, 6 режим света,
        // 7 причина скрытия, 8 экраны, 9 идет ли таймер кадров.
        public static int Status(int what) { return Message(StatusMessage, what, 0); }
        // Command из win/host.hpp: 1 ровно, 2 мерцание, 3 скрыть, 4 выйти, 5 показать, 6 настройки, 10 перечитать файл настроек,
        // 11 модель, 12 режим света, 13 остановить свет (1) или отпустить (0).
        // Гирлянда гаснет и появляется плавно, за четверть секунды.
        public static bool Command(int c) { return Command(c, 0); }
        public static bool Command(int c, int value)
        {
            if (c != 4) Check();
            Native.AllowSetForegroundWindow(glowPid); // человек нажал бы сам, и Windows отдала бы окну Glowrim первое место
            bool ok = Message(ControlMessage, c, value) == 1;
            if (c == 4) return ok;
            Pause(350);
            Settle();
            return ok;
        }
        public static bool Model(int m) { return Command(11, m) && Status(5) == m; }
        public static bool Mode(int m) { return Command(12, m) && Status(6) == m; }
        // Замороженный свет не меняется от кадра к кадру, поэтому снимки на разных фонах сравниваются точно.
        // msg::TestPower: заряд от 0 до 100 без зарядки, 101 зарядка, 255 настоящее состояние.
        // Подставные мониторы, только в тестовом профиле: 0 настоящие, 1-3 части экрана, 4 один экран 3840x2160 с масштабом 200%.
        public static bool Displays(int number) { bool ok = Message(0x801F, number, 0) == 1; Settle(); return ok; }
        public static bool Battery(int percent) { bool ok = Message(0x801E, percent, 0) == 1; Settle(); return ok; }
        public static bool Freeze(bool on) { return Command(13, on ? 1 : 0); }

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
                u.Handles = p.HandleCount;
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
                    var clock = Stopwatch.StartNew();
                    do { if (p.WaitForExit(100)) return true; }
                    while (!Stopped && clock.ElapsedMilliseconds < milliseconds);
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

        public static int[] Ideal(int argb, bool grid) { return Ideal(work.Width, work.Height, argb, grid); }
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
            return root == padHandle || pid == Process.GetCurrentProcess().Id || (glowPid != 0 && pid == glowPid);
        }

        // Окно Glowrim целиком на виду: середина и четыре точки у углов принадлежат ему.
        public static bool OnTop(IntPtr h)
        {
            Native.RECT r;
            if (h == IntPtr.Zero || !Native.GetWindowRect(h, out r)) return false;
            int dx = Math.Min(24, (r.Right - r.Left) / 4), dy = Math.Min(24, (r.Bottom - r.Top) / 4);
            foreach (int[] c in new int[][] { new int[] { (r.Left + r.Right) / 2, (r.Top + r.Bottom) / 2 }, new int[] { r.Left + dx, r.Top + dy }, new int[] { r.Right - dx, r.Top + dy }, new int[] { r.Left + dx, r.Bottom - dy }, new int[] { r.Right - dx, r.Bottom - dy } })
            {
                Native.POINT p = new Native.POINT(); p.X = c[0]; p.Y = c[1];
                if (Native.GetAncestor(Native.WindowFromPoint(p), 2) != h) return false;
            }
            return true;
        }

        // Чужие слои, прозрачные для мыши, например панель видеокарты. Windows не отдает их по координатам,
        // поэтому перебираем все, что лежит выше тестового окна. Кадр с таким слоем в отчет не идет.
        // Исключение: слой, который ничего не рисует. Это проверено до запуска Glowrim, и вне гирлянды в кадре только фон теста.
        static readonly HashSet<string> emptyLayers = new HashSet<string>();
        static readonly System.Runtime.CompilerServices.ConditionalWeakTable<int[], object> stained = new System.Runtime.CompilerServices.ConditionalWeakTable<int[], object>();
        public static bool Stained(int[] data) { object o; return stained.TryGetValue(data, out o); }
        static bool Unknown(List<string> layers) { return layers.Exists(delegate(string k) { return !emptyLayers.Contains(k); }); }

        // До запуска Glowrim. Сколько чужих слоев рисует поверх окна теста; пустые запоминает.
        public static int Layers()
        {
            Clean(true);
            List<string> seen = new List<string>();
            AreaFree(seen);
            bool same = true;
            if (seen.Count > 0)
                foreach (int color in new int[] { -1, -16777216 })
                {
                    Ground(color, false);
                    int[] a = Grab(), b = Ideal(color, false);
                    for (int i = 0; i < a.Length && same; i++) same = Near(Color.FromArgb(a[i]), Color.FromArgb(b[i]));
                }
            if (same) foreach (string k in seen) emptyLayers.Add(k);
            Clean(false);
            return same ? 0 : seen.Count;
        }

        // Текст в середине мешает снимку. На время снимков окно теста становится чистым.
        public static void Clean(bool on) { Ui(delegate { pad.PanelVisible(!on); }); Settle(); }

        static bool AreaFree(List<string> layers)
        {
            Rectangle area = work;
            IntPtr main = padHandle;
            uint own = (uint)Process.GetCurrentProcess().Id;
            for (IntPtr q = Native.GetWindow(main, 0); q != IntPtr.Zero && q != main; q = Native.GetWindow(q, 2))
            {
                Native.RECT r;
                int cloaked;
                uint pid;
                if (!Native.IsWindowVisible(q) || !Native.GetWindowRect(q, out r)) continue;
                if (!area.IntersectsWith(Rectangle.FromLTRB(r.Left, r.Top, r.Right, r.Bottom))) continue;
                if (Native.DwmGetWindowAttribute(q, 14, out cloaked, 4) == 0 && cloaked != 0) continue;
                Native.GetWindowThreadProcessId(q, out pid);
                if ((glowPid != 0 && pid == glowPid) || pid == own) continue;
                if ((Native.GetWindowLong(q, -20) & 0x20) == 0) return false;
                layers.Add(q.ToInt64() + " " + r.Left + " " + r.Top + " " + r.Right + " " + r.Bottom);
            }
            return Ours(work.X + work.Width / 2, work.Y + work.Height / 2) && Ours(work.X + 1, work.Y + 1);
        }

        // Для видео: то же самое без ожидания, из другого потока.
        internal static bool OnlyOurs()
        {
            List<string> layers = new List<string>();
            return pad != null && AreaFree(layers) && !Unknown(layers);
        }

        // Вне текста и окон Glowrim в кадре должен быть только фон теста. Прозрачные чужие слои видно именно тут.
        internal static bool Familiar(Bitmap b)
        {
            List<Rectangle> skip = new List<Rectangle>();
            Rectangle middle = pad.Panel;
            if (pad.PanelShown) skip.Add(middle);
            Native.EnumWindows(delegate(IntPtr h, IntPtr l)
            {
                uint pid;
                Native.RECT q;
                Native.GetWindowThreadProcessId(h, out pid);
                if (pid == glowPid && Native.IsWindowVisible(h) && Native.GetWindowRect(h, out q))
                {
                    // Рамка и тень окна настроек шире самого окна.
                    Rectangle z = Rectangle.FromLTRB(q.Left - work.X, q.Top - work.Y, q.Right - work.X, q.Bottom - work.Y);
                    if ((Native.GetWindowLong(h, -20) & 0x20) == 0) z.Inflate(60, 60);
                    skip.Add(z);
                }
                return true;
            }, IntPtr.Zero);
            double k = (double)work.Width / b.Width;
            Color one = pad.GroundColor;
            for (int y = 6; y < b.Height; y += 12)
                for (int x = 6; x < b.Width; x += 12)
                {
                    int sx = (int)(x * k), sy = (int)(y * k);
                    if (skip.Exists(delegate(Rectangle z) { return z.Contains(sx, sy); })) continue;
                    Color c = b.GetPixel(x, y);
                    if (!Near(c, one) && !Near(c, BigColor)) return false;
                }
            return true;
        }
        static bool Near(Color a, Color b) { return Math.Abs(a.R - b.R) <= 10 && Math.Abs(a.G - b.G) <= 10 && Math.Abs(a.B - b.B) <= 10; }
        static readonly Color BigColor = Color.FromArgb(38, 38, 36);

        // Снимок всего окна теста вместе с гирляндой над ним.
        public static int[] Grab() { return Grab(work.Width, work.Height); }
        static int[] Grab(int w, int h)
        {
            Dpi();
            Check();
            for (int tries = 0; ; tries++)
            {
                List<string> layers = new List<string>();
                if (AreaFree(layers))
                {
                    int[] data;
                    bool odd;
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
                        odd = layers.Count > 0 && !Familiar(b);
                        data = Read(b);
                    }
                    if (AreaFree(layers))
                    {
                        if (odd || Unknown(layers)) stained.Add(data, null);
                        return data;
                    }
                }
                if (tries >= 20) throw new ObstructedException("Поверх тестового окна стоит другое окно, снимок не сделан");
                Check();
                Thread.Sleep(250);
            }
        }

        // Часть снимка: левый, верхний, ширина, высота. То, что вне окна теста, обрезается.
        public static int[] Cut(int[] data, int[] box, out int width)
        {
            Rectangle z = Rectangle.Intersect(new Rectangle(box[0], box[1], box[2], box[3]), new Rectangle(0, 0, work.Width, work.Height));
            width = z.Width;
            int[] r = new int[z.Width * z.Height];
            for (int y = 0; y < z.Height; y++) Array.Copy(data, (z.Y + y) * work.Width + z.X, r, y * z.Width, z.Width);
            if (Stained(data)) stained.Add(r, null);
            return r;
        }

        // Несколько кадров подряд, только полоса height сверху. Время в миллисекундах от первого.
        public static int[][] Series(int height, int count, int delay)
        {
            int[][] r = new int[count][];
            for (int i = 0; i < count; i++) { r[i] = Grab(work.Width, Math.Min(height, work.Height)); Pause(delay); }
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

        // Большой снимок для отчета: уже ширины limit и в JPEG, чтобы архив остался легким.
        public static byte[] Jpeg(int[] data, int w, int h, int limit)
        {
            double k = Math.Min(1.0, (double)limit / w);
            using (Bitmap full = new Bitmap(w, h, PixelFormat.Format32bppRgb))
            using (Bitmap b = new Bitmap(Math.Max(1, (int)(w * k)), Math.Max(1, (int)(h * k)), PixelFormat.Format24bppRgb))
            using (MemoryStream s = new MemoryStream())
            {
                BitmapData d = full.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.WriteOnly, PixelFormat.Format32bppRgb);
                try { for (int y = 0; y < h; y++) Marshal.Copy(data, y * w, new IntPtr(d.Scan0.ToInt64() + (long)y * d.Stride), w); }
                finally { full.UnlockBits(d); }
                using (Graphics g = Graphics.FromImage(b))
                {
                    g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                    g.DrawImage(full, new Rectangle(0, 0, b.Width, b.Height), new Rectangle(0, 0, w, h), GraphicsUnit.Pixel);
                }
                EncoderParameters q = new EncoderParameters(1);
                q.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, 92L);
                b.Save(s, Array.Find(ImageCodecInfo.GetImageEncoders(), delegate(ImageCodecInfo c) { return c.MimeType == "image/jpeg"; }), q);
                return s.ToArray();
            }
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

        // Точка экрана обязана принадлежать окну теста или Glowrim, иначе курсор остается на месте.
        internal static void Point(int x, int y)
        {
            Dpi();
            Check();
            if (!Ours(x, y)) throw new ObstructedException("точка занята чужим окном");
            Send(Mouse(0, x, y, 0));
            Native.GetCursorPos(out lastCursor);
            cursorKnown = true;
            Pause(60);
        }
        internal static void Tap(int x, int y)
        {
            Point(x, y);
            bool swap = Native.GetSystemMetrics(23) != 0;
            Send(Mouse(swap ? 8u : 2u, x, y, 0), Mouse(swap ? 16u : 4u, x, y, 0));
        }
        // Курсор в середину окна теста: там он не гасит огни.
        public static void Rest() { Point(work.X + work.Width / 2, work.Y + work.Height / 2); }
        // То же, когда середину закрывает окно настроек: левый нижний угол, над веткой.
        public static void Rest2() { Point(work.X + work.Width / 6, work.Y + work.Height * 3 / 4); }

        // Сочетание клавиш. modifiers как в Windows: 1 Alt, 2 Ctrl, 4 Shift. Нажатия получает активное окно теста.
        public static void Chord(int modifiers, int key)
        {
            Check();
            List<Native.INPUT> list = new List<Native.INPUT>();
            ushort[] codes = { 0x12, 0x11, 0x10 };
            bool esc = escEnabled;
            if (key == 27) escEnabled = false; // это нажал тест, а не человек
            for (int i = 0; i < 3; i++) if ((modifiers & (1 << i)) != 0) list.Add(Key(codes[i], false));
            list.Add(Key((ushort)key, false));
            list.Add(Key((ushort)key, true));
            for (int i = 2; i >= 0; i--) if ((modifiers & (1 << i)) != 0) list.Add(Key(codes[i], true));
            Send(list.ToArray());
            if (key == 27) { Thread.Sleep(120); escEnabled = esc; }
        }

        // Набор пробелов в пустом окне теста, пять в секунду.
        public static void Type(double seconds)
        {
            Ui(delegate { pad.Activate(); });
            DateTime end = DateTime.UtcNow.AddSeconds(seconds);
            while (DateTime.UtcNow < end) { Check(); Chord(0, 32); Thread.Sleep(200); }
        }

        // Перед каждым действием: Esc не нажат, окно активно, под точкой наше окно, мышь никто не взял.
        static void Guard(int x, int y)
        {
            Rectangle zone = work, middle = pad.Panel;
            middle.Offset(work.Location);
            for (int tries = 0; ; tries++)
            {
                Check();
                if (!zone.Contains(x, y) || middle.Contains(x, y)) throw new ObstructedException("Точка вне тестового окна");
                Native.POINT now;
                Native.GetCursorPos(out now);
                if (cursorKnown && (Math.Abs(now.X - lastCursor.X) > 3 || Math.Abs(now.Y - lastCursor.Y) > 3))
                {
                    UserMoves++;
                    if (UserMoves > 40) throw new ObstructedException("Во время теста мышь двигал человек");
                    lastCursor = now;
                    Pause(700);
                    continue;
                }
                IntPtr f = Native.GetForegroundWindow();
                if (f == padHandle && Ours(x, y)) return;
                if (tries < 8) { Thread.Sleep(150); continue; }
                Resume();
                tries = 0;
            }
        }

        // Вперед вышло чужое окно. Его не закрываем и не двигаем, возвращаем свое поверх и продолжаем.
        static void Resume()
        {
            Pauses++;
            if (Pauses > 5) throw new ObstructedException("Тестовое окно пять раз перекрывали другие окна");
            bool watched = watchFocus;
            watchFocus = false;
            Log("Вперед вышло другое окно, возвращаю окно теста");
            Ui(delegate { pad.TopMost = true; pad.Activate(); });
            Pause(2500);
            Check();
            Ui(delegate { pad.TopMost = false; pad.Activate(); });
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
                if (n % 10 == 9) Pause(30); // Await confirms each event individually.
                if (ok)
                {
                    r.Received++;
                    r.Edges[Edge(x, y)]++;
                    if (where[n] == 0) r.OnBranch++; else if (where[n] == 1) r.OnBulb++; else if (where[n] == 2) r.OnClear++;
                }
                else if (r.FirstMiss == null)
                    r.FirstMiss = "x=" + x + " y=" + y + (where[n] == 0 ? ", ветка" : where[n] == 1 ? ", лампа" : where[n] == 2 ? ", пустое место" : "");
            }
            Require(0);
            return r;
        }

        // Ближайший край: 0 верх, 1 право, 2 низ, 3 лево.
        public static int Edge(int x, int y)
        {
            int[] d = { y, work.Width - 1 - x, work.Height - 1 - y, x };
            int best = 0;
            for (int i = 1; i < 4; i++) if (d[i] < d[best]) best = i;
            return best;
        }

        // Точки в полосах гирлянды, поровну на каждый край: count точек на край. source берется из снимка.
        public static int[] ByEdge(int[] source, int count)
        {
            Rectangle middle = pad.Panel;
            middle.Inflate(8, 8);
            OverlayInfo i = Find();
            List<Rectangle> zones = new List<Rectangle>();
            foreach (StripInfo s in i.Strips) if (s.Visible && s.Monitor == current) zones.Add(new Rectangle(s.X - work.X, s.Y - work.Y, s.Width, s.Height));
            List<int>[] split = { new List<int>(), new List<int>(), new List<int>(), new List<int>() };
            foreach (int p in source)
            {
                int x = p % work.Width, y = p / work.Width;
                if (middle.Contains(x, y) || !zones.Exists(delegate(Rectangle z) { return z.Contains(x, y); })) continue;
                split[Edge(x, y)].Add(p);
            }
            List<int> r = new List<int>();
            foreach (List<int> e in split) r.AddRange(Pixels.Spread(e.ToArray(), count, work.Width, work.Height, 4, 10));
            return r.ToArray();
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
            int ex = x > work.Width / 2 ? x - 48 : x + 48, ey = y > work.Height / 2 ? y - 24 : y + 24;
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
                second.Bounds = new Rectangle(work.X + work.Width / 3, work.Y + work.Height / 3, 420, 160);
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

        // Окно на весь экран, как видео или игра без рамок. Закрывается вызовом с on = false.
        public static void FullScreen(int screen, bool on)
        {
            MonitorData m = screens[screen];
            Ui(delegate
            {
                if (big != null) { big.Close(); big.Dispose(); big = null; }
                if (!on) { pad.Activate(); return; }
                big = new Form();
                big.Text = "Окно теста на весь экран";
                big.AutoScaleMode = AutoScaleMode.None;
                big.FormBorderStyle = FormBorderStyle.None;
                big.StartPosition = FormStartPosition.Manual;
                big.BackColor = BigColor;
                big.KeyPreview = true;
                big.KeyDown += delegate(object s, KeyEventArgs e) { if (e.KeyCode == Keys.Escape) Escape(); };
                big.Bounds = new Rectangle(m.X, m.Y, m.Width, m.Height);
                big.Show();
                big.Bounds = new Rectangle(m.X, m.Y, m.Width, m.Height);
                big.Activate();
            });
            Thread.Sleep(200);
        }

        // Обычное окно с заголовком, развернутое кнопкой. Гирлянда над ним должна остаться.
        public static void Maximized(int screen, bool on)
        {
            MonitorData m = screens[screen];
            Ui(delegate
            {
                if (big != null) { big.Close(); big.Dispose(); big = null; }
                if (!on) { pad.Activate(); return; }
                big = new Form();
                big.Text = "Окно теста, развернутое";
                big.AutoScaleMode = AutoScaleMode.None;
                big.StartPosition = FormStartPosition.Manual;
                big.Bounds = new Rectangle(m.WorkX + 80, m.WorkY + 80, 600, 400);
                big.Show();
                big.WindowState = FormWindowState.Maximized;
                big.Activate();
            });
            Thread.Sleep(200);
        }

        // Возврат к окну теста, не закрывая полноэкранное, как Alt+Tab из игры.
        public static void FrontPad() { Ui(delegate { pad.Activate(); }); Thread.Sleep(200); }
        public static void FrontBig() { Ui(delegate { if (big != null) big.Activate(); }); Thread.Sleep(200); }

        // Сколько секунд компьютер спал с включения. Считает сама Windows.
        public static double SleptSeconds()
        {
            ulong awake;
            if (!Native.QueryUnbiasedInterruptTime(out awake)) return 0;
            return Native.GetTickCount64() / 1000.0 - awake / 1e7;
        }

        // На время вопроса про сон экран и компьютер могут засыпать как обычно.
        public static void AllowSleep(bool on) { Native.SetThreadExecutionState(on ? 0x80000000u : 0x80000003u); }

        public static string[] Monitors()
        {
            List<string> list = new List<string>();
            foreach (MonitorData m in Screens())
                list.Add(m.Width + "x" + m.Height + ", масштаб " + m.Dpi * 100 / 96 + "%" + (m.Primary ? ", основной" : "")
                    + ", положение " + m.X + ";" + m.Y + ", панель задач занимает " + (m.Width * m.Height - m.WorkWidth * m.WorkHeight) / Math.Max(1, m.Width) + " px высоты");
            return list.ToArray();
        }

        public static bool RemoteSession() { return Native.GetSystemMetrics(0x1000) != 0; }
        // Галочка «Эффекты анимации» в параметрах Windows. Без нее Glowrim держит огни ровными.
        public static bool AnimationsOn()
        {
            int on = 1;
            return !SystemParametersInfoW(0x1042, 0, ref on, 0) || on != 0;
        }
        [DllImport("user32.dll")] static extern bool SystemParametersInfoW(uint action, uint a, ref int value, uint how);
        public static bool HighContrast() { return SystemInformation.HighContrast; }
    }
}
