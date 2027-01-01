using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;

/// An app and all its helpers, counted together.
class App
{
    /// Id is only set for what has a window, so only that can be asked to close.
    public string Id, Name, Path, UserModelId, FileName;
    /// app, browser, tool (no window), system, or a chore of Windows: indexing, scanning or updating.
    public string Kind;
    public double Cores, Memory;
    /// Roughly how many pages a browser has open.
    public int Pages;
    public List<uint> Pids = new List<uint>();
    /// When each of those started. Windows uses process ids again, and this tells them apart.
    public Dictionary<uint, long> Started = new Dictionary<uint, long>();
    /// It was asked to close and is still open.
    public bool MayForce;
    public List<IntPtr> Windows = new List<IntPtr>();
}

/// Turns the long list of running programs into the apps a person knows.
static class AppFinder
{
    /// Processor time is counted in units of 100 nanoseconds.
    const double UnitsPerSecond = 1e7;
    /// A browser runs about this many helpers that are not pages. Close enough for a "lots open" note.
    const int BrowserHelpers = 4;

    static readonly StringComparer anyCase = StringComparer.OrdinalIgnoreCase;
    static readonly Dictionary<string, string> chores = new Dictionary<string, string>(anyCase)
    {
        { "SearchIndexer.exe", "indexing" },
        { "SearchProtocolHost.exe", "indexing" },
        { "SearchFilterHost.exe", "indexing" },
        { "MsMpEng.exe", "scanning" },
        { "NisSrv.exe", "scanning" },
        { "MpDefenderCoreService.exe", "scanning" },
        { "MpCmdRun.exe", "scanning" },
        { "TiWorker.exe", "updating" },
        { "TrustedInstaller.exe", "updating" },
        { "MoUsoCoreWorker.exe", "updating" },
        { "UsoClient.exe", "updating" },
        { "wuauclt.exe", "updating" },
    };
    static readonly HashSet<string> browsers = new HashSet<string>(anyCase)
    {
        "chrome.exe", "msedge.exe", "firefox.exe", "brave.exe", "opera.exe", "vivaldi.exe", "arc.exe",
        "chromium.exe",
    };
    static readonly string windowsFolder =
        Environment.GetFolderPath(Environment.SpecialFolder.Windows).TrimEnd('\\') + "\\";

    /// `before` and `now` are two looks at the same PC, `seconds` apart.
    public static List<App> Group(Dictionary<uint, Proc> before, Dictionary<uint, Proc> now, double seconds)
    {
        uint me = (uint)Process.GetCurrentProcess().Id;
        foreach (var p in now.Values) p.Path = ProcessList.PathOf(p.Pid);
        string myPath = now.ContainsKey(me) ? now[me].Path : null;

        var groups = new Dictionary<string, App>(anyCase);
        var owner = new Dictionary<uint, App>();
        foreach (var p in now.Values)
        {
            var top = Top(p, now);
            // Not itself, nor its own web view.
            if (top.Pid == me || (myPath != null && Same(top.Path, myPath))) continue;
            string key = top.Path ?? top.File;
            App app;
            if (!groups.TryGetValue(key, out app))
            {
                app = new App
                {
                    Kind = KindOf(top), Name = NameOf(top), Path = top.Path, FileName = top.File
                };
                groups[key] = app;
            }
            app.Cores += UsedSince(before, p) / UnitsPerSecond / seconds;
            app.Memory += p.Private;
            app.Pids.Add(p.Pid);
            app.Started[p.Pid] = p.Started;
            owner[p.Pid] = app;
        }
        AddWindows(owner);
        foreach (var app in groups.Values) Finish(app);
        return groups.Values.ToList();
    }

    /// Process ids are used again, so it only counts as the same one if it started at the same moment.
    static long UsedSince(Dictionary<uint, Proc> before, Proc p)
    {
        Proc was;
        bool isSame = before.TryGetValue(p.Pid, out was) && was.Started == p.Started;
        return Math.Max(0, p.Used - (isSame ? was.Used : p.Used));
    }

    static string KindOf(Proc p)
    {
        string chore;
        if (chores.TryGetValue(p.File, out chore)) return chore;
        if (IsWindows(p)) return "system";
        return browsers.Contains(p.File) ? "browser" : "tool";
    }

