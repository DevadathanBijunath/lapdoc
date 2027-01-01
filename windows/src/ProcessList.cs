using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

/// One running program, as Windows lists it.
class Proc
{
    public uint Pid, Parent;
    /// When it started, and the processor time it has used, in units of 100 nanoseconds.
    public long Started, Used;
    /// Its own memory in bytes. This is the figure Task Manager shows.
    public long Private;
    public string File, Path;
}

/// Every running program in one call, including the ones an ordinary app may not open.
static class ProcessList
{
    const int TooSmall = unchecked((int)0xC0000004);

    /// By process id, or null when Windows doesn't say.
    public static Dictionary<uint, Proc> Read()
    {
        int size = 1 << 20;
        // The list can grow between asking for its size and asking for the list.
        for (int attempt = 0; attempt < 6; attempt++)
        {
            IntPtr buffer = Marshal.AllocHGlobal(size);
            try
            {
                int needed;
                int status = Native.NtQuerySystemInformation(
                    Native.ProcessInformation, buffer, size, out needed);
                if (status == TooSmall)
                {
                    size = Math.Max(needed, size) + (1 << 18);
                    continue;
                }
                if (status != 0 || IntPtr.Size != 8) return null;  // the places below are for 64-bit Windows
                return Parse(buffer);
            }
            finally
            {
                Marshal.FreeHGlobal(buffer);
            }
        }
        return null;
    }

    /// The entries follow each other. Each begins with the distance to the next, and 0 ends the list.
    /// The numbers are places inside Windows' SYSTEM_PROCESS_INFORMATION.
    static Dictionary<uint, Proc> Parse(IntPtr at)
    {
        var all = new Dictionary<uint, Proc>();
        while (true)
        {
            int nameLength = Marshal.ReadInt16(at, 56);
            IntPtr name = Marshal.ReadIntPtr(at, 64);
            var p = new Proc
            {
                Private = Marshal.ReadInt64(at, 8),
                Started = Marshal.ReadInt64(at, 32),
                Used = Marshal.ReadInt64(at, 40) + Marshal.ReadInt64(at, 48),
                File = name == IntPtr.Zero ? "" : Marshal.PtrToStringUni(name, nameLength / 2),
                Pid = (uint)Marshal.ReadInt64(at, 80),
                Parent = (uint)Marshal.ReadInt64(at, 88),
            };
            if (p.Pid != 0) all[p.Pid] = p;
            int next = Marshal.ReadInt32(at, 0);
            if (next == 0) break;
            at = IntPtr.Add(at, next);
        }
        return all.Count == 0 ? null : all;
    }

    /// Where its file is, or null for protected ones.
    public static string PathOf(uint pid)
    {
        IntPtr handle = Native.OpenProcess(Native.QueryLimited, false, pid);
        if (handle == IntPtr.Zero) return null;
        try
        {
            var path = new StringBuilder(1024);
            int length = path.Capacity;
            return Native.QueryFullProcessImageName(handle, 0, path, ref length) ? path.ToString() : null;
        }
        finally
        {
            Native.CloseHandle(handle);
        }
    }

    /// The id that Windows gives Store apps, or null.
    public static string ModelIdOf(List<uint> pids)
    {
        foreach (uint pid in pids)
        {
            IntPtr handle = Native.OpenProcess(Native.QueryLimited, false, pid);
            if (handle == IntPtr.Zero) continue;
            try
            {
                var id = new StringBuilder(256);
                int length = id.Capacity;
                if (Native.GetApplicationUserModelId(handle, ref length, id) == 0) return id.ToString();
            }
            finally
            {
                Native.CloseHandle(handle);
            }
        }
        return null;
    }
}
