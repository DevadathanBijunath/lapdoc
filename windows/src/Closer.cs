using System;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;

/// Asks an app to close, the same as pressing its X. It can say no, or ask to save. There is no stronger option on purpose.
static class Closer
{
    /// closed, background (no window, still running), open, refused (Windows blocked the request) or gone (it wasn't open any more).
    public static string Ask(App a)
    {
        var windows = a.Windows.Where(w => Native.IsWindow(w) && BelongsTo(w, a) && Reader.IsOrdinary(w)).ToList();
        if (windows.Count == 0) return Reader.StillRunning(a) ? "background" : "gone";
        bool sent = false, refused = false;
        foreach (var w in windows)
        {
            if (!Native.IsWindowEnabled(w)) continue;       // it is already asking the person something
            if (Native.PostMessage(w, Native.WM_CLOSE, IntPtr.Zero, IntPtr.Zero)) sent = true;
            else if (Marshal.GetLastWin32Error() == 5) refused = true;
        }
        if (!sent) return refused ? "refused" : "open";
        for (int i = 0; i < 16; i++)
        {
            Thread.Sleep(500);
            if (!Reader.StillRunning(a)) return "closed";
        }
        return windows.Any(w => Native.IsWindow(w) && Reader.IsOrdinary(w)) ? "open" : "background";
    }

    /// Windows can hand a closed window's number to another app. Never message one that isn't this app's.
    static bool BelongsTo(IntPtr w, App a)
    {
        uint pid; Native.GetWindowThreadProcessId(w, out pid);
        bool mine = a.Pids.Contains(pid);
        if (!mine) Native.EnumChildWindows(w, (c, _) => { uint p; Native.GetWindowThreadProcessId(c, out p); mine = a.Pids.Contains(p); return !mine; }, IntPtr.Zero);
        return mine;
    }
}
