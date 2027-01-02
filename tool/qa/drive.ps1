# QA driver that never takes focus: input goes to the app's view window by
# PostMessage, the picture comes from PrintWindow. Coordinates are client
# coordinates of the app window (what `shot` shows).
# 🗣️a-measured-app-on-the-main-pc-takes-the-users-focus (관제 2026-12-02,
# 유저 「왜 앱을 백그라운드로 안띄우고 포커스 가져가는거야」): `launch` is the
# one way a session starts the app on a machine somebody uses. It starts it
# staying behind (windows/runner/utils.h), under every window and never
# activated; it compares the foreground before and after, and kills the app
# if it moved; and, unless the machine lets QA take its foreground
# (may_take_focus.ps1), a hidden watcher kills the app the moment it holds
# the foreground, for as long as it runs. The PreToolUse guard
# (tool/session_hooks/guard_app_launch.sh) refuses starting the exe any
# other way — on the machine that holds the board, where its person sits
# (tool/session_hooks/install.dart says why there alone).
# The app it starts cannot open the machine's clipboard (StartWithoutClipboard
# says why): to it there is nothing copied elsewhere, and its own copies stay in it.
# launch [client-width client-height] | act <steps...> | shot <file> [x0 y0 x1 y1] | close | kill
# Steps (slash-separated): click:X/Y rclick:X/Y dbl:X/Y drag:X1/Y1/X2/Y2 move:X/Y
#   key:VK/VK.. (modifiers first: 16 shift 17 ctrl 18 alt) type:text wait:ms wheel:X/Y/delta
#   down:X/Y  hold:X1/Y1/X2/Y2  up:X/Y — one press over several calls, so a
#     picture is taken while it stays down
#   cclick:X/Y — a click with Ctrl held: the engine asks the machine for its
#     modifier keys at every posted key, so only the mouse message says it
#   mdrag:X1/Y1/X2/Y2 — a drag with the middle button
param([string]$Cmd, [Parameter(ValueFromRemainingArguments=$true)][string[]]$Args2)
# Work folder (pid file, sandbox APPDATA, shots): $env:ANICEL_QA_DIR, else a folder beside this script.
$S = if ($env:ANICEL_QA_DIR) { $env:ANICEL_QA_DIR } else { Join-Path $PSScriptRoot "work" }
New-Item -ItemType Directory -Force $S | Out-Null
# The app to drive: $env:ANICEL_QA_EXE (a release build from a lane, never the installed one).
$exe = $env:ANICEL_QA_EXE
# The files the app is opened with, as the Explorer hands them: $env:ANICEL_QA_HAND,
# whole paths with | between. The buttons that open a file show the system's own
# window, in front of whoever is at the machine.
$hand = if ($env:ANICEL_QA_HAND) { ($env:ANICEL_QA_HAND -split '\|' | ForEach-Object { "`"$_`"" }) -join ' ' } else { $null }
. (Join-Path $PSScriptRoot 'may_take_focus.ps1')
Add-Type -AssemblyName System.Drawing
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class W {
  [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr c);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr a, int x, int y, int cx, int cy, uint f);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr FindWindowEx(IntPtr p, IntPtr a, string c, string t);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint ms, out IntPtr r);
  // Back once h's loop has gone round eight times: it answers a sent message
  // (WM_NULL, which does nothing) as it takes the next posted one. So what
  // was posted last is taken, with up to seven others before it. An idle
  // loop answers at once, a busy one when it can; one silent for five
  // seconds is hung, and is not waited for.
  public static void Taken(IntPtr h) { IntPtr r; for (int i = 0; i < 8; i++) if (SendMessageTimeout(h, 0, IntPtr.Zero, IntPtr.Zero, 0, 5000, out r) == IntPtr.Zero) return; }
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint f);
  [DllImport("user32.dll")] public static extern uint MapVirtualKey(uint c, uint t);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] public static extern bool CreateProcessW(string app, System.Text.StringBuilder cmd, IntPtr pa, IntPtr ta, bool inherit, uint flags, IntPtr env, string dir, ref SI si, out PI pi);
  [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] public struct SI { public int cb; public string reserved, desktop, title; public int x, y, w, h, cols, rows, fill, flags; public short show, reserved2; public IntPtr reserved3, stdIn, stdOut, stdErr; }
  [StructLayout(LayoutKind.Sequential)] public struct PI { public IntPtr process, thread; public int pid, tid; }
  // STARTF_USESHOWWINDOW (1) with SW_SHOWNOACTIVATE (4): the process's first
  // ShowWindow, whatever it asks for, does not activate. Start-Process says
  // SW_SHOWNORMAL there. Inherits this process's environment.
  public static int Start(string exe, string args, uint flags) {
    SI si = new SI(); si.cb = Marshal.SizeOf(si); si.flags = 1; si.show = 4; PI pi;
    var cmd = new System.Text.StringBuilder("\"" + exe + "\"" + (args == null ? "" : " " + args));
    if (!CreateProcessW(null, cmd, IntPtr.Zero, IntPtr.Zero, false, flags, IntPtr.Zero, System.IO.Path.GetDirectoryName(exe), ref si, out pi)) throw new System.ComponentModel.Win32Exception();
    CloseHandle(pi.thread); CloseHandle(pi.process); return pi.pid;
  }
  // The same start, for the app alone: it cannot open the clipboard of the
  // person at the machine, for reading or for writing.
  //
  // 🗣️the-last-look-before-1-0-2 (관제 2027-01-01 「사람의 조심이 아니라
  // 도구가 막아야 한다」): the app puts its last copy on the OS's clipboard
  // as it leaves the front (OutgoingCopy.putOut). A driven 1.0.1 opened
  // Windows' own save window, left the front, and a test stroke took the
  // place of what the person had copied.
  //
  // A process asks for the clipboard by the right its window station's
  // handle was opened with, and a child told of no desktop ("") stands on
  // the station whose handle it is handed: so this one is handed a handle
  // without that right, and no other. Every build is held alike, whatever it
  // knows of the switches above. ⛔Not a job's WRITECLIPBOARD limit: it
  // refuses SetClipboardData and lets EmptyClipboard through, so the
  // person's copy would be gone with nothing in its place (measured
  // 2027-01-01, on a station of the probe's own). ⛔Not "WinSta0\Default" or
  // null for the desktop: the child then opens the station by its name, with
  // every right.
  public static int StartWithoutClipboard(string exe, string args, uint flags) {
    const uint all = 0x37F, accessClipboard = 0x4;
    IntPtr own = GetProcessWindowStation();
    IntPtr station = OpenWindowStationW("WinSta0", true, all & ~accessClipboard);
    if (station == IntPtr.Zero || !SetProcessWindowStation(station)) throw new System.ComponentModel.Win32Exception();
    IntPtr size = IntPtr.Zero; InitializeProcThreadAttributeList(IntPtr.Zero, 1, 0, ref size);
    IntPtr list = Marshal.AllocHGlobal(size), handles = Marshal.AllocHGlobal(IntPtr.Size);
    try {
      Marshal.WriteIntPtr(handles, station);
      SIX si = new SIX(); si.si.cb = Marshal.SizeOf(si); si.si.flags = 1; si.si.show = 4; si.si.desktop = ""; si.list = list; PI pi;
      var cmd = new System.Text.StringBuilder("\"" + exe + "\"" + (args == null ? "" : " " + args));
      // PROC_THREAD_ATTRIBUTE_HANDLE_LIST, EXTENDED_STARTUPINFO_PRESENT: the
      // station's handle is all it inherits, not this script's output pipe.
      if (!InitializeProcThreadAttributeList(list, 1, 0, ref size)
          || !UpdateProcThreadAttribute(list, 0, (IntPtr)0x20002, handles, (IntPtr)IntPtr.Size, IntPtr.Zero, IntPtr.Zero)
          || !CreateProcessW(null, cmd, IntPtr.Zero, IntPtr.Zero, true, flags | 0x80000, IntPtr.Zero, System.IO.Path.GetDirectoryName(exe), ref si, out pi)) throw new System.ComponentModel.Win32Exception();
      CloseHandle(pi.thread); CloseHandle(pi.process); return pi.pid;
    } finally { SetProcessWindowStation(own); CloseWindowStation(station); Marshal.FreeHGlobal(handles); Marshal.FreeHGlobal(list); }
  }
  [DllImport("user32.dll")] static extern IntPtr GetProcessWindowStation();
  [DllImport("user32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern IntPtr OpenWindowStationW(string name, bool inherit, uint access);
  [DllImport("user32.dll", SetLastError=true)] static extern bool SetProcessWindowStation(IntPtr h);
  [DllImport("user32.dll")] static extern bool CloseWindowStation(IntPtr h);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool InitializeProcThreadAttributeList(IntPtr list, int count, int flags, ref IntPtr size);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool UpdateProcThreadAttribute(IntPtr list, uint flags, IntPtr attribute, IntPtr value, IntPtr size, IntPtr previous, IntPtr returned);
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern bool CreateProcessW(string app, System.Text.StringBuilder cmd, IntPtr pa, IntPtr ta, bool inherit, uint flags, IntPtr env, string dir, ref SIX si, out PI pi);
  [StructLayout(LayoutKind.Sequential)] struct SIX { public SI si; public IntPtr list; }
  public static uint PidOf(IntPtr h) { uint p = 0; GetWindowThreadProcessId(h, out p); return p; }
  [DllImport("user32.dll")] public static extern IntPtr GetTopWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr h, uint cmd);
  // Whether a stands above b, walking the z-order from the top (GW_HWNDNEXT).
  public static bool Above(IntPtr a, IntPtr b) { for (IntPtr w = GetTopWindow(IntPtr.Zero); w != IntPtr.Zero; w = GetWindow(w, 2)) { if (w == a) return true; if (w == b) return false; } return false; }
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  public static IntPtr Of(uint pid) { IntPtr h = IntPtr.Zero; while ((h = FindWindowEx(IntPtr.Zero, h, "FLUTTER_RUNNER_WIN32_WINDOW", null)) != IntPtr.Zero) { uint p; GetWindowThreadProcessId(h, out p); if (p == pid && IsWindowVisible(h)) return h; } return IntPtr.Zero; }
  public static IntPtr View(IntPtr top) { return FindWindowEx(top, IntPtr.Zero, "FLUTTERVIEW", null); }
  public static IntPtr LP(int x, int y) { return (IntPtr)((y << 16) | (x & 0xFFFF)); }
  // The arrows, Home, End, Page Up, Page Down, Insert and Delete are extended
  // keys, which only this bit tells from the numeric pad's 2-9, 0 and period:
  // without it the app hears the pad, and a text field's caret stays put.
  static long Extended(uint vk) { return (vk >= 33 && vk <= 40) || vk == 45 || vk == 46 ? 1L << 24 : 0; }
  public static IntPtr KeyLP(uint vk, bool up) { uint sc = MapVirtualKey(vk, 0); long l = 1 | (sc << 16) | Extended(vk); if (up) l |= 0xC0000000; return (IntPtr)l; }
}
"@
# Per-monitor DPI aware (-4), so window rects and client points are in real
# pixels on a scaled screen (the Surface runs at 150%, measured 10-22).
[W]::SetProcessDpiAwarenessContext([IntPtr](-4)) | Out-Null
$pidFile = "$S\app.pid"
function Top { $p = Get-Process -Id (Get-Content $pidFile) -ErrorAction Stop; [W]::Of([uint32]$p.Id) }
function Post($h, $m, $w, $l) { [W]::PostMessage($h, [uint32]$m, [IntPtr]$w, $l) | Out-Null }
function MMove($v, $x, $y, $btn) { Post $v 0x200 $btn ([W]::LP([int]$x, [int]$y)); Start-Sleep -Milliseconds 30 }
function Held($v, $a, $btn) { $n = 12; for ($i = 1; $i -le $n; $i++) { $x = [int]([int]$a[0] + ([int]$a[2] - [int]$a[0]) * $i / $n); $y = [int]([int]$a[1] + ([int]$a[3] - [int]$a[1]) * $i / $n); MMove $v $x $y $btn; Start-Sleep -Milliseconds 25 } }
function Down($v, $x, $y) { Post $v 0x201 1 ([W]::LP([int]$x, [int]$y)) }
function Up($v, $x, $y) { Post $v 0x202 0 ([W]::LP([int]$x, [int]$y)) }
# The letter of a key is made as the app takes the key's down, and goes to the
# END of its queue. An up posted before that stands ahead of it, and the app —
# which looks for the letter right behind the down — reads a key without one:
# the letter is lost. So an up waits until the down is taken. ⛔Not a time to
# hold it: 30 ms lost 22 letters of 40 to a loop working up to 40 ms at a time
# (measured 2026-12-24, card the-window-driver-drops-letters-it-types-fast).
function Key($v, $vk, $up) { if ($up) { [W]::Taken($v); Post $v 0x101 ([int]$vk) ([W]::KeyLP([uint32]$vk, $true)) } else { Post $v 0x100 ([int]$vk) ([W]::KeyLP([uint32]$vk, $false)) } }
switch ($Cmd) {
  'launch' {
    $env:APPDATA = "$S\appdata"; New-Item -ItemType Directory -Force "$S\appdata" | Out-Null
    $env:ANICEL_STAY_BEHIND = '1'
    # 🗣️a-measured-app-makes-no-sound (유저 2026-12-08 「앞으로 앱 켜서 뭐
    # 확인할때 se행은 뮤트해줘」): the run's sound is mixed and handed as
    # silence (audio_device's runs_silent says why there).
    $env:ANICEL_SILENT = '1'
    $before = [W]::GetForegroundWindow()
    $appPid = [W]::StartWithoutClipboard($exe, $hand, 0); Set-Content $pidFile $appPid
    if (-not (Test-MayTakeFocus)) {
      # CREATE_NO_WINDOW: the watcher shows nothing either.
      [W]::Start("$PSHOME\powershell.exe", "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$PSCommandPath`" watch $appPid", 0x08000000) | Out-Null
    }
    $h = [IntPtr]::Zero
    for ($i = 0; $i -lt 160 -and $h -eq [IntPtr]::Zero; $i++) {
      Start-Sleep -Milliseconds 50; $h = [W]::Of([uint32]$appPid)
      if (-not (Get-Process -Id $appPid -ErrorAction SilentlyContinue)) { break }
    }
    # Where it first showed: under the person's window, or over it.
    $above = $h -ne [IntPtr]::Zero -and $before -ne [IntPtr]::Zero -and [W]::Above($h, $before)
    Start-Sleep -Seconds 4
    # HWND_BOTTOM (1), SWP_NOACTIVATE
    [W]::SetWindowPos($h, [IntPtr]1, 0, 0, 1600, 1000, 0x10) | Out-Null
    # 🗣️drawing-on-a-conte-layer-is-much-slower-in-the-conte-panel-than-in-
    # the-timeline-Q3 (유저 2026-12-04 19:14 「launch 가 크기를 받게 고친다」):
    # a measurement on the person's window size — the conte panel slowed on
    # a dock as wide as their 2560×1369 window, and a 1600×1000 one did not
    # show it. Given, the CLIENT is sized to it — what the app's view
    # reports — by the same call, still at the bottom and never activated.
    if ($Args2.Count -ge 2) {
      $want = @([int]$Args2[0], [int]$Args2[1])
      $cr = New-Object W+RECT; [W]::GetClientRect($h, [ref]$cr) | Out-Null
      $wide = 1600 + $want[0] - ($cr.R - $cr.L)
      $high = 1000 + $want[1] - ($cr.B - $cr.T)
      [W]::SetWindowPos($h, [IntPtr]1, 0, 0, $wide, $high, 0x10) | Out-Null
    }
    Start-Sleep -Seconds 1
    $after = [W]::GetForegroundWindow()
    $alive = [bool](Get-Process -Id $appPid -ErrorAction SilentlyContinue)
    if ($after -ne $before -or -not $alive -or $above) {
      Stop-Process -Id $appPid -Force -ErrorAction SilentlyContinue
      $who = [W]::PidOf($after); $name = (Get-Process -Id $who -ErrorAction SilentlyContinue).ProcessName
      "not behind: foreground $before -> $after (pid=$who $name), first shown above it=$above, the app pid=$appPid alive=$alive - killed"
      exit 1
    }
    "launched pid=$appPid hwnd=$h view=$([W]::View($h)) foreground kept ($before), first shown under it"
  }
  'watch' {
    $appPid = [int]$Args2[0]; $p = Get-Process -Id $appPid -ErrorAction SilentlyContinue
    while ($p -and -not $p.HasExited) {
      if ([W]::PidOf([W]::GetForegroundWindow()) -eq $appPid) {
        Stop-Process -Id $appPid -Force -ErrorAction SilentlyContinue
        Add-Content "$S\foreground.log" "$(Get-Date -Format s) pid=$appPid held the foreground - killed"
        break
      }
      Start-Sleep -Milliseconds 200
    }
  }
  'act' {
    $v = [W]::View((Top))
    foreach ($s in $Args2) {
      $k, $val = $s.Split(':', 2); $a = @(); if ($val) { $a = $val.Split("/") }
      switch ($k) {
        'move'  { MMove $v $a[0] $a[1] 0 }
        'click' { MMove $v $a[0] $a[1] 0; Down $v $a[0] $a[1]; Start-Sleep -Milliseconds 60; Up $v $a[0] $a[1] }
        'rclick'{ MMove $v $a[0] $a[1] 0; Post $v 0x204 2 ([W]::LP([int]$a[0], [int]$a[1])); Start-Sleep -Milliseconds 60; Post $v 0x205 0 ([W]::LP([int]$a[0], [int]$a[1])) }
        'dbl'   { MMove $v $a[0] $a[1] 0; Down $v $a[0] $a[1]; Up $v $a[0] $a[1]; Start-Sleep -Milliseconds 80; Post $v 0x203 1 ([W]::LP([int]$a[0], [int]$a[1])); Up $v $a[0] $a[1] }
        'drag'  { MMove $v $a[0] $a[1] 0; Down $v $a[0] $a[1]; Start-Sleep -Milliseconds 150
                  Held $v $a 1; Start-Sleep -Milliseconds 150; Up $v $a[2] $a[3] }
        'down'  { MMove $v $a[0] $a[1] 0; Down $v $a[0] $a[1] }
        'hold'  { Held $v $a 1 }
        'up'    { Up $v $a[0] $a[1] }
        'cclick'{ $at = [W]::LP([int]$a[0], [int]$a[1]); Post $v 0x200 8 $at; Start-Sleep -Milliseconds 30; Post $v 0x201 9 $at; Start-Sleep -Milliseconds 80; Post $v 0x202 8 $at }
        'mdrag' { MMove $v $a[0] $a[1] 0; Post $v 0x207 0x10 ([W]::LP([int]$a[0], [int]$a[1])); Start-Sleep -Milliseconds 120
                  Held $v $a 0x10; Start-Sleep -Milliseconds 120; Post $v 0x208 0 ([W]::LP([int]$a[2], [int]$a[3])) }
        'wheel' { $pt = New-Object W+POINT; $pt.X = [int]$a[0]; $pt.Y = [int]$a[1]; [W]::ClientToScreen($v, [ref]$pt) | Out-Null
                  Post $v 0x20A ([int]$a[2] -shl 16) ([W]::LP($pt.X, $pt.Y)) }
        'key'   { foreach ($vk in $a) { Key $v ([int]$vk) $false }; Start-Sleep -Milliseconds 50; [array]::Reverse($a); foreach ($vk in $a) { Key $v ([int]$vk) $true } }
        'type'  { foreach ($ch in $val.ToCharArray()) { $vk = [int][char]::ToUpper($ch); Key $v $vk $false; Key $v $vk $true } }
        'typeu' { foreach ($hx in $a) { $cp = [int]("0x" + $hx); Post $v 0x102 $cp ([W]::KeyLP(0xE5, $false)); Start-Sleep -Milliseconds 30 } }
        'wheelt' { $t = Top; $pt = New-Object W+POINT; $pt.X = [int]$a[0]; $pt.Y = [int]$a[1]; [W]::ClientToScreen($v, [ref]$pt) | Out-Null; Post $t 0x20A ([int]$a[2] -shl 16) ([W]::LP($pt.X, $pt.Y)) }
        'wait'  { Start-Sleep -Milliseconds ([int]$val) }
      }
      Start-Sleep -Milliseconds 120
    }
    "ok"
  }
  'shot' {
    $h = Top; Start-Sleep -Milliseconds 300
    $r = New-Object W+RECT; [W]::GetWindowRect($h, [ref]$r) | Out-Null
    $w = $r.R - $r.L; $ht = $r.B - $r.T
    $full = New-Object System.Drawing.Bitmap $w, $ht
    $g = [System.Drawing.Graphics]::FromImage($full); $dc = $g.GetHdc()
    [W]::PrintWindow($h, $dc, 2) | Out-Null   # PW_RENDERFULLCONTENT
    $g.ReleaseHdc($dc); $g.Dispose()
    # client origin inside the window picture
    $pt = New-Object W+POINT; [W]::ClientToScreen($h, [ref]$pt) | Out-Null
    $cx = $pt.X - $r.L; $cy = $pt.Y - $r.T
    $cr = New-Object W+RECT; [W]::GetClientRect($h, [ref]$cr) | Out-Null
    $x0 = 0; $y0 = 0; $x1 = $cr.R; $y1 = $cr.B
    if ($Args2.Count -ge 5) { $x0 = [int]$Args2[1]; $y0 = [int]$Args2[2]; $x1 = [int]$Args2[3]; $y1 = [int]$Args2[4] }
    $sc = 1.0; if ($Args2.Count -ge 6) { $sc = [double]$Args2[5] }; $ow = [int](($x1 - $x0) * $sc); $oh = [int](($y1 - $y0) * $sc)
    $out = New-Object System.Drawing.Bitmap $ow, $oh; $go = [System.Drawing.Graphics]::FromImage($out); $go.DrawImage($full, (New-Object System.Drawing.Rectangle 0, 0, $ow, $oh), (New-Object System.Drawing.Rectangle ($cx + $x0), ($cy + $y0), ($x1 - $x0), ($y1 - $y0)), [System.Drawing.GraphicsUnit]::Pixel); $go.Dispose()
    $out.Save("$S\$($Args2[0])", [System.Drawing.Imaging.ImageFormat]::Png); $out.Dispose(); $full.Dispose()
    "saved $($Args2[0]) ($($x1-$x0)x$($y1-$y0)) client=$($cr.R)x$($cr.B)"
  }
  'close' {
    $h = Top; [W]::PostMessage($h, 0x10, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null
    $p = Get-Process -Id (Get-Content $pidFile) -ErrorAction SilentlyContinue
    if ($p -and -not $p.WaitForExit(8000)) { "still open (dialog?)" } else { "closed" }
  }
  'size' { $h = Top; [W]::SetWindowPos($h, [IntPtr]::Zero, 0, 0, [int]$Args2[0], [int]$Args2[1], 0x14) | Out-Null; 'sized' }
  # Keys and the wheel do not reach an unfocused window (measured 10-22); on a machine
  # nobody is using (may_take_focus.ps1), `focus` first, then send them.
  'focus' {
    if (-not (Test-MayTakeFocus)) { "refused: $(Get-FocusRefusal)"; exit 1 }
    [W]::SetForegroundWindow((Top)) | Out-Null; 'focused'
  }
  'kill' { Stop-Process -Id (Get-Content $pidFile) -Force -ErrorAction SilentlyContinue; "killed" }
}


