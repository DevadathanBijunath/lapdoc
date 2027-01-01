using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using Microsoft.Win32;

/// Looks at the PC for a few seconds. Read-only: it never writes, closes or changes anything.
/// Whatever can't be read is left out as null, which the rules never treat as fine.
/// The list of apps comes from AppFinder.cs, and the answer is worked out by app/rules.js.
static class Reader
{
    /// It looks 30 times, a fifth of a second apart, so a check takes six seconds.
    const int Beats = 30;
    const int BeatMs = 200;
    const int BeatsPerSecond = 1000 / BeatMs;
    /// The beat that also tells the page how much disk space is free.
    const int DiskBeat = 8;
    const double MsPerDay = 86400000.0;

    /// Calls `beat` with a small reading each time it looks, and returns everything at the end.
    public static Dictionary<string, object> Measure(
        Action<Dictionary<string, object>> beat, out List<App> apps)
    {
        var watch = Stopwatch.StartNew();
        var before = ProcessList.Read();
        double beforeAt = watch.Elapsed.TotalSeconds;
        var processor = new ProcessorTime();
        var traffic = new List<double>();

        using (var pages = new Traffic())
        {
            for (int i = 0; i < Beats; i++)
            {
                Thread.Sleep(BeatMs);
                object busy = processor.BusySinceLast();
                double? moved = pages.Read();
                if (moved != null) traffic.Add(moved.Value);
                var disk = i == DiskBeat ? Disk() : null;
                beat(Map("kind", "beat", "busy", busy, "traffic", moved,
                         "freeBytes", disk == null ? null : disk["freeBytes"]));
            }
        }

        var after = ProcessList.Read();
        double seconds = Math.Max(0.1, watch.Elapsed.TotalSeconds - beforeAt);

        var readings = new Dictionary<string, object>();
        readings["memory"] = Memory(traffic);
        readings["cpu"] = processor.Whole();
        apps = before == null || after == null ? null : AppFinder.Group(before, after, seconds);
        readings["apps"] = apps == null ? null : apps.Select(Describe).ToArray();
        readings["disk"] = Disk();
        readings["batterySaver"] = BatterySaver();
        readings["uptimeDays"] = Native.GetTickCount64() / MsPerDay;
        readings["startupApps"] = StartupApps.Count();
        readings["machine"] = Machine();
        readings["seconds"] = seconds;
        return readings;
    }

    /// Map("name", value, "name", value, ...) for sending to the page.
    public static Dictionary<string, object> Map(params object[] pairs)
    {
        var map = new Dictionary<string, object>();
        for (int i = 0; i < pairs.Length; i += 2) map[(string)pairs[i]] = pairs[i + 1];
        return map;
    }

    static object Describe(App a)
    {
        return Map("id", a.Id, "name", a.Name, "kind", a.Kind, "coresUsed", a.Cores,
                   "memoryBytes", a.Memory, "pageProcesses", a.Pages);
    }

    /// How busy the whole processor was. Windows counts idle time, and all time (kernel and user).
    class ProcessorTime
    {
        readonly bool works;
        readonly long firstIdle, firstKernel, firstUser;
        long idle, kernel, user;

        public ProcessorTime()
        {
            works = Native.GetSystemTimes(out firstIdle, out firstKernel, out firstUser);
            idle = firstIdle;
            kernel = firstKernel;
            user = firstUser;
        }

        /// From 0 to 1, or null.
        public object BusySinceLast()
        {
            long nowIdle, nowKernel, nowUser;
            if (!works || !Native.GetSystemTimes(out nowIdle, out nowKernel, out nowUser)) return null;
            double all = (nowKernel - kernel) + (nowUser - user);
            if (all <= 0) return null;
            double busy = Math.Max(0, Math.Min(1, 1 - (nowIdle - idle) / all));
            idle = nowIdle;
            kernel = nowKernel;
            user = nowUser;
            return busy;
        }

