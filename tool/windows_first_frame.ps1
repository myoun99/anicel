# Waits until the app of process -Id has drawn its first frame, and says so.
#
#   powershell -File tool/windows_first_frame.ps1 -Id <pid> [-Within 90]
#
# The title is no answer: the launch's picture (windows/runner/
# launch_splash.cpp) is a window titled Anicel too, and the app's own stays
# hidden until its first frame - so an engine that never draws one has a
# window titled Anicel all the same. The runner marks its window at that
# frame (kRunningWindowProp, windows/runner/flutter_window.cpp); this reads
# the mark.
#
# Exit code: 0 drawn, 1 the app ended first, 2 not drawn within the time.
param(
  [Parameter(Mandatory = $true)][int]$Id,
  [int]$Within = 90,
  [string]$Class = 'FLUTTER_RUNNER_WIN32_WINDOW',
  [string]$Mark = 'Anicel.TakesHandedFiles'
)
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;

public static class FirstFrame {
  private delegate bool Each(IntPtr window, IntPtr unused);
  [DllImport("user32.dll")]
  private static extern bool EnumWindows(Each each, IntPtr unused);
  [DllImport("user32.dll")]
  private static extern uint GetWindowThreadProcessId(IntPtr window, out uint id);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)]
  private static extern int GetClassName(IntPtr window, StringBuilder name, int room);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)]
  private static extern IntPtr GetProp(IntPtr window, string name);

  public static bool Drawn(int id, string ofClass, string mark) {
    bool drawn = false;
    EnumWindows((window, unused) => {
      uint owner;
      GetWindowThreadProcessId(window, out owner);
      if (owner != (uint)id) return true;
      var name = new StringBuilder(256);
      GetClassName(window, name, name.Capacity);
      if (name.ToString() != ofClass) return true;
      drawn = GetProp(window, mark) != IntPtr.Zero;
      return !drawn;
    }, IntPtr.Zero);
    return drawn;
  }
}
'@
$app = Get-Process -Id $Id -ErrorAction SilentlyContinue
$watch = [Diagnostics.Stopwatch]::StartNew()
while ($true) {
  if ($null -eq $app -or $app.HasExited) {
    Write-Output 'the app ended before its first frame'
    exit 1
  }
  if ([FirstFrame]::Drawn($Id, $Class, $Mark)) {
    Write-Output ('first frame after {0:0.0} s of waiting' -f $watch.Elapsed.TotalSeconds)
    exit 0
  }
  if ($watch.Elapsed.TotalSeconds -ge $Within) {
    Write-Output "no first frame within $Within s"
    exit 2
  }
  Start-Sleep -Milliseconds 250
}
