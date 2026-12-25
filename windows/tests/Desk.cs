// Только для раннера GitHub: меняет разрешение и масштаб экрана, читает время DWM и список окон.
// В архив для людей этот файл не входит.
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text;

public static class Desk
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct DEVMODE
    {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public ushort dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra;
        public uint dmFields;
        public int dmPositionX, dmPositionY;
        public uint dmDisplayOrientation, dmDisplayFixedOutput;
        public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public ushort dmLogPixels;
        public uint dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
        public uint dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight;
    }
    [StructLayout(LayoutKind.Sequential)] struct LUID { public uint Low; public int High; }
    [StructLayout(LayoutKind.Sequential)] struct HEADER { public int type; public uint size; public LUID adapter; public uint id; }
    [StructLayout(LayoutKind.Sequential)] struct SCALEGET { public HEADER h; public int min, cur, max; }
    [StructLayout(LayoutKind.Sequential)] struct SCALESET { public HEADER h; public int rel; }

    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplaySettingsW(string d, int n, ref DEVMODE m);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int ChangeDisplaySettingsW(ref DEVMODE m, uint f);
    [DllImport("user32.dll")] static extern int GetDisplayConfigBufferSizes(uint f, out uint paths, out uint modes);
    [DllImport("user32.dll")] static extern int QueryDisplayConfig(uint f, ref uint paths, byte[] p, ref uint modes, byte[] m, IntPtr t);
    [DllImport("user32.dll")] static extern int DisplayConfigGetDeviceInfo(ref SCALEGET s);
    [DllImport("user32.dll")] static extern int DisplayConfigSetDeviceInfo(ref SCALESET s);

    static readonly int[] Scales = { 100, 125, 150, 175, 200, 225, 250, 300, 350, 400, 450, 500 };

    static DEVMODE New() { DEVMODE m = new DEVMODE(); m.dmSize = (ushort)Marshal.SizeOf(typeof(DEVMODE)); return m; }

    public static string[] Modes()
    {
        List<string> list = new List<string>();
        DEVMODE m = New();
        for (int i = 0; EnumDisplaySettingsW(null, i, ref m); i++)
        {
            string s = m.dmPelsWidth + "x" + m.dmPelsHeight;
            if (!list.Contains(s)) list.Add(s);
        }
        return list.ToArray();
    }

    public static string Mode()
    {
        DEVMODE m = New();
        EnumDisplaySettingsW(null, -1, ref m);
        return m.dmPelsWidth + "x" + m.dmPelsHeight;
    }

    // 0 удалось. Другие числа вернула Windows.
    public static int SetMode(int w, int h)
    {
        DEVMODE m = New();
        EnumDisplaySettingsW(null, -1, ref m);
        m.dmPelsWidth = (uint)w; m.dmPelsHeight = (uint)h; m.dmFields = 0x80000 | 0x100000;
        return ChangeDisplaySettingsW(ref m, 0);
    }

    // Источник первого активного экрана: адаптер и номер лежат в начале DISPLAYCONFIG_PATH_INFO.
    static bool Source(out LUID adapter, out uint id)
    {
        adapter = new LUID(); id = 0;
        uint paths, modes;
        if (GetDisplayConfigBufferSizes(2, out paths, out modes) != 0 || paths == 0) return false;
        byte[] p = new byte[paths * 72], m = new byte[modes * 64];
        if (QueryDisplayConfig(2, ref paths, p, ref modes, m, IntPtr.Zero) != 0 || paths == 0) return false;
        adapter.Low = BitConverter.ToUInt32(p, 0); adapter.High = BitConverter.ToInt32(p, 4); id = BitConverter.ToUInt32(p, 8);
        return true;
    }

    // Масштаб меняется тем же вызовом, что и в «Параметрах». В документации его нет, поэтому сбой не считаем ошибкой Glowrim.
    public static string SetScale(int percent)
    {
        SCALEGET g = new SCALEGET();
        if (!Source(out g.h.adapter, out g.h.id)) return "Windows не отдала список экранов";
        g.h.type = -3; g.h.size = (uint)Marshal.SizeOf(typeof(SCALEGET));
        int e = DisplayConfigGetDeviceInfo(ref g);
        if (e != 0) return "масштаб не читается, код " + e;
        int at = Array.IndexOf(Scales, percent), recommended = -g.min;
        if (at < 0 || at - recommended < g.min || at - recommended > g.max)
            return "масштаб " + percent + "% недоступен, есть до " + Scales[Math.Min(Scales.Length - 1, recommended + g.max)] + "%";
        SCALESET s = new SCALESET();
        s.h = g.h; s.h.type = -4; s.h.size = (uint)Marshal.SizeOf(typeof(SCALESET)); s.rel = at - recommended;
        e = DisplayConfigSetDeviceInfo(ref s);
        return e == 0 ? "" : "масштаб не меняется, код " + e;
    }

    // «Эффекты анимации» в параметрах Windows. Без записи в профиль, только до выхода из системы.
    [DllImport("user32.dll")] static extern bool SystemParametersInfoW(uint a, uint b, IntPtr v, uint f);
    public static bool Animations(bool on) { return SystemParametersInfoW(0x1043, 0, new IntPtr(on ? 1 : 0), 2); }

    [StructLayout(LayoutKind.Sequential)]
    struct APPBARDATA { public uint size; public IntPtr window; public uint message, edge; public int l, t, r, b; public IntPtr data; }
    [DllImport("shell32.dll")] static extern IntPtr SHAppBarMessage(uint m, ref APPBARDATA d);
    [DllImport("user32.dll")] static extern void keybd_event(byte k, byte s, uint f, UIntPtr e);

    // Автоскрытие панели задач, как галочка в «Параметрах».
    public static void AutoHide(bool on)
    {
        APPBARDATA d = new APPBARDATA();
        d.size = (uint)Marshal.SizeOf(typeof(APPBARDATA)); d.data = new IntPtr(on ? 1 : 0);
        SHAppBarMessage(10, ref d);
    }

    // Win+D: показать рабочий стол, второй раз вернуть окна.
    public static void ShowDesktop()
    {
        keybd_event(0x5B, 0, 0, UIntPtr.Zero); keybd_event(0x44, 0, 0, UIntPtr.Zero);
        keybd_event(0x44, 0, 2, UIntPtr.Zero); keybd_event(0x5B, 0, 2, UIntPtr.Zero);
    }

    [StructLayout(LayoutKind.Sequential)] public struct Box { public int L, T, R, B; }
    [DllImport("user32.dll")] static extern IntPtr GetTopWindow(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint what);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern int GetWindowLongW(IntPtr h, int i);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out Box b);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int t, uint f);
    [DllImport("user32.dll", EntryPoint = "SystemParametersInfoW")] static extern bool Area(uint a, uint b, ref Box v, uint f);

    // Порядок окон сверху вниз: панель задач обязана быть выше всех видимых полос. null, если все верно.
    public static string TaskbarOrder()
    {
        bool bar = false; int strips = 0;
        for (IntPtr h = GetTopWindow(IntPtr.Zero); h != IntPtr.Zero; h = GetWindow(h, 2))
        {
            StringBuilder s = new StringBuilder(64);
            GetClassNameW(h, s, 64);
            if (s.ToString() == "Shell_TrayWnd") bar = true;
            if (s.ToString() != "Glowrim.Overlay" || !IsWindowVisible(h)) continue;
            strips++;
            if (!bar) return "полоса выше панели задач";
            if ((GetWindowLongW(h, -20) & 8) == 0) return "полоса потеряла место поверх окон";
        }
        return strips == 0 ? "полос нет" : bar ? null : "панели задач нет";
    }

    // Так Windows сдвигает окна, когда отключают экран. Полоса обязана остаться на месте.
    public static bool StaysPut(IntPtr h)
    {
        Box a, b;
        GetWindowRect(h, out a);
        SetWindowPos(h, IntPtr.Zero, 100, 100, 0, 0, 0x15);
        GetWindowRect(h, out b);
        return a.L == b.L && a.T == b.T && a.R == b.R && a.B == b.B;
    }

    public static Box WorkArea() { Box b = new Box(); Area(0x30, 0, ref b, 0); return b; }
    public static bool SetWorkArea(Box b) { return Area(0x2F, 0, ref b, 2); }
}
