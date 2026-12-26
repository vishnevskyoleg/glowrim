# Значок и меню у часов настоящими нажатиями мыши: состав, Esc, спрятать, показать, настройки, выход.
# Нужны Windows, рабочий стол с Проводником и PowerShell 7. Мышь двигается по всему экрану.
# pwsh windows/tests/tray.ps1 -Exe <Glowrim.exe> -Out <папка для снимков и таблицы>
param([string]$Exe, [string]$Out)
$ErrorActionPreference = 'Stop'
$Exe = (Resolve-Path -LiteralPath $Exe).ProviderPath
[void](New-Item -ItemType Directory -Force -Path $Out)
$Out = (Resolve-Path -LiteralPath $Out).ProviderPath
Add-Type -AssemblyName System.Drawing, System.Windows.Forms, UIAutomationClient, UIAutomationTypes
Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text; using System.Threading;
public class Item { public string Text; public bool Checked, Line; public int X, Y; }
public static class Tray {
    delegate bool Proc(IntPtr h, IntPtr l);
    [StructLayout(LayoutKind.Sequential)] public struct Box { public int L, T, R, B; }
    [StructLayout(LayoutKind.Sequential)] struct IconId { public int Size; public IntPtr Window; public uint Id; public Guid Guid; }
    [DllImport("shell32.dll")] static extern int Shell_NotifyIconGetRect(ref IconId id, out Box b);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindowW(string c, string t);
    [DllImport("user32.dll")] static extern bool EnumWindows(Proc p, IntPtr l);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr SendMessageTimeoutW(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint ms, out IntPtr r);
    [DllImport("user32.dll")] static extern int GetMenuItemCount(IntPtr m);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetMenuStringW(IntPtr m, uint i, StringBuilder s, int n, uint f);
    [DllImport("user32.dll")] static extern uint GetMenuState(IntPtr m, uint i, uint f);
    [DllImport("user32.dll")] static extern bool GetMenuItemRect(IntPtr h, IntPtr m, uint i, out Box b);
    [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] static extern void mouse_event(uint f, uint x, uint y, uint d, UIntPtr e);
    [DllImport("user32.dll")] static extern void keybd_event(byte k, byte s, uint f, UIntPtr e);
    [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr c);
    public static void Dpi() { SetThreadDpiAwarenessContext(new IntPtr(-4)); }
    public static IntPtr Owner() { return FindWindowW("Glowrim.Main", null); }
    // 1 ровно, 2 живой свет, 3 скрыто, -1 нет ответа
    public static int State() {
        IntPtr r; Dpi();
        return SendMessageTimeoutW(Owner(), 0x8003, IntPtr.Zero, IntPtr.Zero, 2, 2000, out r) == IntPtr.Zero ? -1 : (int)r;
    }
    public static int[] IconRect() {
        IconId id = new IconId(); id.Size = Marshal.SizeOf(typeof(IconId)); id.Window = Owner(); id.Id = 1;
        Box b; Dpi(); int hr = Shell_NotifyIconGetRect(ref id, out b);
        return new int[] { hr, b.L, b.T, b.R, b.B };
    }
    static IntPtr Window(int pid, string name) {
        IntPtr found = IntPtr.Zero;
        EnumWindows(delegate(IntPtr h, IntPtr l) {
            uint p; GetWindowThreadProcessId(h, out p);
            StringBuilder s = new StringBuilder(64); GetClassNameW(h, s, 64);
            if (p != pid || !IsWindowVisible(h) || s.ToString() != name) return true;
            found = h; return false;
        }, IntPtr.Zero);
        return found;
    }
    public static bool BranchVisible(int pid) { return Window(pid, "Glowrim.Overlay") != IntPtr.Zero; }
    public static bool SettingsOpen(int pid) { return Window(pid, "Glowrim.Window") != IntPtr.Zero; }
    public static bool MenuOpen(int pid) { return Window(pid, "#32768") != IntPtr.Zero; }
    public static Item[] Menu(int pid) {
        Dpi();
        IntPtr m; IntPtr h = Window(pid, "#32768");
        if (h == IntPtr.Zero || SendMessageTimeoutW(h, 0x1E1, IntPtr.Zero, IntPtr.Zero, 2, 2000, out m) == IntPtr.Zero) return new Item[0];
        List<Item> list = new List<Item>();
        for (uint i = 0; i < GetMenuItemCount(m); i++) {
            StringBuilder s = new StringBuilder(200); GetMenuStringW(m, i, s, 200, 0x400);
            // A submenu (0x10) has its number of lines in the high byte: eight of them look like a separator.
            uint f = GetMenuState(m, i, 0x400); Box b; GetMenuItemRect(IntPtr.Zero, m, i, out b);
            list.Add(new Item { Text = s.ToString().Split('\t')[0], Checked = (f & 0x18) == 8, Line = (f & 0x810) == 0x800, X = (b.L + b.R) / 2, Y = (b.T + b.B) / 2 });
        }
        return list.ToArray();
    }
    [StructLayout(LayoutKind.Sequential)] struct Point { public int X, Y; }
    [DllImport("user32.dll")] static extern bool GetCursorPos(out Point point);
    public static void Move(int x, int y) { Dpi(); SetCursorPos(x, y); }
    public static void Click(int x, int y, bool right) {
        Move(x, y); Thread.Sleep(150);
        PressAt(x, y, right);
    }
    public static void PressAt(int x, int y, bool right) {
        Point p;
        if (!GetCursorPos(out p) || p.X != x || p.Y != y) throw new InvalidOperationException("Pointer moved before click");
        mouse_event(right ? 8u : 2u, 0, 0, 0, UIntPtr.Zero); Thread.Sleep(40); mouse_event(right ? 16u : 4u, 0, 0, 0, UIntPtr.Zero);
    }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr SendMessageTimeoutW(IntPtr h, uint m, IntPtr w, string l, uint f, uint ms, out IntPtr r);
    // То же сообщение рассылают Параметры Windows, когда человек меняет тему.
    public static void ThemeChanged() { IntPtr r; SendMessageTimeoutW(new IntPtr(0xFFFF), 0x1A, IntPtr.Zero, "ImmersiveColorSet", 2, 2000, out r); }
    public static void Esc() { keybd_event(27, 0, 0, UIntPtr.Zero); keybd_event(27, 0, 2, UIntPtr.Zero); }
}
'@
[Tray]::Dpi()

