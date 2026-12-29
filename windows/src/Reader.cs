using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using Microsoft.Win32;

/// An app and all its helpers, counted together.
class App
{
    public string Id, Name, Kind, Path, UserModelId, FileName;
    public double Cores, Memory;
    public int Pages;
    public List<uint> Pids = new List<uint>();
    public List<IntPtr> Windows = new List<IntPtr>();
}

/// Looks at the PC for a few seconds. Read-only: it never writes, closes or changes anything.
/// Whatever can't be read is left out as null, which the rules never treat as fine.
static class Reader
{
    public const int Beats = 30, BeatMs = 200;

    public static Dictionary<string, object> Measure(Action<Dictionary<string, object>> beat, out List<App> apps)
    {
        var watch = Stopwatch.StartNew();
        var before = Processes(); double beforeAt = watch.Elapsed.TotalSeconds;
        long idle0, kernel0, user0; bool timed = Native.GetSystemTimes(out idle0, out kernel0, out user0);
        long idle = idle0, kernel = kernel0, user = user0;
        var traffic = new List<double>();
        using (var pages = new Traffic())
            for (int i = 0; i < Beats; i++)
            {
                Thread.Sleep(BeatMs);
                long a, b, c; object busy = null;
                if (timed && Native.GetSystemTimes(out a, out b, out c)) { double all = (b - kernel) + (c - user); if (all > 0) busy = Math.Max(0, Math.Min(1, 1 - (a - idle) / all)); idle = a; kernel = b; user = c; }
                double? moved = pages.Read(); if (moved != null) traffic.Add(moved.Value);
                var m = new Dictionary<string, object>(); m["kind"] = "beat"; m["busy"] = busy; m["traffic"] = moved; m["freeBytes"] = null;
                if (i == 8) { var d = Disk(); if (d != null) m["freeBytes"] = d["freeBytes"]; }
                beat(m);
            }
        var after = Processes(); double seconds = Math.Max(0.1, watch.Elapsed.TotalSeconds - beforeAt);

        var r = new Dictionary<string, object>();
        r["memory"] = Memory(traffic);
        double total = (kernel - kernel0) + (user - user0);
        r["cpu"] = timed && total > 0 ? Map("cores", Environment.ProcessorCount, "busy", Math.Max(0, 1 - (idle - idle0) / total)) : null;
        apps = before == null || after == null ? null : Group(before, after, seconds);
        r["apps"] = apps == null ? null : apps.Select(a => (object)Map("id", a.Id, "name", a.Name, "kind", a.Kind, "coresUsed", a.Cores, "memoryBytes", a.Memory, "pageProcesses", a.Pages)).ToArray();
        r["disk"] = Disk();
        Native.PowerStatus power; r["batterySaver"] = Native.GetSystemPowerStatus(out power) ? (object)(power.SaverOn == 1) : null;
        r["uptimeDays"] = Native.GetTickCount64() / 86400000.0;
        r["startupApps"] = StartupApps();
        r["machine"] = Machine();
        r["seconds"] = seconds;
        return r;
    }

    public static Dictionary<string, object> Map(params object[] pairs)
    {
        var d = new Dictionary<string, object>();
        for (int i = 0; i < pairs.Length; i += 2) d[(string)pairs[i]] = pairs[i + 1];
        return d;
    }

    // ---- memory, disk, startup

    static readonly IntPtr lowMemory = Native.CreateMemoryResourceNotification(0);
    static object Memory(List<double> traffic)
    {
        var s = new Native.MemoryStatus(); s.Length = (uint)Marshal.SizeOf(s);
        if (!Native.GlobalMemoryStatusEx(ref s)) return null;
        bool low; if (!Native.QueryMemoryResourceNotification(lowMemory, out low)) low = false;
        // Median of whole seconds, so one short burst (such as this app opening) doesn't decide the answer.
        var rates = new List<double>();
        for (int i = 0; i + 5 <= traffic.Count; i += 5) rates.Add(traffic.Skip(i).Take(5).Average());
        rates.Sort();
        return Map("totalBytes", (double)s.TotalPhys, "availableBytes", (double)s.AvailPhys, "commitBytes", (double)(s.TotalPageFile - s.AvailPageFile), "commitLimitBytes", (double)s.TotalPageFile,
                   "low", low, "trafficBytesPerSecond", rates.Count == 0 ? null : (object)rates[rates.Count / 2]);
    }

