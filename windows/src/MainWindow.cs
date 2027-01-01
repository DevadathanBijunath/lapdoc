using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

/// The window. What is in it is the page in windows/app; this side reads the PC and does what the page asks.
/// They talk in small messages: the page sends { do: "check" }, and hears { kind: "readings", ... }.
class MainWindow : Form
{
    /// Never leaves the PC: it is only the folder next to the app.
    const string Home = "https://lapdoc.example/";
    const string NeedsWebView =
        "LapDoc needs Microsoft's WebView2, which this PC doesn't have. "
        + "It comes with Windows 11 and is a free download from Microsoft.";

    static readonly Color night = Color.FromArgb(0x24, 0x32, 0x6c);
    readonly WebView2 view = new WebView2 { Dock = DockStyle.Fill, DefaultBackgroundColor = night };
    readonly string example, measure;
    /// What the last check found. Only these can be asked to close.
    List<App> apps = new List<App>();
    bool isChecking;

    public MainWindow(string example, string measure)
    {
        this.example = example;
        this.measure = measure;
        Text = "LapDoc";
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        BackColor = night;
        AutoScaleDimensions = new SizeF(96, 96);
        AutoScaleMode = AutoScaleMode.Dpi;
        ClientSize = new Size(1000, 690);
        MinimumSize = new Size(900, 600);
        StartPosition = FormStartPosition.CenterScreen;
        Controls.Add(view);
        PaintTitle("night");
        Activated += (sender, e) => Front(true);
        Deactivate += (sender, e) => Front(false);
        Load += async (sender, e) =>
        {
            try
            {
                await OpenPage();
            }
            catch (Exception problem)
            {
                bool isMissing = problem is WebView2RuntimeNotFoundException;
                string words = "LapDoc couldn't open its window.\n\n" + problem.Message;
                MessageBox.Show(isMissing ? NeedsWebView : words, "LapDoc");
                Close();
            }
        };
    }

    async Task OpenPage()
    {
        string localData = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        string page = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "app");
        var options = new CoreWebView2EnvironmentOptions(
            "--disable-background-networking --disable-component-update --disable-sync");
        var environment = await CoreWebView2Environment.CreateAsync(
            null, Path.Combine(localData, "LapDoc"), options);
        await view.EnsureCoreWebView2Async(environment);

