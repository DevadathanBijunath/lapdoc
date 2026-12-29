using System;
using System.Drawing;
using System.Windows.Forms;

// A stand-in for testing "ask this app to close" without risking real work. It holds memory so that it lands on the bunny.
// Dummy.exe refuse : says no the first time, yes the second.   Dummy.exe hide : hides instead of closing, like apps that stay near the clock.
class Dummy : Form
{
    static byte[] held;
    [STAThread]
    static void Main(string[] args)
    {
        held = new byte[1500 << 20]; for (int i = 0; i < held.Length; i += 4096) held[i] = 1;
        bool hide = args.Length > 0 && args[0] == "hide"; int asked = 0;
        var f = new Form { Text = "LapDoc dummy", ClientSize = new Size(320, 120), StartPosition = FormStartPosition.Manual, Location = new Point(20, 20) };
        f.Controls.Add(new Label { Text = "A test window. It holds 1.5 GB of memory.", AutoSize = true, Location = new Point(20, 45) });
        f.FormClosing += (s, e) => { asked++; if (hide) { e.Cancel = true; f.Hide(); } else if (asked == 1) e.Cancel = true; };
        Application.Run(f);
        GC.KeepAlive(held);
    }
}
