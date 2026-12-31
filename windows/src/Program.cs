using System;
using System.Collections.Generic;
using System.IO;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;

/// Where the program begins. It opens MainWindow.
/// `--example name` shows made-up readings, and `--readings file` writes one set of real ones and stops.
static class Program
{
    static readonly JavaScriptSerializer json = new JavaScriptSerializer { MaxJsonLength = 64 << 20 };

    public static string Write(object o)
    {
        return json.Serialize(o);
    }
    public static Dictionary<string, object> Read(string text)
    {
        return json.DeserializeObject(text) as Dictionary<string, object>;
    }

    static string Option(string[] args, string name)
    {
        int i = Array.IndexOf(args, name);
        return i >= 0 && i + 1 < args.Length ? args[i + 1] : null;
    }

    [STAThread]
    static int Main(string[] args)
    {
        string file = Option(args, "--readings");  // for bug reports and tests
        if (file != null)
        {
            List<App> apps;
            File.WriteAllText(file, Write(Reader.Measure(_ => { }, out apps)));
            return 0;
        }

        string example = Option(args, "--example"), measure = Option(args, "--measure");
        bool isFirst;
        using (var onlyOne = new Mutex(true, "LapDoc", out isFirst))
        {
            if (!isFirst && example == null && measure == null)
            {
                MessageBox.Show("LapDoc is already open.", "LapDoc");
                return 0;
            }
            Application.EnableVisualStyles();
            Application.Run(new MainWindow(example, measure));
            GC.KeepAlive(onlyOne);
        }
        return 0;
    }
}
