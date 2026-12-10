<# :
@echo off
rem Audio Enhancements Toggle v0.2.0 - Ctrl+Alt+E switches "Audio enhancements" of the default playback device.
rem Run once to install (asks for admin once). Run again to uninstall.
net session >nul 2>&1 || (powershell -NoProfile -Command "Start-Process -Verb RunAs -FilePath '%~f0'" & exit /b)
powershell -NoProfile -ExecutionPolicy Bypass -Command "iex (gc -LiteralPath '%~f0' -Raw -Encoding UTF8)"
exit /b
#>
$version = '0.2.0'
$title = 'Audio Enhancements Toggle'
$name  = 'AudioEnhancementsToggle'
$dir   = Join-Path $env:ProgramFiles $name      # admin-only folder: the program runs elevated
$exe   = Join-Path $dir "$name.exe"
$oldDir = Join-Path $env:LOCALAPPDATA $name     # v0.1.0 leftovers
$oldLnk = Join-Path ([Environment]::GetFolderPath('StartMenu')) "Programs\$title.lnk"
Add-Type -AssemblyName System.Windows.Forms

function Stop-Installed {
    Stop-ScheduledTask -TaskName $name -EA 0
    Get-Process $name -EA 0 | Stop-Process -Force -PassThru | Wait-Process -Timeout 10 -EA 0
}

if ((Test-Path $exe) -and (Get-Item $exe).VersionInfo.FileVersion -eq "$version.0") {
    if ([Windows.Forms.MessageBox]::Show("$title is installed (Ctrl+Alt+E).`n`nUninstall it?", $title, 'YesNo') -eq 'Yes') {
        Stop-Installed
        Unregister-ScheduledTask -TaskName $name -Confirm:$false -EA 0
        Remove-Item $dir -Recurse -Force
        [Windows.Forms.MessageBox]::Show('Uninstalled.', $title) | Out-Null
    }
    return
}

$source = @'
using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Text;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyVersion("VERSION.0")]
[assembly: AssemblyFileVersion("VERSION.0")]

[StructLayout(LayoutKind.Sequential)] public struct PK { public Guid f; public int p; }
[StructLayout(LayoutKind.Explicit, Size = 24)] public struct PV { [FieldOffset(0)] public ushort vt; [FieldOffset(8)] public uint u; }
[ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IMMD { int Activate(ref Guid i, int c, IntPtr p, out IntPtr o); int OpenPropertyStore(int a, out IntPtr s); [PreserveSig] int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id); }
[ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IMMDE { int EnumAudioEndpoints(int f, int m, out IntPtr d); [PreserveSig] int GetDefaultAudioEndpoint(int f, int r, out IMMD d); }
[ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] public class MMDE { }
// IPolicyConfig (undocumented; used by Windows' own sound settings). bFx=1 targets the FxProperties store.
[ComImport, Guid("f8679f50-850a-41cf-9c72-430f290290c8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IPC {
    void GetMixFormat(); void GetDeviceFormat(); void ResetDeviceFormat(); void SetDeviceFormat();
    void GetProcessingPeriod(); void SetProcessingPeriod(); void GetShareMode(); void SetShareMode();
    [PreserveSig] int GetPropertyValue([MarshalAs(UnmanagedType.LPWStr)] string d, int bFx, ref PK k, out PV v);
    [PreserveSig] int SetPropertyValue([MarshalAs(UnmanagedType.LPWStr)] string d, int bFx, ref PK k, ref PV v);
}
[ComImport, Guid("870af99c-171d-4f9e-af0d-e63df40c2bc9")] public class PolicyConfig { }

static class Fx {
    // flips enhancements of the default playback device; returns true if they are now ON
    public static bool Toggle() {
        PK k = new PK { f = new Guid("1da5d803-d492-4edd-8c23-e0c0ffee7f0e"), p = 5 }; // PKEY_AudioEndpoint_Disable_SysFx
        IMMD d; Marshal.ThrowExceptionForHR(((IMMDE)new MMDE()).GetDefaultAudioEndpoint(0, 1, out d));
        string id; Marshal.ThrowExceptionForHR(d.GetId(out id));
        IPC pc = (IPC)new PolicyConfig();
        PV v; pc.GetPropertyValue(id, 1, ref k, out v);
        bool turnOn = v.vt != 0 && v.u != 0;
        PV n = new PV { vt = 19, u = turnOn ? 0u : 1u };
        Marshal.ThrowExceptionForHR(pc.SetPropertyValue(id, 1, ref k, ref n));
        return turnOn;
    }
}

// small Windows 11 style flyout above the taskbar; drawn with GDI (no GPU needed), never takes focus
class Flyout : Form {
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int s);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint f);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);

    readonly Font text = new Font("Segoe UI", 10.5f), bold = new Font("Segoe UI Semibold", 10.5f), icon;
    readonly System.Windows.Forms.Timer timer = new System.Windows.Forms.Timer { Interval = 30 };
    readonly Stopwatch shown = new Stopwatch();
    string label = "Audio enhancements", state = "";
    Color fg, accent;
    float scale;

    public Flyout() {
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual;
        DoubleBuffered = true;
        using (Graphics g = CreateGraphics()) scale = g.DpiX / 96f;
        icon = new Font("Segoe Fluent Icons", 13f);
        if (icon.Name != "Segoe Fluent Icons") icon = new Font("Segoe MDL2 Assets", 13f);
        int round = 2; DwmSetWindowAttribute(Handle, 33, ref round, 4);
        timer.Tick += delegate {
            long ms = shown.ElapsedMilliseconds;
            if (ms > 1650) { timer.Stop(); ShowWindow(Handle, 0); }
            else if (ms > 1400) Opacity = Math.Max(0.0, 0.96 * (1650 - ms) / 250.0);
        };
    }
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams {
        get { CreateParams p = base.CreateParams; p.ExStyle |= 0x08000000 | 0x80 | 0x8; return p; } // no-activate, tool window, topmost
    }

    public void Display(string newState, bool on) {
        object light = Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "SystemUsesLightTheme", 0);
        bool dark = !(light is int && (int)light == 1);
        BackColor = dark ? Color.FromArgb(43, 43, 43) : Color.FromArgb(249, 249, 249);
        fg = dark ? Color.White : Color.FromArgb(26, 26, 26);
        accent = on ? (dark ? Color.FromArgb(76, 194, 255) : Color.FromArgb(0, 95, 184)) : Color.FromArgb(138, 138, 138);
        state = newState;
        Size = new Size(S(70) + TextRenderer.MeasureText(label, text).Width + TextRenderer.MeasureText(state, bold).Width, S(44));
        Rectangle wa = Screen.PrimaryScreen.WorkingArea;
        Opacity = 0.96;
        SetWindowPos(Handle, new IntPtr(-1), wa.Left + (wa.Width - Width) / 2, wa.Bottom - Height - S(48), Width, Height, 0x10 | 0x40);
        Invalidate(); Update();
        shown.Restart(); timer.Start();
    }
    int S(int v) { return (int)(v * scale); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics;
        g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
        TextFormatFlags f = TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding;
        int x = S(16);
        TextRenderer.DrawText(g, "", icon, new Rectangle(x, 0, S(26), Height), accent, f); x += S(32);
        TextRenderer.DrawText(g, label, text, new Rectangle(x, 0, Width, Height), fg, f);
        x += TextRenderer.MeasureText(g, label, text, Size.Empty, f).Width + S(10);
        TextRenderer.DrawText(g, state, bold, new Rectangle(x, 0, Width, Height), accent, f);
    }
}