    /// A tool with a window is an app.
    static void AddWindows(Dictionary<uint, App> owner)
    {
        foreach (var window in OpenWindows.All())
        {
            App app;
            if (!owner.TryGetValue(window.Value, out app)) continue;
            if (app.Kind == "system" || chores.ContainsValue(app.Kind)) continue;
            app.Windows.Add(window.Key);
            if (app.Kind == "tool") app.Kind = "app";
        }
    }

    static void Finish(App app)
    {
        if (app.Kind == "browser") app.Pages = Math.Max(0, app.Pids.Count - BrowserHelpers);
        if (app.Windows.Count == 0) return;
        int hash = (app.Path ?? app.FileName).ToLowerInvariant().GetHashCode() & 0xffffff;
        app.Id = app.Name + "#" + hash.ToString("x");
        app.UserModelId = ProcessList.ModelIdOf(app.Pids);
        if (app.UserModelId != null) app.Name = StoreName(app.UserModelId) ?? app.Name;
    }

    /// The process that a helper belongs to: whoever started a web view, or a parent from the same folder.
    static Proc Top(Proc p, Dictionary<uint, Proc> all)
    {
        for (int step = 0; step < 12; step++)
        {
            Proc parent;
            if (!all.TryGetValue(p.Parent, out parent) || parent.Started > p.Started) return p;
            if (parent.Path == null || p.Path == null || IsWindows(parent)) return p;
            bool isWebView = Same(p.File, "msedgewebview2.exe");
            string folder = Path.GetDirectoryName(parent.Path) + "\\";
            // At least three folders deep, so that sharing C:\Program Files doesn't count.
            bool sharesFolder = p.Path.StartsWith(folder, StringComparison.OrdinalIgnoreCase)
                && folder.Count(c => c == '\\') > 2;
            if (!isWebView && !sharesFolder) return p;
            p = parent;
        }
        return p;
    }

    /// Whether it is a part of Windows.
    static bool IsWindows(Proc p)
    {
        if (p.Path != null) return p.Path.StartsWith(windowsFolder, StringComparison.OrdinalIgnoreCase);
        // Protected processes hide their path. Their name is in the system folder, or has no file at all,
        // like "System".
        return !IsProgramFile(p.File) || File.Exists(windowsFolder + "System32\\" + p.File);
    }

    /// The name the Start menu uses.
    static string StoreName(string modelId)
    {
        try
        {
            Native.IShellItem item;
            Guid kind = typeof(Native.IShellItem).GUID;
            Native.ItemFrom("shell:AppsFolder\\" + modelId, IntPtr.Zero, kind, out item);
            string name;
            item.GetDisplayName(0, out name);
            Marshal.ReleaseComObject(item);
            return string.IsNullOrWhiteSpace(name) ? null : name;
        }
        catch (Exception)
        {
            return null;
        }
    }

    /// The name written inside its file, if that is short enough to be a name. Otherwise the file's name.
    static string NameOf(Proc p)
    {
        string plain = IsProgramFile(p.File) ? p.File.Substring(0, p.File.Length - 4) : p.File;
        if (p.Path == null) return plain;
        try
        {
            var info = FileVersionInfo.GetVersionInfo(p.Path);
            string name = (info.FileDescription ?? "").Trim();
            if (name.Length > 1 && name.Length <= 40 && !IsProgramFile(name)) return name;
            name = (info.ProductName ?? "").Trim();
            return name.Length > 1 && name.Length <= 30 ? name : plain;
        }
        catch (Exception)
        {
            return plain;
        }
    }

    static bool IsProgramFile(string name)
    {
        return name.EndsWith(".exe", StringComparison.OrdinalIgnoreCase);
    }
    static bool Same(string a, string b)
    {
        return string.Equals(a, b, StringComparison.OrdinalIgnoreCase);
    }

    /// Whether any part of the app is still running. Used after asking it to close.
    public static bool StillRunning(App app)
    {
        var all = ProcessList.Read();
        if (all == null) return false;
        return app.Pids.Any(pid =>
        {
            Proc p;
            return all.TryGetValue(pid, out p) && p.Started == app.Started[pid] && Same(p.File, app.FileName);
        });
    }
}
