using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;

static class Icons
{
    public static string For(App a) { return (a.UserModelId == null ? null : From("shell:AppsFolder\\" + a.UserModelId)) ?? (a.Path == null ? null : From(a.Path)); }

    /// A picture the page can show, or null.
    public static string From(string place)
    {
        IntPtr h = IntPtr.Zero;
        try
        {
            Native.IShellItemImageFactory item;
            Native.SHCreateItemFromParsingName(place, IntPtr.Zero, typeof(Native.IShellItemImageFactory).GUID, out item);
            const int side = 192;
            int ok = item.GetImage(side | ((long)side << 32), 0x4, out h);       // the icon only, never a preview of a file
            Marshal.ReleaseComObject(item);
            Native.DibSection d;
            if (ok != 0 || Native.GetObject(h, Marshal.SizeOf(typeof(Native.DibSection)), out d) == 0 || d.BitsPixel != 32 || d.Bits == IntPtr.Zero) return null;
            using (var view = new Bitmap(d.Width, d.Height, d.WidthBytes, PixelFormat.Format32bppPArgb, d.Bits))
            using (var copy = new Bitmap(view))
            using (var s = new MemoryStream())
            {
                if (d.H > 0) copy.RotateFlip(RotateFlipType.RotateNoneFlipY);       // stored bottom row first
                copy.Save(s, ImageFormat.Png);
                return "data:image/png;base64," + Convert.ToBase64String(s.ToArray());
            }
        }
        catch (Exception) { return null; }
        finally { if (h != IntPtr.Zero) Native.DeleteObject(h); }
    }
}