    static Dictionary<string, object> Disk()
    {
        ulong available, total, free;
        if (!Native.GetDiskFreeSpaceEx(Path.GetPathRoot(Environment.SystemDirectory), out available, out total, out free)) return null;
        return Map("totalBytes", (double)total, "freeBytes", (double)available);
    }

    /// Memory pages moved to and from the disk. This counts ordinary file reading too, so the rules only use it when memory is short.
    class Traffic : IDisposable
    {
        IntPtr query, counter; readonly bool ok;
        public Traffic() { ok = Native.PdhOpenQuery(null, IntPtr.Zero, out query) == 0 && Native.PdhAddEnglishCounter(query, @"\Memory\Pages/sec", IntPtr.Zero, out counter) == 0 && Native.PdhCollectQueryData(query) == 0; }
        public double? Read()
        {
            Native.CounterValue v;
            if (!ok || Native.PdhCollectQueryData(query) != 0 || Native.PdhGetFormattedCounterValue(counter, 0x200, IntPtr.Zero, out v) != 0 || v.Status > 1) return null;
            return v.Value * Environment.SystemPageSize;
        }
        public void Dispose() { if (query != IntPtr.Zero) Native.PdhCloseQuery(query); }
    }

    /// Apps set to start with Windows and not switched off. Store apps keep theirs elsewhere, so this can undercount.
    static object StartupApps()
    {
        try
        {
            int n = 0;
            const string run = @"Software\Microsoft\Windows\CurrentVersion\Run", approved = @"Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\";
            n += Entries(Registry.CurrentUser, run, Registry.CurrentUser, approved + "Run");
            n += Entries(Registry.LocalMachine, run, Registry.LocalMachine, approved + "Run");
            n += Entries(Registry.LocalMachine, @"Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run", Registry.LocalMachine, approved + "Run32");
            n += Folder(Environment.SpecialFolder.Startup, Registry.CurrentUser, approved + "StartupFolder") + Folder(Environment.SpecialFolder.CommonStartup, Registry.LocalMachine, approved + "StartupFolder");
            return n;
        }
        catch (Exception) { return null; }
    }
    static int Entries(RegistryKey root, string path, RegistryKey offRoot, string offPath)
    {
        using (var k = root.OpenSubKey(path)) using (var off = offRoot.OpenSubKey(offPath))
            return k == null ? 0 : k.GetValueNames().Count(name => name.Length > 0 && !IsOff(off, name));
    }
    static int Folder(Environment.SpecialFolder folder, RegistryKey offRoot, string offPath)
    {
        string dir = Environment.GetFolderPath(folder);
        if (dir.Length == 0 || !Directory.Exists(dir)) return 0;
        using (var off = offRoot.OpenSubKey(offPath)) return Directory.GetFiles(dir).Select(Path.GetFileName).Count(f => !f.Equals("desktop.ini", StringComparison.OrdinalIgnoreCase) && !IsOff(off, f));
    }
    static bool IsOff(RegistryKey k, string name) { var b = k == null ? null : k.GetValue(name) as byte[]; return b != null && b.Length > 0 && (b[0] & 1) == 1; }

