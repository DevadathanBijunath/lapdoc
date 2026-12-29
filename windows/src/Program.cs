using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

static class Program
{
    static readonly JavaScriptSerializer json = new JavaScriptSerializer { MaxJsonLength = 64 << 20 };
    public static string Write(object o) { return json.Serialize(o); }
    public static Dictionary<string, object> Read(string s) { return json.DeserializeObject(s) as Dictionary<string, object>; }

    public static string Option(string[] args, string name) { int i = Array.IndexOf(args, name); return i >= 0 && i + 1 < args.Length ? args[i + 1] : null; }

    [STAThread]
    static int Main(string[] args)
    {
        string file = Option(args, "--readings");       // for bug reports and tests: write one set of readings and stop
        if (file != null) { List<App> apps; File.WriteAllText(file, Write(Reader.Measure(_ => { }, out apps))); return 0; }

        bool first; string example = Option(args, "--example"), measure = Option(args, "--measure");
        using (var one = new Mutex(true, "LapDoc", out first))
        {
            if (!first && example == null && measure == null) { MessageBox.Show("LapDoc is already open.", "LapDoc"); return 0; }
            Application.EnableVisualStyles();
            Application.Run(new MainWindow(example, measure));
            GC.KeepAlive(one);
        }
        return 0;
    }
}

class MainWindow : Form
{
    readonly WebView2 view = new WebView2 { Dock = DockStyle.Fill, DefaultBackgroundColor = Color.FromArgb(0x24, 0x32, 0x6c) };
    readonly string example, measure;
    List<App> apps = new List<App>();
    bool busy;