function Wait-For([scriptblock]$what, [int]$ms = 3000) {
    $end = (Get-Date).AddMilliseconds($ms)
    do { if (& $what) { return $true }; Start-Sleep -Milliseconds 60 } while ((Get-Date) -lt $end)
    return $false
}
function Save-Screen([string]$name) {
    $s = [Windows.Forms.SystemInformation]::VirtualScreen
    $b = [Drawing.Bitmap]::new($s.Width, $s.Height); $g = [Drawing.Graphics]::FromImage($b)
    try { $g.CopyFromScreen($s.Location, [Drawing.Point]::Empty, $s.Size); $b.Save((Join-Path $Out "$name.png")) } finally { $g.Dispose(); $b.Dispose() }
}
# Кнопки панели задач и окна скрытых значков, какими их видит человек.
function Get-Buttons {
    $A = [Windows.Automation.AutomationElement]
    $kind = [Windows.Automation.PropertyCondition]::new($A::ControlTypeProperty, [Windows.Automation.ControlType]::Button)
    $shell = @((Get-Process explorer -ErrorAction SilentlyContinue).Id)
    foreach ($w in $A::RootElement.FindAll('Children', [Windows.Automation.Condition]::TrueCondition)) {
        if ($w.Current.ProcessId -notin $shell -or $w.Current.ClassName -in 'Progman', 'WorkerW') { continue }
        foreach ($b in $w.FindAll('Descendants', $kind)) {
            $r = $b.Current.BoundingRectangle
            if ($b.Current.IsOffscreen -or $r.IsEmpty -or $r.Width -lt 1) { continue }
            @{ owner = $w.Current.ProcessId; window = $w.Current.ClassName; name = $b.Current.Name; id = $b.Current.AutomationId; x = [int]($r.X + $r.Width / 2); y = [int]($r.Y + $r.Height / 2) }
        }
    }
}
# Explorer exposes a button before its flyout has reached the final position.
# Hit-test the current pointer target, including a possible child of the button.
function Test-IconPoint($button) {
    try {
        $point = [Windows.Point]::new($button.x, $button.y)
        $node = [Windows.Automation.AutomationElement]::FromPoint($point)
        for ($i = 0; $node -and $i -lt 6; $i++) {
            $item = $node.Current
            if ($item.ProcessId -ne $button.owner) { return $false }
            if ($item.ControlType -eq [Windows.Automation.ControlType]::Button) {
                return $item.Name -eq $button.name -and $item.IsEnabled -and -not $item.IsOffscreen -and $item.BoundingRectangle.Contains($point)
            }
            $node = [Windows.Automation.TreeWalker]::RawViewWalker.GetParent($node)
        }
    } catch [Windows.Automation.ElementNotAvailableException] { return $false }
    return $false
}
function Press-GlowrimIcon([bool]$right) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $last = ''; $stableAt = 0; $trace = @()
    while ($clock.ElapsedMilliseconds -lt 4000) {
        $buttons = @(Get-Buttons | Where-Object { $_.name -like 'Glowrim*' })
        if ($buttons.Count -eq 1) {
            $b = $buttons[0]
            $key = "$($b.window) $($b.x),$($b.y)"
            if ($last -ne $key) {
                $last = $key
                $trace += $key
                [Tray]::Move($b.x, $b.y)
                $stableAt = $clock.ElapsedMilliseconds
            } elseif ($clock.ElapsedMilliseconds - $stableAt -ge 200 -and (Test-IconPoint $b)) {
                [Tray]::PressAt($b.x, $b.y, $right)
                Write-Host "  Tray hit: $($trace -join ' -> '), right=$right"
                return
            }
        } else { $last = '' }
        Start-Sleep -Milliseconds 60
    }
    Save-Screen 'tray-no-target'
    throw "Нет устойчивой точки на значке Glowrim. $($trace -join ' -> ')"
}
$script:how = ''
function Open-Menu([bool]$right) {
    # После выбора пункта окно скрытых значков закрывается не сразу, и нажатие в этот миг уйдет мимо.
    # После Esc оно остается открытым, тогда значок в нем можно нажимать.
    $was = 'значок виден сразу'
    if (-not (Wait-For { -not @(Get-Buttons | Where-Object { $_.name -like 'Glowrim*' -and $_.window -ne 'Shell_TrayWnd' }).Count } 2000)) { $was = 'окно скрытых значков уже открыто' }
    Start-Sleep -Milliseconds 300
    $icon = @(Get-Buttons | Where-Object { $_.name -like 'Glowrim*' })
    $script:how = $was
    if (-not $icon.Count) {
        $arrow = @(Get-Buttons | Where-Object { $_.name -match 'hidden icons|скрытые значки' -or $_.id -eq 'SystemTrayIcon' -and $_.name -match 'Show|Hidden' })
        if (-not $arrow.Count) { throw 'ни значка Glowrim, ни стрелки скрытых значков на панели задач нет' }
        [Tray]::Click($arrow[0].x, $arrow[0].y, $false)
        $script:how = 'значок под стрелкой'
    }
    Press-GlowrimIcon $right
    if (-not (Wait-For { [Tray]::MenuOpen($glow.Id) })) { Save-Screen 'tray-no-menu'; throw "нажатие на значок не открыло меню, $how" }
    Start-Sleep -Milliseconds 250
    return [Tray]::Menu($glow.Id)
}
function Select-Item([string]$text, [bool]$right = $false) {
    $item = @(Open-Menu $right | Where-Object { $_.Text -eq $text })
    if (-not $item.Count) { throw "в меню нет пункта $text" }
    [Tray]::Click($item[0].X, $item[0].Y, $false)
}
function Assert-State([int]$state, [bool]$visible) {
    if (-not (Wait-For { [Tray]::State() -eq $state -and [Tray]::BranchVisible($glow.Id) -eq $visible })) { throw "режим $([Tray]::State()) вместо $state, ветка видна: $([Tray]::BranchVisible($glow.Id))" }
}

