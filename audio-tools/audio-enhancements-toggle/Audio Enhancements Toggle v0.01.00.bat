<# :
@echo off
rem Audio Enhancements Toggle v0.1.0 - Ctrl+Alt+E switches "Audio enhancements" of the default playback device.
rem Run once to install (asks for admin once). Run again to uninstall.
if /i "%~1"=="toggle" goto run
net session >nul 2>&1 || (powershell -NoProfile -Command "Start-Process -Verb RunAs -FilePath '%~f0'" & exit /b)
:run
powershell -NoProfile -ExecutionPolicy Bypass -Command "$f='%~f0'; $a='%~1'; iex (gc -LiteralPath $f -Raw -Encoding UTF8)"
exit /b
#>
$name = 'AudioEnhancementsToggle'
$dir  = Join-Path $env:LOCALAPPDATA $name
$bat  = Join-Path $dir "$name.bat"
$lnk  = Join-Path ([Environment]::GetFolderPath('StartMenu')) "Programs\Audio Enhancements Toggle.lnk"

if ($a -ne 'toggle') {
    Add-Type -AssemblyName PresentationFramework
    if (Get-ScheduledTask -TaskName $name -EA 0) {
        if ([System.Windows.MessageBox]::Show("Audio Enhancements Toggle is installed (Ctrl+Alt+E).`n`nUninstall it?", 'Audio Enhancements Toggle', 'YesNo') -eq 'Yes') {
            Unregister-ScheduledTask -TaskName $name -Confirm:$false
            Remove-Item $lnk, $dir -Recurse -Force -EA 0
            [System.Windows.MessageBox]::Show('Uninstalled.', 'Audio Enhancements Toggle') | Out-Null
        }
        return
    }
    New-Item -ItemType Directory -Force $dir | Out-Null
    Copy-Item -LiteralPath $f $bat -Force
    $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $act  = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument "--headless cmd.exe /c `"`"$bat`" toggle`""
    $prin = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
    $set  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName $name -Action $act -Principal $prin -Settings $set -Force | Out-Null
    $s = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
    $s.TargetPath = "$env:windir\System32\conhost.exe"
    $s.Arguments  = "--headless schtasks.exe /run /tn $name"
    $s.Hotkey     = 'CTRL+ALT+E'
    $s.IconLocation = "$env:windir\System32\mmres.dll,0"
    $s.Description = 'Toggle audio enhancements of the default playback device'
    $s.Save()
    [System.Windows.MessageBox]::Show("Installed.`n`nPress Ctrl+Alt+E to switch audio enhancements on/off for the current default playback device.`nHigh beep = ON, low beep = OFF.`n`nTo change the hotkey: Start menu > Audio Enhancements Toggle > Open file location > Properties.`nRun this file again to uninstall.", 'Audio Enhancements Toggle') | Out-Null
    return
}

Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
[StructLayout(LayoutKind.Sequential)] public struct PK { public Guid f; public int p; }
[StructLayout(LayoutKind.Explicit, Size=24)] public struct PV { [FieldOffset(0)] public ushort vt; [FieldOffset(8)] public uint u; }
[Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IMMD { int Activate(ref Guid i, int c, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o); int OpenPropertyStore(int a, out IntPtr s); int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id); }
[Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IMMDE { int EnumAudioEndpoints(int f, int m, out IntPtr d); int GetDefaultAudioEndpoint(int f, int r, out IMMD d); }
[ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] public class MMDE {}
// IPolicyConfig (undocumented; used by Windows' own sound settings). bFx=1 targets the FxProperties store.
[Guid("f8679f50-850a-41cf-9c72-430f290290c8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IPC {
  int GetMixFormat(string d, out IntPtr f); int GetDeviceFormat(string d, int b, out IntPtr f); int ResetDeviceFormat(string d);
  int SetDeviceFormat(string d, IntPtr a, IntPtr b); int GetProcessingPeriod(string d, int b, out long a, out long c); int SetProcessingPeriod(string d, ref long a);
  int GetShareMode(string d, IntPtr m); int SetShareMode(string d, IntPtr m);
  int GetPropertyValue([MarshalAs(UnmanagedType.LPWStr)] string d, int bFx, ref PK k, out PV v);
  int SetPropertyValue([MarshalAs(UnmanagedType.LPWStr)] string d, int bFx, ref PK k, ref PV v);
}
[ComImport, Guid("870af99c-171d-4f9e-af0d-e63df40c2bc9")] public class PolicyConfig {}
public static class Fx {
  static PK K = new PK { f = new Guid("1da5d803-d492-4edd-8c23-e0c0ffee7f0e"), p = 5 }; // PKEY_AudioEndpoint_Disable_SysFx
  // flips enhancements of the default playback device; returns true if they are now ON
  public static bool Toggle() {
    IMMD d; Marshal.ThrowExceptionForHR(((IMMDE)new MMDE()).GetDefaultAudioEndpoint(0, 1, out d));
    string id; Marshal.ThrowExceptionForHR(d.GetId(out id));
    var pc = (IPC)new PolicyConfig();
    PV v; pc.GetPropertyValue(id, 1, ref K, out v);
    bool turnOn = v.vt != 0 && v.u != 0;
    var n = new PV { vt = 19, u = turnOn ? 0u : 1u };
    Marshal.ThrowExceptionForHR(pc.SetPropertyValue(id, 1, ref K, ref n));
    return turnOn;
  }
}
"@
$on = [Fx]::Toggle()

# small Windows 11 style flyout above the taskbar, fades out by itself, never takes focus
Add-Type -AssemblyName PresentationFramework
$dark = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -EA 0).SystemUsesLightTheme -ne 1
$bg = if ($dark) { '#F02B2B2B' } else { '#F0F9F9F9' }; $fg = if ($dark) { '#FFFFFF' } else { '#1A1A1A' }
$accent = if ($on) { '#4CC2FF' } else { '#8A8A8A' }
[xml]$x = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ShowInTaskbar="False" ShowActivated="False" Focusable="False" SizeToContent="WidthAndHeight" ResizeMode="NoResize">
  <Border Background="$bg" CornerRadius="8" BorderBrush="#30808080" BorderThickness="1" Padding="16,10" Margin="8">
    <Border.Effect><DropShadowEffect BlurRadius="12" ShadowDepth="2" Opacity="0.35"/></Border.Effect>
    <StackPanel Orientation="Horizontal">
      <TextBlock Text="&#xE9E9;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="18" Foreground="$accent" VerticalAlignment="Center" Margin="0,0,12,0"/>
      <TextBlock Text="Audio enhancements" FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="14" Foreground="$fg" VerticalAlignment="Center"/>
      <TextBlock Text="$(if ($on) {'On'} else {'Off'})" FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="14" FontWeight="SemiBold" Foreground="$accent" VerticalAlignment="Center" Margin="10,0,0,0"/>
    </StackPanel>
  </Border>
</Window>
"@
$w = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $x))
$w.Add_ContentRendered({
    $wa = [System.Windows.SystemParameters]::WorkArea
    $w.Left = $wa.Left + ($wa.Width - $w.ActualWidth) / 2
    $w.Top  = $wa.Bottom - $w.ActualHeight - 40
})
$w.Left = -9999
$t = New-Object System.Windows.Threading.DispatcherTimer -Property @{ Interval = [TimeSpan]::FromMilliseconds(1400) }
$t.Add_Tick({
    $t.Stop()
    $fade = New-Object System.Windows.Media.Animation.DoubleAnimation 1, 0, ([TimeSpan]::FromMilliseconds(250))
    $fade.Add_Completed({ $w.Close() })
    $w.BeginAnimation([System.Windows.Window]::OpacityProperty, $fade)
})
$t.Start()
$w.ShowDialog() | Out-Null
