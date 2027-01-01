using System;
using System.IO;
using System.Linq;
using Microsoft.Win32;

/// Counts the apps set to start with Windows and not switched off.
/// Store apps keep theirs elsewhere, so this can undercount.
static class StartupApps
{
    const string Run = @"Software\Microsoft\Windows\CurrentVersion\Run";
    const string Run32 = @"Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run";
    /// Where Task Manager notes which ones were switched off.
    const string Approved = @"Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\";

    /// A number, or null.
    public static object Count()
    {
        try
        {
            RegistryKey person = Registry.CurrentUser, pc = Registry.LocalMachine;
            return InRegistry(person, Run, Approved + "Run")
                + InRegistry(pc, Run, Approved + "Run")
                + InRegistry(pc, Run32, Approved + "Run32")
                + InFolder(Environment.SpecialFolder.Startup, person)
                + InFolder(Environment.SpecialFolder.CommonStartup, pc);
        }
        catch (Exception)
        {
            return null;
        }
    }

    static int InRegistry(RegistryKey root, string path, string offPath)
    {
        using (var list = root.OpenSubKey(path))
        using (var off = root.OpenSubKey(offPath))
        {
            if (list == null) return 0;
            return list.GetValueNames().Count(name => name.Length > 0 && !IsOff(off, name));
        }
    }

    static int InFolder(Environment.SpecialFolder folder, RegistryKey root)
    {
        string path = Environment.GetFolderPath(folder);
        if (path.Length == 0 || !Directory.Exists(path)) return 0;
        using (var off = root.OpenSubKey(Approved + "StartupFolder"))
            return Directory.GetFiles(path)
                .Select(Path.GetFileName)
                .Count(f => !f.Equals("desktop.ini", StringComparison.OrdinalIgnoreCase) && !IsOff(off, f));
    }

    /// An odd first byte means switched off.
    static bool IsOff(RegistryKey list, string name)
    {
        var bytes = list == null ? null : list.GetValue(name) as byte[];
        return bytes != null && bytes.Length > 0 && (bytes[0] & 1) == 1;
    }
}