    public MainWindow(string example, string measure)
    {
        this.example = example; this.measure = measure;
        Text = "LapDoc"; Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); BackColor = view.DefaultBackgroundColor;
        AutoScaleDimensions = new SizeF(96, 96); AutoScaleMode = AutoScaleMode.Dpi;
        ClientSize = new Size(1000, 690); MinimumSize = new Size(900, 600); StartPosition = FormStartPosition.CenterScreen;
        Controls.Add(view);
        PaintTitle("night");
        Activated += (s, e) => Front(true); Deactivate += (s, e) => Front(false);
        Load += async (s, e) =>
        {
            try { await Open(); }
            catch (Exception x)
            {
                bool missing = x is WebView2RuntimeNotFoundException;
                MessageBox.Show(missing ? "LapDoc needs Microsoft's WebView2, which this PC doesn't have. It comes with Windows 11 and is a free download from Microsoft." : "LapDoc couldn't open its window.\n\n" + x.Message, "LapDoc");
                Close();
            }
        };
    }

    async System.Threading.Tasks.Task Open()
    {
        string here = AppDomain.CurrentDomain.BaseDirectory, data = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "LapDoc");
        var o = new CoreWebView2EnvironmentOptions("--disable-background-networking --disable-component-update --disable-sync");
        await view.EnsureCoreWebView2Async(await CoreWebView2Environment.CreateAsync(null, data, o));
        var c = view.CoreWebView2; var s = c.Settings;
        s.AreDevToolsEnabled = s.AreDefaultContextMenusEnabled = s.IsStatusBarEnabled = s.IsZoomControlEnabled = s.AreBrowserAcceleratorKeysEnabled = false;
        s.IsPasswordAutosaveEnabled = s.IsGeneralAutofillEnabled = s.IsReputationCheckingRequired = false;
        const string home = "https://lapdoc.example/";       // never leaves the PC: it is only the folder next to the app
        c.SetVirtualHostNameToFolderMapping("lapdoc.example", Path.Combine(here, "app"), CoreWebView2HostResourceAccessKind.Deny);
        c.NavigationStarting += (x, e) => { if (!e.Uri.StartsWith(home)) e.Cancel = true; };
        c.NewWindowRequested += (x, e) => { e.Handled = true; };
        c.PermissionRequested += (x, e) => { e.State = CoreWebView2PermissionState.Deny; };
        c.WebMessageReceived += (x, e) => { if (e.Source.StartsWith(home)) Heard(e.WebMessageAsJson); };
        c.Navigate(home + "index.html?example=" + Uri.EscapeDataString(example ?? "") + "&measure=" + Uri.EscapeDataString(measure ?? ""));
    }

    void Say(object o) { if (!IsDisposed && view.CoreWebView2 != null) view.CoreWebView2.PostWebMessageAsJson(Program.Write(o)); }
    void Later(object o) { try { BeginInvoke((Action)(() => Say(o))); } catch (InvalidOperationException) { } }     // the window closed meanwhile
    void Front(bool on)
    {
        if (view.CoreWebView2 == null) return;
        Say(Reader.Map("kind", "front", "on", on));
        view.CoreWebView2.MemoryUsageTargetLevel = on ? CoreWebView2MemoryUsageTargetLevel.Normal : CoreWebView2MemoryUsageTargetLevel.Low;
    }

    /// The only things the page can ask for.
    void Heard(string text)
    {
        var m = Program.Read(text); object what;
        if (m == null || !m.TryGetValue("do", out what)) return;
        switch (what as string)
        {
            case "hello": Front(ActiveForm == this); if (example != null) Work(() => Later(Reader.Map("kind", "icons", "icons", ExampleIcons()))); break;
            case "scene": PaintTitle(m["name"] as string); break;
            case "check": Check(); break;
            case "open": OpenPlace(m["what"] as string); break;
            case "close": CloseApp(m["id"] as string); break;
            case "save": BeginInvoke((Action)(() => Save(m["png"] as string))); break;      // after this event, or the page would freeze behind the window
        }
    }

    static void Work(ThreadStart f) { var t = new Thread(f) { IsBackground = true }; t.SetApartmentState(ApartmentState.STA); t.Start(); }

    void Check()
    {
        if (busy) return;
        busy = true;
        Work(() =>
        {
            var r = new Dictionary<string, object>(); List<App> found = null;
            try
            {
                r = Reader.Measure(Later, out found);
                var list = r["apps"] as object[];
                if (list != null) for (int i = 0; i < found.Count; i++)      // pictures only for what may end up on the bunny
                    if (found[i].Id != null && (found[i].Memory > 100e6 || found[i].Cores > 0.5)) ((Dictionary<string, object>)list[i])["icon"] = Icons.For(found[i]);
            }
            catch (Exception) { }       // nothing readable: the page says it isn't sure
            try { BeginInvoke((Action)(() => { busy = false; apps = found ?? new List<App>(); Say(Reader.Map("kind", "readings", "readings", r)); })); } catch (InvalidOperationException) { }
        });
    }

    void CloseApp(string id)
    {
        var a = apps.FirstOrDefault(x => x.Id != null && x.Id == id);
        if (a == null) { Say(Reader.Map("kind", "closed", "id", id, "how", "gone")); return; }
        Work(() => { string how; try { how = Closer.Ask(a); } catch (Exception) { how = "open"; } Later(Reader.Map("kind", "closed", "id", id, "how", how)); });
    }

    void OpenPlace(string what)
    {
        string target = what == "storage" ? "ms-settings:storagesense" : what == "battery" ? "ms-settings:batterysaver" : what == "startup" ? "ms-settings:startupapps"
                      : what == "taskManager" ? Path.Combine(Environment.SystemDirectory, "Taskmgr.exe")
                      : what == "coffee" ? "https://buymeacoffee.com/devadathanb" : null;       // opens in the browser, only after a click
        if (target == null) return;
        try { Process.Start(new ProcessStartInfo(target) { UseShellExecute = true }); }
        catch (Exception) { Say(Reader.Map("kind", "said", "text", what == "coffee" ? "Windows couldn't open your browser." : "Windows didn't open it. You can find it from the Start menu.")); }
    }

    void Save(string png)
    {
        byte[] b; try { b = Convert.FromBase64String(png ?? ""); } catch (FormatException) { return; }
        if (b.Length < 8 || b[0] != 0x89 || b[1] != 0x50) return;
        using (var d = new SaveFileDialog { FileName = "Laptop check.png", Filter = "Picture (*.png)|*.png", InitialDirectory = Environment.GetFolderPath(Environment.SpecialFolder.MyPictures) })
        {
            if (d.ShowDialog(this) != DialogResult.OK) return;
            try { File.WriteAllBytes(d.FileName, b); Say(Reader.Map("kind", "said", "text", "Saved.")); }
            catch (Exception) { Say(Reader.Map("kind", "said", "text", "The picture could not be saved there.")); }
        }
    }

    static Dictionary<string, object> ExampleIcons()
    {
        string edge = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), @"Microsoft\Edge\Application\msedge.exe"), store = "shell:AppsFolder\\";
        return Reader.Map("example.browser", Icons.From(edge), "example.photos", Icons.From(store + "Microsoft.Windows.Photos_8wekyb3d8bbwe!App"),
            "example.music", Icons.From(store + "Microsoft.ZuneMusic_8wekyb3d8bbwe!Microsoft.ZuneMusic"), "example.notes", Icons.From(store + "Microsoft.WindowsNotepad_8wekyb3d8bbwe!App"));
    }

    /// The title bar takes the colour of the sky.
    void PaintTitle(string scene)
    {
        int sky = scene == "day" ? 0xf4d8bb : scene == "fever" ? 0xc0cff9 : scene == "fog" ? 0xeadbd5 : 0x6c3224, ink = scene == "night" ? 0xffffff : 0x5c2b1e;
        Native.DwmSetWindowAttribute(Handle, 35, ref sky, 4); Native.DwmSetWindowAttribute(Handle, 36, ref ink, 4);
    }
}