        /// Over the whole check.
        public object Whole()
        {
            double all = (kernel - firstKernel) + (user - firstUser);
            if (!works || all <= 0) return null;
            double busy = Math.Max(0, 1 - (idle - firstIdle) / all);
            return Map("cores", Environment.ProcessorCount, "busy", busy);
        }
    }

    static readonly IntPtr lowMemory = Native.CreateMemoryResourceNotification(Native.LowMemory);

    static object Memory(List<double> traffic)
    {
        var s = new Native.MemoryStatus();
        s.Length = (uint)Marshal.SizeOf(s);
        if (!Native.GlobalMemoryStatusEx(ref s)) return null;
        bool low;
        if (!Native.QueryMemoryResourceNotification(lowMemory, out low)) low = false;
        return Map("totalBytes", (double)s.TotalPhys, "availableBytes", (double)s.AvailPhys,
                   "commitBytes", (double)(s.TotalPageFile - s.AvailPageFile),
                   "commitLimitBytes", (double)s.TotalPageFile,
                   "low", low, "trafficBytesPerSecond", TypicalSecond(traffic));
    }

    /// Median of whole seconds, so one short burst (such as this app opening) doesn't decide the answer.
    static object TypicalSecond(List<double> traffic)
    {
        var rates = new List<double>();
        for (int i = 0; i + BeatsPerSecond <= traffic.Count; i += BeatsPerSecond)
            rates.Add(traffic.Skip(i).Take(BeatsPerSecond).Average());
        rates.Sort();
        return rates.Count == 0 ? null : (object)rates[rates.Count / 2];
    }

    /// Memory pages moved to and from the disk. This counts ordinary file reading too, so the rules only
    /// use it when memory is short.
    class Traffic : IDisposable
    {
        readonly IntPtr query, counter;
        readonly bool works;

        public Traffic()
        {
            works = Native.PdhOpenQuery(null, IntPtr.Zero, out query) == 0
                && Native.PdhAddEnglishCounter(query, @"\Memory\Pages/sec", IntPtr.Zero, out counter) == 0
                && Native.PdhCollectQueryData(query) == 0;
        }

        /// Bytes a second since the last call, or null.
        public double? Read()
        {
            if (!works || Native.PdhCollectQueryData(query) != 0) return null;
            Native.CounterValue v;
            uint failed = Native.PdhGetFormattedCounterValue(counter, Native.PdhAsDouble, IntPtr.Zero, out v);
            if (failed != 0 || v.Status > Native.PdhNewData) return null;
            return v.Value * Environment.SystemPageSize;
        }

        public void Dispose()
        {
            if (query != IntPtr.Zero) Native.PdhCloseQuery(query);
        }
    }

    /// The disk that Windows is on.
    static Dictionary<string, object> Disk()
    {
        ulong available, total, free;
        string root = Path.GetPathRoot(Environment.SystemDirectory);
        if (!Native.GetDiskFreeSpaceEx(root, out available, out total, out free)) return null;
        return Map("totalBytes", (double)total, "freeBytes", (double)available);
    }

    static object BatterySaver()
    {
        Native.PowerStatus power;
        return Native.GetSystemPowerStatus(out power) ? (object)(power.SaverOn == 1) : null;
    }

    /// The name of the processor, without the noise: "Intel Core i5-1135G7".
    static object Machine()
    {
        try
        {
            const string key = @"HKEY_LOCAL_MACHINE\HARDWARE\DESCRIPTION\System\CentralProcessor\0";
            var chip = Registry.GetValue(key, "ProcessorNameString", null) as string;
            if (chip == null) return null;
            int speed = chip.IndexOf(" @");
            if (speed > 0) chip = chip.Substring(0, speed);
            foreach (var noise in new[] { "(R)", "(TM)", "(r)", "(tm)", " CPU", " Processor" })
                chip = chip.Replace(noise, "");
            var words = chip.Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
            return Map("chip", string.Join(" ", words));
        }
        catch (Exception)
        {
            return null;
        }
    }
}
