using System;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;

/// Asks an app to close, the same as pressing its X. It can say no, or ask to save.
/// Only when it is still open after that, and the person says so, can it be forced.
static class Closer
{
    /// It looks this often, for eight seconds, whether the app has gone.
    const int Looks = 16;
    const int LookMs = 500;
    const int ForceLooks = 6;
    const int AccessDenied = 5;

    /// closed, background (no window, still running), open, refused (Windows blocked the request)
    /// or gone (it wasn't open any more).
    public static string Ask(App app)
    {
        string how = AskWindows(app);
        app.MayForce = how == "open";
        return how;
    }

    static string AskWindows(App app)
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

    /// Stops an app at once, like End task in Task Manager.
    /// closed, gone (it wasn't running any more), refused (it wasn't asked to close first) or open.
    public static string Force(App app)
    {
        if (!AppFinder.StillRunning(app)) return "gone";
        if (!app.MayForce) return "refused";
        // Twice, because one part of an app may start another again while it stops.
        for (int attempt = 0; attempt < 2; attempt++)
        {
            foreach (uint pid in app.Pids) Stop(pid, app.Started[pid]);
            for (int i = 0; i < ForceLooks; i++)
            {
                Thread.Sleep(LookMs);
                if (!AppFinder.StillRunning(app)) return "closed";
            }
        }
        return "open";
    }

    static void Stop(uint pid, long started)
    {
        // While this handle is open, Windows can't give the number to another program. So look after opening.
        IntPtr handle = Native.OpenProcess(Native.Terminate | Native.QueryLimited, false, pid);
        if (handle == IntPtr.Zero) return;
        try
        {
            var all = ProcessList.Read();
            Proc p;
            bool isSame = all != null && all.TryGetValue(pid, out p) && p.Started == started;
            if (isSame) Native.TerminateProcess(handle, 1);
        }
        finally
        {
            Native.CloseHandle(handle);
        }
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