class HotkeyWindow : NativeWindow {
    [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr h, int id, uint mods, uint vk);
    readonly Flyout flyout = new Flyout();
    readonly System.Windows.Forms.Timer retry = new System.Windows.Forms.Timer { Interval = 1000 };

    public HotkeyWindow() {
        CreateHandle(new CreateParams());
        // retried until the key is free (e.g. another program still holds it right after logon)
        retry.Tick += delegate { if (Register()) retry.Stop(); };
        if (!Register()) retry.Start();
    }
    bool Register() { return RegisterHotKey(Handle, 1, 0x1 | 0x2 | 0x4000, (uint)Keys.E); } // Alt + Ctrl, no auto-repeat
    protected override void WndProc(ref Message m) {
        if (m.Msg == 0x0312) {
            try { bool on = Fx.Toggle(); flyout.Display(on ? "On" : "Off", on); }
            catch (Exception ex) { flyout.Display("Error 0x" + ex.HResult.ToString("X8"), false); }
        }
        base.WndProc(ref m);
    }
}

static class Program {
    [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
    [DllImport("kernel32.dll")] static extern bool SetProcessWorkingSetSizeEx(IntPtr p, IntPtr min, IntPtr max, uint flags);

    [STAThread] static void Main() {
        bool first;
        using (new Mutex(true, "AudioEnhancementsToggle", out first)) {
            if (!first) return;
            SetProcessDPIAware();
            Process me = Process.GetCurrentProcess();
            me.PriorityClass = ProcessPriorityClass.High;
            Thread.CurrentThread.Priority = ThreadPriority.Highest;
            HotkeyWindow w = new HotkeyWindow();
            // keep at least 32 MB resident, so RAM pressure cannot page the program out
            SetProcessWorkingSetSizeEx(me.Handle, new IntPtr(32 << 20), new IntPtr(256 << 20), 0x1 | 0x8);
            Application.Run();
            GC.KeepAlive(w);
        }
    }
}
'@.Replace('VERSION', $version)

try {
    Stop-Installed
    Remove-Item $oldLnk -Force -EA 0          # v0.1.0 shortcut owned the same hotkey
    Remove-Item $oldDir -Recurse -Force -EA 0
    New-Item -ItemType Directory -Force $dir | Out-Null
    Remove-Item $exe -Force -EA 0
    Add-Type -TypeDefinition $source -OutputAssembly $exe -OutputType WindowsApplication -ReferencedAssemblies System.Windows.Forms, System.Drawing -EA Stop

    $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $act  = New-ScheduledTaskAction -Execute $exe
    $trig = New-ScheduledTaskTrigger -AtLogOn -User $user
    $prin = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
    # task priority defaults to 7 (below normal); 1 = high
    $set  = New-ScheduledTaskSettingsSet -Priority 1 -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew -RestartCount 10 -RestartInterval (New-TimeSpan -Minutes 1)
    Register-ScheduledTask -TaskName $name -Action $act -Trigger $trig -Principal $prin -Settings $set -Force -EA Stop | Out-Null
    Start-ScheduledTask -TaskName $name -EA Stop
} catch {
    [Windows.Forms.MessageBox]::Show("Install failed:`n$_", $title) | Out-Null
    return
}
[Windows.Forms.MessageBox]::Show("Installed.`n`nPress Ctrl+Alt+E to switch audio enhancements on/off.`nRun this file again to uninstall.", $title) | Out-Null
