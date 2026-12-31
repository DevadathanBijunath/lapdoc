using System;
using System.Drawing;
using System.Windows.Forms;

/// A stand-in for testing "ask this app to close" without risking real work.
/// It holds memory so that it lands on the bunny.
///   Dummy.exe refuse   says no the first time, yes the second
///   Dummy.exe hide     hides instead of closing, like apps that stay near the clock
class Dummy : Form
{
    const int PageBytes = 4096;
    static byte[] held;

    [STAThread]
    static void Main(string[] args)
    {
        held = new byte[1500 << 20];
        for (int i = 0; i < held.Length; i += PageBytes) held[i] = 1;  // only touched memory counts

        bool hides = args.Length > 0 && args[0] == "hide";
        int asked = 0;
        var window = new Form
        {
            Text = "LapDoc dummy",
            ClientSize = new Size(320, 120),
            StartPosition = FormStartPosition.Manual,
            Location = new Point(20, 20),
        };
        window.Controls.Add(new Label
        {
            Text = "A test window. It holds 1.5 GB of memory.",
            AutoSize = true,
            Location = new Point(20, 45),
        });
        window.FormClosing += (sender, e) =>
        {
            asked++;
            if (hides || asked == 1) e.Cancel = true;
            if (hides) window.Hide();
        };
        Application.Run(window);
        GC.KeepAlive(held);
    }
}