        var web = view.CoreWebView2;
        TurnOffBrowserExtras(web.Settings);
        web.SetVirtualHostNameToFolderMapping(
            "lapdoc.example", page, CoreWebView2HostResourceAccessKind.Deny);
        // It can't go anywhere else, open a window, or ask for the camera and the like.
        web.NavigationStarting += (sender, e) => { if (!e.Uri.StartsWith(Home)) e.Cancel = true; };
        web.NewWindowRequested += (sender, e) => { e.Handled = true; };
        web.PermissionRequested += (sender, e) => { e.State = CoreWebView2PermissionState.Deny; };
        web.WebMessageReceived += (sender, e) =>
        {
            if (e.Source.StartsWith(Home)) Heard(e.WebMessageAsJson);
        };
        web.Navigate(Home + "index.html?example=" + Uri.EscapeDataString(example ?? "")
            + "&measure=" + Uri.EscapeDataString(measure ?? ""));
    }

    static void TurnOffBrowserExtras(CoreWebView2Settings settings)
    {
        settings.AreDevToolsEnabled = false;
        settings.AreDefaultContextMenusEnabled = false;
        settings.IsStatusBarEnabled = false;
        settings.IsZoomControlEnabled = false;
        settings.AreBrowserAcceleratorKeysEnabled = false;
        settings.IsPasswordAutosaveEnabled = false;
        settings.IsGeneralAutofillEnabled = false;
        settings.IsReputationCheckingRequired = false;
    }

    // ---- Talking with the page

    void Say(object message)
    {
        if (IsDisposed || view.CoreWebView2 == null) return;
        view.CoreWebView2.PostWebMessageAsJson(Program.Write(message));
    }

    /// The same from another thread.
    void Later(object message)
    {
        OnWindow(() => Say(message));
    }

    void OnWindow(Action what)
    {
        try
        {
            BeginInvoke(what);
        }
        catch (InvalidOperationException)
        {
            // The window closed meanwhile.
        }
    }

    /// Reading and closing take seconds, so they must not hold up the window.
    static void Work(ThreadStart what)
    {
        var thread = new Thread(what) { IsBackground = true };
        thread.SetApartmentState(ApartmentState.STA);  // asking Windows for icons needs this
        thread.Start();
    }

    /// Behind other windows it stops moving and gives memory back.
    void Front(bool isFront)
    {
        if (view.CoreWebView2 == null) return;
        Say(Reader.Map("kind", "front", "on", isFront));
        view.CoreWebView2.MemoryUsageTargetLevel =
            isFront ? CoreWebView2MemoryUsageTargetLevel.Normal : CoreWebView2MemoryUsageTargetLevel.Low;
    }

    /// The only things the page can ask for.
    void Heard(string text)
    {
        var message = Program.Read(text);
        object what;
        if (message == null || !message.TryGetValue("do", out what)) return;
        switch (what as string)
        {
            case "hello":
                Front(ActiveForm == this);
                if (example != null) Work(() => Later(Reader.Map("kind", "icons", "icons", ExampleIcons())));
                break;
            case "scene":
                PaintTitle(message["name"] as string);
                break;
            case "check":
                Check();
                break;
            case "open":
                OpenPlace(message["what"] as string);
                break;
            case "close":
                CloseApp(message["id"] as string, Closer.Ask, "closed");
                break;
            case "force":
                CloseApp(message["id"] as string, Closer.Force, "forced");
                break;
            case "save":
                // After this event, or the page would freeze behind the window.
                BeginInvoke((Action)(() => Save(message["png"] as string)));
                break;
        }
    }

    // ---- What the page can ask for

    void Check()
    {
        if (isChecking) return;
        isChecking = true;
        Work(() =>
        {
            var readings = new Dictionary<string, object>();
            List<App> found = null;
            try
            {
                readings = Reader.Measure(Later, out found);
                AddIcons(readings["apps"] as object[], found);
            }
            catch (Exception)
            {
                // Nothing readable: the page says it isn't sure.
            }
            OnWindow(() =>
            {
                isChecking = false;
                apps = found ?? new List<App>();
                Say(Reader.Map("kind", "readings", "readings", readings));
            });
        });
    }

    /// Pictures only for what may end up on the bunny.
    static void AddIcons(object[] list, List<App> found)
    {
        if (list == null) return;
        for (int i = 0; i < found.Count; i++)
        {
            var app = found[i];
            if (app.Id == null || (app.Memory <= 100e6 && app.Cores <= 0.5)) continue;
            ((Dictionary<string, object>)list[i])["icon"] = Icons.For(app);
        }
    }

    /// `ask` is Closer.Ask or Closer.Force. `kind` is what the page hears.
    void CloseApp(string id, Func<App, string> ask, string kind)
    {
        var app = apps.FirstOrDefault(a => a.Id != null && a.Id == id);
        if (app == null)
        {
            Say(Reader.Map("kind", kind, "id", id, "how", "gone"));
            return;
        }
        Work(() =>
        {
            string how;
            try
            {
                how = ask(app);
            }
            catch (Exception)
            {
                how = "open";
            }
            Later(Reader.Map("kind", kind, "id", id, "how", how));
        });
    }

    /// The page can only name a place. Where that is, is decided here.
    static string PlaceOf(string what)
    {
        switch (what)
        {
            case "storage": return "ms-settings:storagesense";
            case "battery": return "ms-settings:batterysaver";
            case "startup": return "ms-settings:startupapps";
            case "taskManager": return Path.Combine(Environment.SystemDirectory, "Taskmgr.exe");
            // In the browser, and only after a click.
            case "coffee": return "https://buymeacoffee.com/devadathanb";
            default: return null;
        }
    }

    void OpenPlace(string what)
    {
        string place = PlaceOf(what);
        if (place == null) return;
        try
        {
            Process.Start(new ProcessStartInfo(place) { UseShellExecute = true });
        }
        catch (Exception)
        {
            Say(Reader.Map("kind", "said", "text", what == "coffee"
                ? "Windows couldn't open your browser."
                : "Windows didn't open it. You can find it from the Start menu."));
        }
    }

    void Save(string png)
    {
        byte[] bytes;
        try
        {
            bytes = Convert.FromBase64String(png ?? "");
        }
        catch (FormatException)
        {
            return;
        }
        bool isPng = bytes.Length >= 8 && bytes[0] == 0x89 && bytes[1] == 0x50;
        if (!isPng) return;
        using (var dialog = new SaveFileDialog())
        {
            dialog.FileName = "Laptop check.png";
            dialog.Filter = "Picture (*.png)|*.png";
            dialog.InitialDirectory = Environment.GetFolderPath(Environment.SpecialFolder.MyPictures);
            if (dialog.ShowDialog(this) != DialogResult.OK) return;
            string said = "Saved.";
            try
            {
                File.WriteAllBytes(dialog.FileName, bytes);
            }
            catch (Exception)
            {
                said = "The picture could not be saved there.";
            }
            Say(Reader.Map("kind", "said", "text", said));
        }
    }

    // ---- Looks

    /// Examples borrow the icons of apps that come with Windows.
    static Dictionary<string, object> ExampleIcons()
    {
        string programs = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86);
        const string store = "shell:AppsFolder\\";
        return Reader.Map(
            "example.browser", Icons.From(Path.Combine(programs, @"Microsoft\Edge\Application\msedge.exe")),
            "example.photos", Icons.From(store + "Microsoft.Windows.Photos_8wekyb3d8bbwe!App"),
            "example.music", Icons.From(store + "Microsoft.ZuneMusic_8wekyb3d8bbwe!Microsoft.ZuneMusic"),
            "example.notes", Icons.From(store + "Microsoft.WindowsNotepad_8wekyb3d8bbwe!App"));
    }

    /// The title bar takes the colour of the sky. Windows wants blue, green, red.
    void PaintTitle(string scene)
    {
        int sky = 0x6c3224;
        if (scene == "day") sky = 0xf4d8bb;
        if (scene == "fever") sky = 0xc0cff9;
        if (scene == "fog") sky = 0xeadbd5;
        int ink = scene == "night" ? 0xffffff : 0x5c2b1e;
        Native.DwmSetWindowAttribute(Handle, Native.DWMWA_CAPTION_COLOR, ref sky, 4);
        Native.DwmSetWindowAttribute(Handle, Native.DWMWA_TEXT_COLOR, ref ink, 4);
    }
}