# Средняя яркость строки меню на экране, от 0 до 1.
function Get-MenuLight {
    $first = @(Open-Menu $true)[0]
    $b = [Drawing.Bitmap]::new(80, 10); $g = [Drawing.Graphics]::FromImage($b); $sum = 0.0
    try {
        $g.CopyFromScreen($first.X - 40, $first.Y - 5, 0, 0, $b.Size)
        for ($y = 0; $y -lt 10; $y++) { for ($x = 0; $x -lt 80; $x++) { $sum += $b.GetPixel($x, $y).GetBrightness() } }
    } finally { $g.Dispose(); $b.Dispose() }
    [Tray]::Esc(); [void](Wait-For { -not [Tray]::MenuOpen($glow.Id) })
    $sum / 800
}
function Set-LightTheme([int]$light) { Set-ItemProperty $themeKey AppsUseLightTheme $light -Type DWord; [Tray]::ThemeChanged(); Start-Sleep -Milliseconds 700 }
$themeKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
if (-not (Test-Path $themeKey)) { [void](New-Item $themeKey -Force) }
$oldTheme = (Get-ItemProperty $themeKey -ErrorAction SilentlyContinue).AppsUseLightTheme
Set-LightTheme 1

$rows = @(); $bad = 0
function Step([string]$name, [scriptblock]$body) {
    try { $status = 'прошло'; $text = "$(& $body)" }
    catch { $status = 'не прошло'; $text = $_.Exception.Message; $script:bad++; [Tray]::Esc(); Start-Sleep -Milliseconds 300 }
    $script:rows += "| $name | $status | $text |"
    Write-Host "[$status] $name. $text"
}

