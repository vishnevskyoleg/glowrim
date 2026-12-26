// Окно настроек, меню у часов и клавиши Glowrim. Человек ничего не нажимает.
// Меню открывается внутри окна теста, поэтому панель задач и другие значки в снимки не попадают.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace GlowrimTest
{
    public class MenuLine
    {
        public string Text;
        public int Id, X, Y;
        public bool Checked, Gray, Line, Sub;
    }

    public static class Panel
    {
        [StructLayout(LayoutKind.Sequential)] struct IconId { public int Size; public IntPtr Window; public uint Id; public Guid Guid; }
        [DllImport("user32.dll")] static extern IntPtr GetDlgItem(IntPtr h, int id);
        [DllImport("user32.dll")] static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr SendMessageTimeoutW(IntPtr h, uint m, IntPtr w, StringBuilder l, uint f, uint ms, out IntPtr r);
        [DllImport("user32.dll")] static extern int GetMenuItemCount(IntPtr m);
        [DllImport("user32.dll")] static extern int GetMenuItemID(IntPtr m, int i);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetMenuStringW(IntPtr m, uint i, StringBuilder s, int n, uint f);
        [DllImport("user32.dll")] static extern uint GetMenuState(IntPtr m, uint i, uint f);
        [DllImport("user32.dll")] static extern bool GetMenuItemRect(IntPtr h, IntPtr m, uint i, out Native.RECT b);
        [DllImport("shell32.dll")] static extern int Shell_NotifyIconGetRect(ref IconId id, out Native.RECT b);

        // ---------- окно настроек ----------

        public static IntPtr Find() { return Harness.OwnWindow("Glowrim.Window"); }

        public static bool Wait(bool open, int milliseconds)
        {
            DateTime end = DateTime.UtcNow.AddMilliseconds(milliseconds);
            while ((Find() != IntPtr.Zero) != open)
            {
                Harness.Checkpoint();
                if (DateTime.UtcNow > end) return false;
                Harness.Pause(50);
            }
            Harness.Pause(300);
            return true;
        }

        static IntPtr Item(int id)
        {
            // Вкладка рисуется не сразу: если под курсором была карточка, Glowrim сначала возвращает прежнюю гирлянду.
            IntPtr h = GetDlgItem(Find(), id);
            for (int n = 0; n < 60 && h == IntPtr.Zero; n++) { Harness.Checkpoint(); Harness.Pause(50); h = GetDlgItem(Find(), id); }
            if (h == IntPtr.Zero) throw new LostException("в окне нет элемента с номером " + id);
            return h;
        }
        static int Send(IntPtr h, uint m, int w, IntPtr l)
        {
            IntPtr r;
            if (Native.SendMessageTimeoutW(h, m, new IntPtr(w), l, 2, 5000, out r) == IntPtr.Zero) throw new LostException("окно Glowrim не отвечает");
            return (int)r.ToInt64();
        }

        public static bool Has(int id) { return GetDlgItem(Find(), id) != IntPtr.Zero; }
        public static void Press(int id) { PostMessageW(Item(id), 0xF5, IntPtr.Zero, IntPtr.Zero); Harness.Pause(500); }
        // Открывает вкладку и ждет ее последний элемент. Возвращает миллисекунды, -1 если не дождались.
        public static int Turn(int tab, int last)
        {
            System.Diagnostics.Stopwatch t = System.Diagnostics.Stopwatch.StartNew();
            PostMessageW(Item(tab), 0xF5, IntPtr.Zero, IntPtr.Zero);
            while (!Has(last)) { if (t.ElapsedMilliseconds > 4000) return -1; Harness.Pause(10); }
            int took = (int)t.ElapsedMilliseconds;
            Harness.Pause(500); // дорисовывается
            return took;
        }
        public static int Lines(int id) { return Send(Item(id), 0x146, 0, IntPtr.Zero); }
        public static int Chosen(int id) { return Send(Item(id), 0x147, 0, IntPtr.Zero); }

        // Как выбор мышью: новая строка списка и сообщение об этом окну.
        public static void Choose(int id, int line)
        {
            IntPtr h = Item(id);
            Send(h, 0x14E, line, IntPtr.Zero);
            Send(Find(), 0x111, id | (1 << 16), h);
            Harness.Pause(500);
        }
        public static void Slide(int id, int value)
        {
            IntPtr h = Item(id);
            Send(h, 0x405, 1, new IntPtr(value));
            Send(Find(), 0x114, 4 | (value << 16), h);
            Send(Find(), 0x114, 8, h);
            Harness.Pause(500);
        }
        public static void Close() { IntPtr h = Find(); if (h != IntPtr.Zero) PostMessageW(h, 0x10, IntPtr.Zero, IntPtr.Zero); Wait(false, 3000); }
        public static string Text(int id)
        {
            IntPtr r;
            StringBuilder s = new StringBuilder(400);
            SendMessageTimeoutW(Item(id), 13, new IntPtr(400), s, 2, 2000, out r);
            return s.ToString();
        }

        // Элементы, у которых текст не помещается по ширине, и элементы за краем окна. Пустая строка, если все в порядке.
        public static string Broken(int[] ids)
        {
            Native.RECT w, r;
            IntPtr window = Find();
            Native.GetWindowRect(window, out w);
            StringBuilder bad = new StringBuilder();
            foreach (int id in ids)
            {
                IntPtr h = GetDlgItem(window, id);
                if (h == IntPtr.Zero) { bad.Append(" нет " + id); continue; }
                Native.GetWindowRect(h, out r);
                if (r.Left < w.Left || r.Right > w.Right || r.Right <= r.Left || r.Bottom <= r.Top) bad.Append(" за краем " + id);
            }
            return bad.ToString().Trim();
        }

        // Щелчок по заголовку: окно выходит вперед, как у человека.
        public static void Front()
        {
            Native.RECT r;
            Native.GetWindowRect(Find(), out r);
            Harness.Tap((r.Left + r.Right) / 2, r.Top + 14);
            Harness.Pause(300);
        }
        public static bool IsFront() { return Native.GetForegroundWindow() == Find(); }
        // Курсор на середину элемента или в угол окна теста, если номера нет.
        public static void Hover(int id)
        {
            Native.RECT r;
            Native.GetWindowRect(Item(id), out r);
            Harness.Point((r.Left + r.Right) / 2, (r.Top + r.Bottom) / 2);
        }

        [DllImport("user32.dll", EntryPoint = "SetWindowPos")] static extern bool Place(IntPtr h, IntPtr after, int x, int y, int w, int t, uint f);
        // Окно на виду целиком. Тест запускал его не мышью, поэтому Windows могла оставить его под окном теста: тогда поднимаем.
        public static bool OnTop(string windowClass)
        {
            for (int n = 0; n < 20; n++)
            {
                IntPtr h = Harness.OwnWindow(windowClass);
                if (Harness.OnTop(h)) return true;
                if (n == 8 && h != IntPtr.Zero) { Place(h, new IntPtr(-1), 0, 0, 0, 0, 0x13); Place(h, new IntPtr(-2), 0, 0, 0, 0, 0x13); }
                Harness.Checkpoint(); Harness.Pause(100);
            }
            return false;
        }

        // Снимок одного окна или меню, в координатах окна теста: левый, верхний, ширина, высота.
        public static int[] Bounds(string windowClass)
        {
            Native.RECT r;
            IntPtr h = Harness.OwnWindow(windowClass);
            if (h == IntPtr.Zero || !Native.GetWindowRect(h, out r)) return null;
            return new int[] { r.Left - Harness.WorkX, r.Top - Harness.WorkY, r.Right - r.Left, r.Bottom - r.Top };
        }

        // Системный вопрос Glowrim поверх окна настроек: сброс, обновления.
        public static bool Asked(int milliseconds)
        {
            for (int n = 0; n < milliseconds / 100; n++) { if (Harness.OwnWindow("#32770") != IntPtr.Zero) return true; Harness.Checkpoint(); Harness.Pause(100); }
            return false;
        }
        // Кнопка вопроса по номеру: 100 подтвердить, 2 отменить.
        public static void Answer(int button) { PostMessageW(Harness.OwnWindow("#32770"), 0x466, new IntPtr(button), IntPtr.Zero); Harness.Pause(600); }

        // ---------- меню у часов ----------

        // 0: Windows знает значок. Где он стоит, не важно.
        public static int IconCode()
        {
            IconId id = new IconId();
            Native.RECT b;
            id.Size = Marshal.SizeOf(typeof(IconId)); id.Window = Native.FindWindowW("Glowrim.Main", null); id.Id = 1;
            return Shell_NotifyIconGetRect(ref id, out b);
        }

        // Как нажатие на значок, но меню встает в указанную точку экрана.
        public static bool OpenMenu(int x, int y)
        {
            Harness.Dpi();
            PostMessageW(Native.FindWindowW("Glowrim.Main", null), 0x8001, new IntPtr((y << 16) | (x & 0xFFFF)), new IntPtr((1 << 16) | 0x7B));
            DateTime end = DateTime.UtcNow.AddSeconds(4);
            while (Harness.OwnWindow("#32768") == IntPtr.Zero) { if (DateTime.UtcNow > end) return false; Harness.Pause(40); }
            Harness.Pause(400);
            return true;
        }

        // Строки самого верхнего открытого меню.
        public static MenuLine[] Menu()
        {
            Harness.Dpi();
            IntPtr m, h = Harness.OwnWindow("#32768");
            List<MenuLine> list = new List<MenuLine>();
            if (h == IntPtr.Zero || Native.SendMessageTimeoutW(h, 0x1E1, IntPtr.Zero, IntPtr.Zero, 2, 2000, out m) == IntPtr.Zero) return list.ToArray();
            for (int i = 0; i < GetMenuItemCount(m); i++)
            {
                StringBuilder s = new StringBuilder(200);
                Native.RECT b;
                GetMenuStringW(m, (uint)i, s, 200, 0x400);
                uint f = GetMenuState(m, (uint)i, 0x400);
                GetMenuItemRect(IntPtr.Zero, m, (uint)i, out b);
                MenuLine l = new MenuLine();
                l.Text = s.ToString(); l.Id = GetMenuItemID(m, i); l.X = (b.Left + b.Right) / 2; l.Y = (b.Top + b.Bottom) / 2;
                l.Sub = (f & 0x10) != 0; l.Line = !l.Sub && (f & 0x800) != 0; l.Checked = !l.Sub && (f & 8) != 0; l.Gray = !l.Sub && (f & 3) != 0;
                list.Add(l);
            }
            return list.ToArray();
        }
        public static void Pick(MenuLine l) { Harness.Tap(l.X, l.Y); Harness.Pause(500); }
        public static void CloseMenu()
        {
            for (int i = 0; i < 4 && Harness.OwnWindow("#32768") != IntPtr.Zero; i++) { Harness.Chord(0, 27); Harness.Pause(200); }
        }
    }
}
