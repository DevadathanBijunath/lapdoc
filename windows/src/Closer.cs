using System;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;

/// Asks an app to close, the same as pressing its X. It can say no, or ask to save.
/// There is no stronger option on purpose.
static class Closer
{
    /// It looks this often, for eight seconds, whether the app has gone.
    const int Looks = 16;
    const int LookMs = 500;
    const int AccessDenied = 5;

    /// closed, background (no window, still running), open, refused (Windows blocked the request)
    /// or gone (it wasn't open any more).
    public static string Ask(App app)
    {
        var windows = app.Windows
            .Where(w => Native.IsWindow(w) && BelongsTo(w, app) && OpenWindows.IsOrdinary(w))
            .ToList();
        if (windows.Count == 0) return AppFinder.StillRunning(app) ? "background" : "gone";

        bool sent = false, refused = false;
        foreach (var window in windows)
        {
            if (!Native.IsWindowEnabled(window)) continue;  // it is already asking the person something
            if (Native.PostMessage(window, Native.WM_CLOSE, IntPtr.Zero, IntPtr.Zero)) sent = true;
            else if (Marshal.GetLastWin32Error() == AccessDenied) refused = true;
        }
        if (!sent) return refused ? "refused" : "open";

        for (int i = 0; i < Looks; i++)
        {
            Thread.Sleep(LookMs);
            if (!AppFinder.StillRunning(app)) return "closed";
        }
        bool hasWindow = windows.Any(w => Native.IsWindow(w) && OpenWindows.IsOrdinary(w));
        return hasWindow ? "open" : "background";
    }

    /// Windows can hand a closed window's number to another app. Never message one that isn't this app's.
    static bool BelongsTo(IntPtr window, App app)
    {
        uint pid;
        Native.GetWindowThreadProcessId(window, out pid);
        if (app.Pids.Contains(pid)) return true;
        bool isInside = false;
        Native.EnumChildWindows(window, (child, _) =>
        {
            uint inner;
            Native.GetWindowThreadProcessId(child, out inner);
            isInside = app.Pids.Contains(inner);
            return !isInside;
        }, IntPtr.Zero);
        return isInside;
    }
}