$folder = Join-Path $Out 'profile'; [void](New-Item -ItemType Directory -Force -Path $folder)
[IO.File]::WriteAllText((Join-Path $folder 'settings.json'), '{"app":"Glowrim","format":1,"model":2,"mode":3,"language":2,"welcomed":true,"dimAtCursor":false}')
$glow = Start-Process -FilePath $Exe -ArgumentList '--profile', "`"$folder`"", '--background' -PassThru
[void]$glow.Handle # без этого код выхода потеряется
try {
    Step 'Значок у часов' {
        if (-not (Wait-For { [Tray]::State() -eq 2 } 15000)) { throw 'Glowrim не запустился' }
        # Проводник показывает новый значок не сразу.
        if (-not (Wait-For { [Tray]::IconRect()[0] -eq 0 } 15000)) { throw ('Windows не знает значка, код 0x{0:X8}' -f [Tray]::IconRect()[0]) }
        'Windows зарегистрировала значок'
    }
    foreach ($b in Get-Buttons) { Write-Host "  $($b.window) | $($b.id) | $($b.name) | $($b.x);$($b.y)" }
    Step 'Меню' {
        $m = Open-Menu $true
        Save-Screen 'tray-menu'
        $text = @($m | ForEach-Object { if ($_.Line) { '-' } else { $_.Text + $(if ($_.Checked) { '*' }) } }) -join ', '
        $lost = @('Hide lights', 'Hide for 1 hour', 'Hide until morning', 'Pattern', 'Settings', 'Check for updates', 'Exit' | Where-Object { $text -notmatch $_ })
        if ($lost.Count) { throw "нет пунктов $($lost -join ', '). Есть: $text" }
        "$how, пункты: $text"
    }
    Step 'Esc закрывает меню без изменений' {
        [Tray]::Esc()
        if (-not (Wait-For { -not [Tray]::MenuOpen($glow.Id) })) { throw 'меню осталось' }
        Assert-State 2 $true; 'гирлянда на месте'
    }
    Step 'Спрятать' { Select-Item 'Hide lights'; Assert-State 3 $false; 'гирлянда исчезла' }
    Step 'Показать' { Select-Item 'Show lights' $true; Assert-State 2 $true; 'гирлянда вернулась' }
    Step 'Настройки' {
        Select-Item 'Settings…'
        if (-not (Wait-For { [Tray]::SettingsOpen($glow.Id) })) { throw 'окно не открылось' }
        [Tray]::Esc()
        if (-not (Wait-For { -not [Tray]::SettingsOpen($glow.Id) })) { throw 'Esc не закрыл окно' }
        'окно открылось, Esc его закрыл'
    }
    Step 'Меню меняет тему вместе с Windows' {
        $light = Get-MenuLight; Set-LightTheme 0; $dark = Get-MenuLight; Set-LightTheme 1; $again = Get-MenuLight
        $all = 'яркость {0:N2}, в темной теме {1:N2}, снова в светлой {2:N2}' -f $light, $dark, $again
        if ($light -lt 0.6 -or $dark -gt 0.45 -or $again -lt 0.6) { throw $all }
        $all
    }
    Step 'Выход' {
        Select-Item 'Exit'
        if (-not $glow.WaitForExit(5000)) { throw 'процесс не закрылся за 5 секунд' }
        if ($glow.ExitCode -ne 0) { throw "код $($glow.ExitCode)" }
        if (@(Get-Buttons | Where-Object { $_.name -like 'Glowrim*' }).Count) { throw 'значок остался' }
        'процесс закрылся, код 0, значка нет'
    }
} finally {
    if (-not $glow.HasExited) { $glow.Kill() }
    if ($null -eq $oldTheme) { Remove-ItemProperty $themeKey AppsUseLightTheme -ErrorAction SilentlyContinue } else { Set-ItemProperty $themeKey AppsUseLightTheme $oldTheme -Type DWord }
    $head = '### Значок и меню у часов на раннере', '', '| Проверка | Итог | Подробности |', '|---|---|---|'
    [IO.File]::WriteAllLines((Join-Path $Out 'tray.md'), [string[]]($head + $rows))
}
if ($bad) { "Не прошло: $bad"; exit 1 }
exit 0
