using System;
using System.Collections.Generic;
using System.Text;

/// Ordinary windows, the ones a person could see on the taskbar.
static class OpenWindows
{
    /// Each window, and the process it belongs to.
    public static List<KeyValuePair<IntPtr, uint>> All()
    {
        var found = new List<KeyValuePair<IntPtr, uint>>();
        Native.EnumWindows((window, _) =>
        {
            if (IsOrdinary(window)) found.Add(new KeyValuePair<IntPtr, uint>(window, OwnerOf(window)));
            return true;
        }, IntPtr.Zero);
        return found;
    }

    /// Some Store apps live inside a frame that Windows owns. Then the owner is the app inside it.
    static uint OwnerOf(IntPtr window)
    {
        uint owner;
        Native.GetWindowThreadProcessId(window, out owner);
        var name = new StringBuilder(64);
        Native.GetClassName(window, name, 64);
        if (name.ToString() != "ApplicationFrameWindow") return owner;
        uint frame = owner;
        Native.EnumChildWindows(window, (child, _) =>
        {
            Native.GetWindowThreadProcessId(child, out owner);
            return owner == frame;
        }, IntPtr.Zero);
        return owner;
    }

    /// Visible, with a title, not a tool window, not owned by another window and not hidden by Windows.
    public static bool IsOrdinary(IntPtr window)
    {
        if (!Native.IsWindowVisible(window)) return false;
        if (Native.GetWindow(window, Native.GW_OWNER) != IntPtr.Zero) return false;
        if (Native.GetWindowTextLength(window) == 0) return false;
        if ((Native.GetWindowLong(window, Native.GWL_EXSTYLE) & Native.WS_EX_TOOLWINDOW) != 0) return false;
        int cloaked;
        int failed = Native.DwmGetWindowAttribute(window, Native.DWMWA_CLOAKED, out cloaked, 4);
        return failed != 0 || cloaked == 0;
    }
}
