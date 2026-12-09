# Audio Enhancements Toggle - Continuity

## Purpose
Global hotkey **Ctrl+Alt+E** toggles Windows 11 "Audio enhancements" (Settings > System > Sound > device > Audio enhancements) for the current default playback device, with a small on-screen flyout showing the new state.

## Version / status
0.1.0 - Under construction ⚠️ (works on the author's PC; awaiting user confirmation of testing).

## Files
- `Audio Enhancements Toggle v0.01.00.bat` - single-file bat/PowerShell hybrid (`<# : ... #>` header; PowerShell part runs via `iex` of the whole file).
- Local backup: `F:\Backup\ChatGPT software\Audio Enhancements Toggle\`.

## Install / uninstall
- Run the .bat without arguments: self-elevates once (UAC), copies itself to `%LOCALAPPDATA%\AudioEnhancementsToggle\AudioEnhancementsToggle.bat`, registers scheduled task `AudioEnhancementsToggle` (current user, Interactive, RunLevel Highest, action `conhost.exe --headless cmd /c "<bat>" toggle`), and creates Start Menu shortcut `Audio Enhancements Toggle.lnk` (target `conhost.exe --headless schtasks.exe /run /tn AudioEnhancementsToggle`, Hotkey CTRL+ALT+E). No UAC prompt on each toggle.
- Run again: offers uninstall (removes task, shortcut, installed copy).
- Hotkey is changed in the shortcut's Properties.

## How the toggle works (important)
- Setting = `PKEY_AudioEndpoint_Disable_SysFx` `{1da5d803-d492-4edd-8c23-e0c0ffee7f0e},5` in the device's **FxProperties** store (`HKLM\...\MMDevices\Audio\Render\{guid}\FxProperties`). 1 = Off; missing/0 = On. Settings deletes the value for On; this tool writes 0.
- Written through undocumented **IPolicyConfig** (CLSID 870af99c-171d-4f9e-af0d-e63df40c2bc9, IID f8679f50-850a-41cf-9c72-430f290290c8) `GetPropertyValue/SetPropertyValue(deviceId, bFxStore=1, ...)`.

## Failed approaches (do not repeat)
- `IMMDevice::OpenPropertyStore(STGM_READWRITE)` reads/writes the merged/Properties store, not FxProperties: the Settings dropdown stayed Off.
- Direct registry writes to FxProperties: access denied even as admin (only AudioEndpointBuilder/Audiosrv/TrustedInstaller can write).

## UI
- Flyout: borderless WPF window, Windows 11 style (rounded, shadow, Segoe Fluent icon E9E9, follows light/dark theme), centered above the taskbar, "Audio enhancements On" (accent blue) / "Off" (grey), fades after ~1.4 s, never activates/steals focus. Beeps were removed at user request.

## Tests
- Toggle via scheduled task verified both directions (FxProperties value 1 <-> 0, task result 0) on Windows 11 build 29716.
- Visual check of the flyout by screenshot: NOT RUN (user confirmed the tool works, flyout not yet confirmed).

## Next steps
- User confirms flyout appearance, then drop "Under construction".
