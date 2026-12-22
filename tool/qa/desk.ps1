# Drives a program of the user's on a desktop of its own - never the one
# they look at -, so nothing of it reaches their front window, mouse or
# keyboard, a file dialog of Windows' own included. drive.ps1 puts the app
# behind the user's windows; a program that is not ours has no such switch
# (F-740 - F-741, 2026-12-22: Toei's DigitalTimeSheet and Clip Studio Paint,
# each opened, drawn in, printed and exported from while the user worked).
#
# start <exe> [args]        its pid; the desktop lives as long as it does. Args that
#                           begin with a dash take a space before it
# list                      the windows that show: hwnd, pid, class, place, text
# tree <hwnd>               a window and what is in it (a dialog's own controls)
# shot <hwnd> <png> [x y w h]   the window, or that piece of it: a window `list`
#                           can name, never one that stands inside another
# click|dbl|move <hwnd> <x> <y>
# drag <hwnd> <x1/y1/x2/y2>     a stroke, pen or mouse, of 20 moves
# key <hwnd> <vk>           one key
# text <hwnd> <string>      typed a letter at a time
# settext <hwnd> <string>   a control's text; answers what it holds after
# press <hwnd>              a button of a Windows dialog
# close <hwnd>              asked to close, as its X asks
# x, y: client pixels of that window.
#
# What it cost to learn:
# - Not our app: it is started by drive.ps1 alone, and this refuses it.
# - The clipboard is the user's: a desktop shares it.
# - A program that hands a second start to the one already running hides the
#   user's own start here: watch for a second process and end yours.
# - Settings: keep the program's settings files before the first start, all
#   of them - Clip Studio Paint has two places, %APPDATA%\CELSYS and
#   Documents\CELSYS, where Documents may be OneDrive's.
# - A file dialog opens where the user last saved. Settext the whole path,
#   read what it answers, and press only where that is your path.
# - Qt (Toei's): a menu takes no mouse - open it with click, then key 40 (down),
#   39 (into the list) and 13 (enter). Clip Studio Paint draws its own menus
#   and takes the mouse; a letter goes to the dialog, not to the box in it.
# - Shift, Ctrl and Alt cannot be held: posted keys do not change what
#   GetKeyState says.
# - A window inside another, photographed alone, can come out as what the
#   user's own screen shows in that place (After Effects' timeline panel): shot
#   refuses it and says what to cut out of the window it stands in.
# - What a program draws with the GPU may not be drawn here at all (After
#   Effects' panels). Its scripts still answer: AfterFX -r <file.jsx>.
param([Parameter(Mandatory=$true)][string]$Verb, [string]$A, [string]$B, [string]$C, [string]$D, [string]$E, [string]$F)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false
if ($Verb -eq 'start' -and (Split-Path $A -Leaf) -like 'anicel*') { 'the app is started by drive.ps1 launch'; exit 2 }
Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @"
using System; using System.Collections.Generic; using System.ComponentModel; using System.Drawing;
using System.Runtime.InteropServices; using System.Text; using System.Threading;
public static class Desk {
  const string Name = "anicel_qa_desk";
  [DllImport("user32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern IntPtr CreateDesktopW(string n, IntPtr d, IntPtr m, uint f, uint access, IntPtr sa);
  [DllImport("user32.dll", SetLastError=true)] static extern bool SetThreadDesktop(IntPtr d);
  [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr c);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr dc, uint f);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsWindowEnabled(IntPtr h);
  [DllImport("user32.dll")] static extern int GetDlgCtrlID(IntPtr h);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode, EntryPoint="SendMessageW")] static extern IntPtr SetText(IntPtr h, uint m, IntPtr w, string l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode, EntryPoint="SendMessageW")] static extern IntPtr GetText(IntPtr h, uint m, IntPtr w, StringBuilder l);
  [DllImport("user32.dll", SetLastError=true)] static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
  delegate bool Each(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumDesktopWindows(IntPtr d, Each p, IntPtr l);
  [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr h, uint which);
  [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr h, Each p, IntPtr l);
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern bool CreateProcessW(string app, StringBuilder cmd, IntPtr pa, IntPtr ta, bool inherit, uint f, IntPtr env, string dir, ref SI si, out PI pi);
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] struct SI { public int cb; public string reserved, desktop, title; public int x, y, w, h, cols, rows, fill, flags; public short show, r2; public IntPtr r3, i, o, e; }
  [StructLayout(LayoutKind.Sequential)] struct PI { public IntPtr process, thread; public int pid, tid; }
  [StructLayout(LayoutKind.Sequential)] struct RECT { public int L, T, R, B; }

  static string Said(IntPtr h) {
    RECT r; GetWindowRect(h, out r); uint pid; GetWindowThreadProcessId(h, out pid);
    var cls = new StringBuilder(200); GetClassNameW(h, cls, 200);
    var text = new StringBuilder(500); GetText(h, 0x000D, (IntPtr)500, text);
    return String.Format("{0} pid={1} {2} id={3} vis={4} en={5} {6},{7} {8}x{9} [{10}]", (long)h, pid, cls, GetDlgCtrlID(h),
      IsWindowVisible(h), IsWindowEnabled(h), r.L, r.T, r.R - r.L, r.B - r.T, text);
  }
  // The windows that stand on the desk by themselves, shown or not: none of the user's, and no piece of one.
  static List<IntPtr> Standing(IntPtr desk) { var l = new List<IntPtr>(); EnumDesktopWindows(desk, (w, x) => { l.Add(w); return true; }, IntPtr.Zero); return l; }
  static IntPtr At(int x, int y) { return (IntPtr)((y << 16) | (x & 0xFFFF)); }
  static void Mouse(IntPtr h, uint m, bool down, int x, int y) { PostMessageW(h, m, (IntPtr)(down ? 1 : 0), At(x, y)); Thread.Sleep(60); }
  static void Press(IntPtr h, uint m, int x, int y) { Mouse(h, m, true, x, y); Mouse(h, 0x202, false, x, y); }

  static string Start(IntPtr desk, string exe, string args) {
    SI si = new SI(); si.cb = Marshal.SizeOf(si); si.desktop = "WinSta0\\" + Name; PI pi;
    // No console of ours (CREATE_NO_WINDOW): a console program would hold this one's output open, and whoever reads it waits.
    if (!CreateProcessW(null, new StringBuilder("\"" + exe + "\" " + args), IntPtr.Zero, IntPtr.Zero, false, 0x08000000, IntPtr.Zero,
        System.IO.Path.GetDirectoryName(exe), ref si, out pi)) throw new Win32Exception();
    CloseHandle(pi.thread); CloseHandle(pi.process);
    Thread.Sleep(3000);  // till it holds the desktop itself: this one lets go of it as it ends
    return pi.pid.ToString();
  }
  // Why a shot of it could be a picture of the user's screen, or null.
  static string NotOurs(IntPtr desk, IntPtr h) {
    List<IntPtr> standing = Standing(desk); if (standing.Contains(h)) return null;
    IntPtr top = GetAncestor(h, 2); if (!standing.Contains(top)) return "not shot: no window of this desk";
    RECT p, r; GetWindowRect(h, out p); GetWindowRect(top, out r);
    return String.Format("not shot: it stands inside {0}, and alone it can come out as the user's screen - shot {0} <png> {1} {2} {3} {4}",
      (long)top, p.L - r.L, p.T - r.T, p.R - p.L, p.B - p.T);
  }
  static string Shot(IntPtr desk, IntPtr h, string file, string[] piece) {
    string not = NotOurs(desk, h); if (not != null) throw new ArgumentException(not);
    RECT r; GetWindowRect(h, out r); int w = r.R - r.L, t = r.B - r.T;
    using (var whole = new Bitmap(w, t)) {
      bool drawn; using (var g = Graphics.FromImage(whole)) { IntPtr dc = g.GetHdc(); drawn = PrintWindow(h, dc, 2); g.ReleaseHdc(dc); }
      Rectangle of = String.IsNullOrEmpty(piece[3]) ? new Rectangle(0, 0, w, t)
        : new Rectangle(int.Parse(piece[0]), int.Parse(piece[1]), int.Parse(piece[2]), int.Parse(piece[3]));
      using (var cut = whole.Clone(of, whole.PixelFormat)) cut.Save(file, System.Drawing.Imaging.ImageFormat.Png);
      return String.Format("{0}x{1} of {2}x{3} drawn={4}", of.Width, of.Height, w, t, drawn);
    }
  }
  static string Drag(IntPtr h, string[] p) {
    int x0 = int.Parse(p[0]), y0 = int.Parse(p[1]), x1 = int.Parse(p[2]), y1 = int.Parse(p[3]);
    Mouse(h, 0x200, false, x0, y0); Mouse(h, 0x201, true, x0, y0);
    for (int i = 1; i <= 20; i++) { PostMessageW(h, 0x200, (IntPtr)1, At(x0 + (x1 - x0) * i / 20, y0 + (y1 - y0) * i / 20)); Thread.Sleep(16); }
    Mouse(h, 0x202, false, x1, y1); return "dragged";
  }
  static string Done(IntPtr desk, string verb, string a, string b, string c, string[] more) {
    if (verb == "start") return Start(desk, a, b);
    var l = new List<string>();
    if (verb == "list") { foreach (IntPtr w in Standing(desk)) if (IsWindowVisible(w)) l.Add(Said(w)); return String.Join("\n", l.ToArray()); }
    IntPtr h = (IntPtr)Int64.Parse(a);
    switch (verb) {
      case "tree": l.Add(Said(h)); EnumChildWindows(h, (w, x) => { l.Add("  " + Said(w)); return true; }, IntPtr.Zero); return String.Join("\n", l.ToArray());
      case "shot": return Shot(desk, h, b, new[] { c, more[0], more[1], more[2] });
      case "move": Mouse(h, 0x200, false, int.Parse(b), int.Parse(c)); return "moved";
      case "click": case "dbl": { int x = int.Parse(b), y = int.Parse(c); Mouse(h, 0x200, false, x, y); Press(h, 0x201, x, y); if (verb == "dbl") Press(h, 0x203, x, y); return "clicked"; }
      case "drag": return Drag(h, b.Split('/'));
      case "key": PostMessageW(h, 0x100, (IntPtr)int.Parse(b), (IntPtr)1); Thread.Sleep(40); PostMessageW(h, 0x101, (IntPtr)int.Parse(b), (IntPtr)unchecked((int)0xC0000001)); return "key";
      case "text": foreach (char ch in b) { PostMessageW(h, 0x102, (IntPtr)ch, (IntPtr)1); Thread.Sleep(30); } return "typed";
      case "settext": SetText(h, 0x000C, IntPtr.Zero, b); return Said(h);
      case "press": PostMessageW(h, 0x00F5, IntPtr.Zero, IntPtr.Zero); return "pressed";
      case "close": PostMessageW(h, 0x0010, IntPtr.Zero, IntPtr.Zero); return "asked to close";
      default: throw new ArgumentException("no such verb: " + verb);
    }
  }
  // A thread of its own: only one that has made no window yet may move to another desktop.
  public static string Do(string verb, string a, string b, string c, string d, string e, string f) {
    string said = ""; Exception wrong = null;
    var t = new Thread(() => { try {
      SetProcessDpiAwarenessContext((IntPtr)(-4));
      IntPtr desk = CreateDesktopW(Name, IntPtr.Zero, IntPtr.Zero, 0, 0x01FF, IntPtr.Zero);  // or the one that stands there already
      if (desk == IntPtr.Zero || !SetThreadDesktop(desk)) throw new Win32Exception();
      said = Done(desk, verb, a, b, c, new[] { d, e, f });
    } catch (Exception x) { wrong = x; } });
    t.SetApartmentState(ApartmentState.STA); t.Start(); t.Join();
    if (wrong != null) throw wrong;
    return said;
  }
}
"@
[Desk]::Do($Verb, $A, $B, $C, $D, $E, $F)
