using System;
using System.Runtime.InteropServices;
using System.Text;

/// The parts of Windows this app calls directly. Nothing here can end another program.
/// The names and numbers are Microsoft's: search for any of them on learn.microsoft.com.
static class Native
{
    // ---- Memory, processor, disk and power

    public const int LowMemory = 0;

    [StructLayout(LayoutKind.Sequential)]
    public struct MemoryStatus
    {
        public uint Length, Load;
        public ulong TotalPhys, AvailPhys, TotalPageFile, AvailPageFile, TotalVirtual, AvailVirtual;
        public ulong AvailExtended;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool GlobalMemoryStatusEx(ref MemoryStatus s);

    [DllImport("kernel32.dll")]
    public static extern IntPtr CreateMemoryResourceNotification(int type);

    [DllImport("kernel32.dll")]
    public static extern bool QueryMemoryResourceNotification(IntPtr h, out bool state);

    [DllImport("kernel32.dll")]
    public static extern bool GetSystemTimes(out long idle, out long kernel, out long user);

    [DllImport("kernel32.dll")]
    public static extern ulong GetTickCount64();

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    public static extern bool GetDiskFreeSpaceEx(
        string dir, out ulong available, out ulong total, out ulong free);

    [StructLayout(LayoutKind.Sequential)]
    public struct PowerStatus
    {
        public byte AcLine, BatteryFlag, BatteryPercent, SaverOn;
        public int LifeTime, FullLifeTime;
    }

    [DllImport("kernel32.dll")]
    public static extern bool GetSystemPowerStatus(out PowerStatus s);

    // ---- Running programs

    public const int ProcessInformation = 5;
    public const uint QueryLimited = 0x1000;
    public const uint Terminate = 0x0001;

    [DllImport("ntdll.dll")]
    public static extern int NtQuerySystemInformation(int kind, IntPtr buffer, int size, out int needed);

    [DllImport("kernel32.dll")]
    public static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);

    [DllImport("kernel32.dll")]
    public static extern bool CloseHandle(IntPtr h);

    [DllImport("kernel32.dll")]
    public static extern bool TerminateProcess(IntPtr h, uint exitCode);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    public static extern bool QueryFullProcessImageName(
        IntPtr h, uint flags, StringBuilder name, ref int size);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetApplicationUserModelId(IntPtr h, ref int length, StringBuilder id);

    // ---- Performance counters

    public const uint PdhAsDouble = 0x200;
    public const uint PdhNewData = 1;

    [DllImport("pdh.dll", CharSet = CharSet.Unicode)]
    public static extern uint PdhOpenQuery(string source, IntPtr user, out IntPtr query);

    [DllImport("pdh.dll", CharSet = CharSet.Unicode)]
    public static extern uint PdhAddEnglishCounter(
        IntPtr query, string path, IntPtr user, out IntPtr counter);

    [DllImport("pdh.dll")]
    public static extern uint PdhCollectQueryData(IntPtr query);

    [DllImport("pdh.dll")]
    public static extern uint PdhCloseQuery(IntPtr query);

    [StructLayout(LayoutKind.Explicit)]
    public struct CounterValue
    {
        [FieldOffset(0)] public uint Status;
        [FieldOffset(8)] public double Value;
    }

    [DllImport("pdh.dll")]
    public static extern uint PdhGetFormattedCounterValue(
        IntPtr counter, uint format, IntPtr type, out CounterValue v);

    // ---- Windows on the screen

    public const uint WM_CLOSE = 0x10;
    public const uint GW_OWNER = 4;
    public const int GWL_EXSTYLE = -20;
    public const int WS_EX_TOOLWINDOW = 0x80;
    public const int DWMWA_CLOAKED = 14;
    public const int DWMWA_CAPTION_COLOR = 35;
    public const int DWMWA_TEXT_COLOR = 36;

    /// Return true to hear about the next window too.
    public delegate bool WindowSeen(IntPtr w, IntPtr p);

    [DllImport("user32.dll")]
    public static extern bool EnumWindows(WindowSeen f, IntPtr p);

    [DllImport("user32.dll")]
    public static extern bool EnumChildWindows(IntPtr parent, WindowSeen f, IntPtr p);

    [DllImport("user32.dll")]
    public static extern bool IsWindow(IntPtr w);

    [DllImport("user32.dll")]
    public static extern bool IsWindowVisible(IntPtr w);

    [DllImport("user32.dll")]
    public static extern bool IsWindowEnabled(IntPtr w);

    [DllImport("user32.dll")]
    public static extern IntPtr GetWindow(IntPtr w, uint which);

    [DllImport("user32.dll")]
    public static extern int GetWindowLong(IntPtr w, int which);

    [DllImport("user32.dll")]
    public static extern int GetWindowTextLength(IntPtr w);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetClassName(IntPtr w, StringBuilder s, int max);

    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr w, out uint pid);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool PostMessage(IntPtr w, uint msg, IntPtr a, IntPtr b);

    [DllImport("dwmapi.dll")]
    public static extern int DwmGetWindowAttribute(IntPtr w, int what, out int value, int size);

    [DllImport("dwmapi.dll")]
    public static extern int DwmSetWindowAttribute(IntPtr w, int what, ref int value, int size);

    // ---- Names and icons

    [ComImport, Guid("bcc18b79-ba16-442f-80c4-8a59c30c463b")]
    [InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IShellItemImageFactory
    {
        [PreserveSig]
        int GetImage(long size, int flags, out IntPtr bitmap);
    }

    [ComImport, Guid("43826d1e-e718-42ee-bc55-a1e261c37bfe")]
    [InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IShellItem
    {
        // The first two are never called. They only keep the third in its place.
        void BindToHandler();
        void GetParent();
        void GetDisplayName(int form, [MarshalAs(UnmanagedType.LPWStr)] out string name);
    }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = false,
        EntryPoint = "SHCreateItemFromParsingName")]
    public static extern void ItemFrom(
        string path, IntPtr bind, [MarshalAs(UnmanagedType.LPStruct)] Guid id,
        [MarshalAs(UnmanagedType.Interface)] out IShellItem item);

    [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
    public static extern void SHCreateItemFromParsingName(
        string path, IntPtr bind, [MarshalAs(UnmanagedType.LPStruct)] Guid id,
        [MarshalAs(UnmanagedType.Interface)] out IShellItemImageFactory item);

    [StructLayout(LayoutKind.Sequential)]
    public struct DibSection
    {
        public int Type, Width, Height, WidthBytes;
        public short Planes, BitsPixel;
        public IntPtr Bits;
        public int Size, W, H;
        public short P, Bpp;
        public int Compression, SizeImage, X, Y, Used, Important;
        public int M0, M1, M2;
        public IntPtr Section;
        public int Offset;
    }

    [DllImport("gdi32.dll")]
    public static extern int GetObject(IntPtr h, int size, out DibSection d);

    [DllImport("gdi32.dll")]
    public static extern bool DeleteObject(IntPtr h);
}
