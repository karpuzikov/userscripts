# Audio Enhancements Toggle - Continuity

## Purpose
Global hotkey **Ctrl+Alt+E** toggles Windows 11 "Audio enhancements" (Settings > System > Sound > device > Audio enhancements) for the current default playback device, with a small on-screen flyout showing the new state.

## Version / status
0.2.0 - Under construction ⚠️ (awaiting user confirmation of v0.2.0).

## Files
- `Audio Enhancements Toggle v0.02.00.bat` - single-file installer: bat/PowerShell hybrid with embedded C# (C# 5), compiled at install by Windows PowerShell `Add-Type`.
- Local backup: `F:\Backup\ChatGPT software\Audio Enhancements Toggle\`.

## Architecture (responsiveness under load is a requirement)
- Resident `%ProgramFiles%\AudioEnhancementsToggle\AudioEnhancementsToggle.exe` (admin-only folder because it runs elevated) registers Ctrl+Alt+E with `RegisterHotKey` (retries every 1 s while taken).
- Scheduled task `AudioEnhancementsToggle`: at logon, highest run level, task priority 1, no time limit, restart on failure.
- Process priority High, main thread Highest, hard minimum working set 32 MB.
- Do not go back to launch-per-press (shortcut hotkey -> schtasks -> PowerShell): it took seconds.
- Install over v0.1.0 removes its Start Menu shortcut and `%LOCALAPPDATA%` copy. Running the same version again offers uninstall. Hotkey is set in `HotkeyWindow.Register`.


## How the toggle works (important)
- Setting = `PKEY_AudioEndpoint_Disable_SysFx` `{1da5d803-d492-4edd-8c23-e0c0ffee7f0e},5` in the device's **FxProperties** store (`HKLM\...\MMDevices\Audio\Render\{guid}\FxProperties`). 1 = Off; missing/0 = On. Settings deletes the value for On; this tool writes 0.
- Written through undocumented **IPolicyConfig** (CLSID 870af99c-171d-4f9e-af0d-e63df40c2bc9, IID f8679f50-850a-41cf-9c72-430f290290c8) `GetPropertyValue/SetPropertyValue(deviceId, bFxStore=1, ...)`.

## Failed approaches (do not repeat)
- `IMMDevice::OpenPropertyStore(STGM_READWRITE)` reads/writes the merged/Properties store, not FxProperties: the Settings dropdown stayed Off.
- Direct registry writes to FxProperties: access denied even as admin (only AudioEndpointBuilder/Audiosrv/TrustedInstaller can write).

## UI
- GDI-drawn WinForms flyout (no GPU rendering needed), Windows 11 rounded corners, Fluent icon E9E9, light/dark theme, centered above the taskbar, "Audio enhancements On/Off", fades after ~1.4 s, never takes focus. No beeps (user request).

## Tests (v0.2.0, Windows 11 build 29716)
- Real Ctrl+Alt+E keystroke both directions: setting changed in 10-30 ms; flyout screenshots checked (On and Off, dark theme).
- Process verified High priority, 32 MB minimum working set.
- NOT RUN: heavy CPU/GPU/RAM load, relogon autostart, uninstall, light theme.

## Next steps
- User confirms, then drop "Under construction".