    static object Machine()
    {
        try
        {
            var chip = Registry.GetValue(@"HKEY_LOCAL_MACHINE\HARDWARE\DESCRIPTION\System\CentralProcessor\0", "ProcessorNameString", null) as string;
            if (chip == null) return null;
            int at = chip.IndexOf(" @"); if (at > 0) chip = chip.Substring(0, at);
            foreach (var s in new[] { "(R)", "(TM)", "(r)", "(tm)", " CPU", " Processor" }) chip = chip.Replace(s, "");
            return Map("chip", string.Join(" ", chip.Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries)));
        }
        catch (Exception) { return null; }
    }

    // ---- processes

    class Proc { public uint Pid, Parent, Session; public long Started, Used, Private; public string File, Path; }

    /// Every process in one call, including the ones an ordinary app may not open. The private figure is the one Task Manager shows.
    static Dictionary<uint, Proc> Processes()
    {
        int size = 1 << 20, needed;
        for (int attempt = 0; attempt < 6; attempt++)
        {
            IntPtr p = Marshal.AllocHGlobal(size);
            try
            {
                int status = Native.NtQuerySystemInformation(5, p, size, out needed);
                if (status == unchecked((int)0xC0000004)) { size = Math.Max(needed, size) + (1 << 18); continue; }
                if (status != 0 || IntPtr.Size != 8) return null;
                var all = new Dictionary<uint, Proc>();
                for (IntPtr at = p; ; )
                {
                    var x = new Proc();
                    x.Private = Marshal.ReadInt64(at, 8); x.Started = Marshal.ReadInt64(at, 32); x.Used = Marshal.ReadInt64(at, 40) + Marshal.ReadInt64(at, 48);
                    int length = Marshal.ReadInt16(at, 56); IntPtr name = Marshal.ReadIntPtr(at, 64);
                    x.File = name == IntPtr.Zero ? "" : Marshal.PtrToStringUni(name, length / 2);
                    x.Pid = (uint)Marshal.ReadInt64(at, 80); x.Parent = (uint)Marshal.ReadInt64(at, 88); x.Session = (uint)Marshal.ReadInt32(at, 100);
                    if (x.Pid != 0) all[x.Pid] = x;
                    int next = Marshal.ReadInt32(at, 0);
                    if (next == 0) break;
                    at = IntPtr.Add(at, next);
                }
                return all.Count == 0 ? null : all;
            }
            finally { Marshal.FreeHGlobal(p); }
        }
        return null;
    }

    static readonly Dictionary<string, string> chores = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase) {
        { "SearchIndexer.exe", "indexing" }, { "SearchProtocolHost.exe", "indexing" }, { "SearchFilterHost.exe", "indexing" },
        { "MsMpEng.exe", "scanning" }, { "NisSrv.exe", "scanning" }, { "MpDefenderCoreService.exe", "scanning" }, { "MpCmdRun.exe", "scanning" },
        { "TiWorker.exe", "updating" }, { "TrustedInstaller.exe", "updating" }, { "MoUsoCoreWorker.exe", "updating" }, { "UsoClient.exe", "updating" }, { "wuauclt.exe", "updating" } };
    static readonly HashSet<string> browsers = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { "chrome.exe", "msedge.exe", "firefox.exe", "brave.exe", "opera.exe", "vivaldi.exe", "arc.exe", "chromium.exe" };
    static readonly string windowsDir = Environment.GetFolderPath(Environment.SpecialFolder.Windows).TrimEnd('\\') + "\\";

    static List<App> Group(Dictionary<uint, Proc> before, Dictionary<uint, Proc> now, double seconds)
    {
        uint me = (uint)Process.GetCurrentProcess().Id;
        foreach (var p in now.Values) p.Path = PathOf(p.Pid);
        string mine = now.ContainsKey(me) ? now[me].Path : null;

        var groups = new Dictionary<string, App>(StringComparer.OrdinalIgnoreCase);
        var owner = new Dictionary<uint, App>();
        foreach (var p in now.Values)
        {
            var top = Top(p, now);
            if (top.Pid == me || (mine != null && string.Equals(top.Path, mine, StringComparison.OrdinalIgnoreCase))) continue;      // not itself, nor its own web view
            string key = top.Path ?? top.File, kind;
            App a;
            if (!groups.TryGetValue(key, out a))
            {
                if (!chores.TryGetValue(top.File, out kind)) kind = IsWindows(top) ? "system" : browsers.Contains(top.File) ? "browser" : "tool";
                a = new App { Kind = kind, Path = top.Path, FileName = top.File, Name = NameOf(top) };
                groups[key] = a;
            }
            Proc was;
            long used = p.Used - (before.TryGetValue(p.Pid, out was) && was.Started == p.Started ? was.Used : p.Used);
            a.Cores += Math.Max(0, used) / 1e7 / seconds;
            a.Memory += p.Private;
            a.Pids.Add(p.Pid); owner[p.Pid] = a;
        }
        foreach (var w in Windows())
        {
            App a;
            if (!owner.TryGetValue(w.Value, out a) || a.Kind == "system" || chores.ContainsValue(a.Kind)) continue;
            a.Windows.Add(w.Key);
            if (a.Kind == "tool") a.Kind = "app";
        }
        foreach (var a in groups.Values)
        {
            if (a.Kind == "browser") a.Pages = Math.Max(0, a.Pids.Count - 4);       // the rest are its own helpers; close enough for a "lots open" note
            if (a.Windows.Count == 0) { if (a.Kind == "app") a.Kind = "tool"; continue; }
            a.Id = a.Name + "#" + ((a.Path ?? a.FileName).ToLowerInvariant().GetHashCode() & 0xffffff).ToString("x");
            a.UserModelId = ModelIdOf(a.Pids);
            if (a.UserModelId != null) a.Name = StoreName(a.UserModelId) ?? a.Name;
        }
        return groups.Values.ToList();
    }

    /// The process that a helper belongs to: whoever started a web view, or a parent from the same folder.
    static Proc Top(Proc p, Dictionary<uint, Proc> all)
    {
        for (int i = 0; i < 12; i++)
        {
            Proc up;
            if (!all.TryGetValue(p.Parent, out up) || up.Started > p.Started || up.Path == null || p.Path == null || IsWindows(up)) return p;
            bool web = p.File.Equals("msedgewebview2.exe", StringComparison.OrdinalIgnoreCase);
            string folder = Path.GetDirectoryName(up.Path) + "\\";
            bool same = p.Path.StartsWith(folder, StringComparison.OrdinalIgnoreCase) && folder.Count(c => c == '\\') > 2;
            if (!web && !same) return p;
            p = up;
        }
        return p;
    }

    static bool IsWindows(Proc p)
    {
        if (p.Path != null) return p.Path.StartsWith(windowsDir, StringComparison.OrdinalIgnoreCase);
        // Protected processes hide their path. Their name is in the system folder, or has no file at all, like "System".
        return !p.File.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) || File.Exists(windowsDir + "System32\\" + p.File);
    }

    static string PathOf(uint pid)
    {
        IntPtr h = Native.OpenProcess(Native.QueryLimited, false, pid);
        if (h == IntPtr.Zero) return null;
        try { var s = new StringBuilder(1024); int n = s.Capacity; return Native.QueryFullProcessImageName(h, 0, s, ref n) ? s.ToString() : null; }
        finally { Native.CloseHandle(h); }
    }
    static string ModelIdOf(List<uint> pids)
    {
        foreach (uint pid in pids)
        {
            IntPtr h = Native.OpenProcess(Native.QueryLimited, false, pid);
            if (h == IntPtr.Zero) continue;
            try { var s = new StringBuilder(256); int n = s.Capacity; if (Native.GetApplicationUserModelId(h, ref n, s) == 0) return s.ToString(); }
            finally { Native.CloseHandle(h); }
        }
        return null;
    }
    /// The name the Start menu uses.
    static string StoreName(string model)
    {
        try { Native.IShellItem i; Native.ItemFrom("shell:AppsFolder\\" + model, IntPtr.Zero, typeof(Native.IShellItem).GUID, out i); string s; i.GetDisplayName(0, out s); Marshal.ReleaseComObject(i); return string.IsNullOrWhiteSpace(s) ? null : s; }
        catch (Exception) { return null; }
    }
    static string NameOf(Proc p)
    {
        string plain = p.File.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) ? p.File.Substring(0, p.File.Length - 4) : p.File;
        if (p.Path == null) return plain;
        try
        {
            var v = FileVersionInfo.GetVersionInfo(p.Path);
            string s = (v.FileDescription ?? "").Trim();
            if (s.Length > 1 && s.Length <= 40 && !s.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)) return s;
            s = (v.ProductName ?? "").Trim();
            return s.Length > 1 && s.Length <= 30 ? s : plain;
        }
        catch (Exception) { return plain; }
    }

    /// Ordinary windows a person could see on the taskbar, and the process each belongs to.
    static List<KeyValuePair<IntPtr, uint>> Windows()
    {
        var found = new List<KeyValuePair<IntPtr, uint>>();
        Native.EnumWindows((w, _) =>
        {
            if (!IsOrdinary(w)) return true;
            uint pid; Native.GetWindowThreadProcessId(w, out pid);
            var s = new StringBuilder(64); Native.GetClassName(w, s, 64);
            if (s.ToString() == "ApplicationFrameWindow")       // some Store apps live inside a frame that Windows owns
                Native.EnumChildWindows(w, (c, __) => { uint inner; Native.GetWindowThreadProcessId(c, out inner); if (inner != pid) { pid = inner; return false; } return true; }, IntPtr.Zero);
            found.Add(new KeyValuePair<IntPtr, uint>(w, pid));
            return true;
        }, IntPtr.Zero);
        return found;
    }
    public static bool IsOrdinary(IntPtr w)
    {
        if (!Native.IsWindowVisible(w) || Native.GetWindow(w, 4) != IntPtr.Zero || Native.GetWindowTextLength(w) == 0 || (Native.GetWindowLong(w, -20) & 0x80) != 0) return false;
        int cloaked; return Native.DwmGetWindowAttribute(w, 14, out cloaked, 4) != 0 || cloaked == 0;
    }

    /// Which of these processes are still running. Used after asking an app to close.
    public static bool StillRunning(App a)
    {
        var all = Processes();
        return all != null && a.Pids.Any(id => { Proc p; return all.TryGetValue(id, out p) && string.Equals(p.File, a.FileName, StringComparison.OrdinalIgnoreCase); });
    }
}
