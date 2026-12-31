using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;

/// App icons as pictures the page can show.
static class Icons
{
    const int Side = 192;
    /// The icon only, never a preview of a file.
    const int IconOnly = 0x4;

    public static string For(App app)
    {
        string icon = app.UserModelId == null ? null : From("shell:AppsFolder\\" + app.UserModelId);
        if (icon == null && app.Path != null) icon = From(app.Path);
        return icon;
    }

    /// `place` is a file, or an app in Windows' own list of apps. Null when there is no picture.
    public static string From(string place)
    {
        IntPtr bitmap = IntPtr.Zero;
        try
        {
            Native.IShellItemImageFactory item;
            Guid kind = typeof(Native.IShellItemImageFactory).GUID;
            Native.SHCreateItemFromParsingName(place, IntPtr.Zero, kind, out item);
            long size = Side | ((long)Side << 32);  // width and height in one number
            int failed = item.GetImage(size, IconOnly, out bitmap);
            Marshal.ReleaseComObject(item);
            return failed != 0 ? null : Png(bitmap);
        }
        catch (Exception)
        {
            return null;
        }
        finally
        {
            if (bitmap != IntPtr.Zero) Native.DeleteObject(bitmap);
        }
    }

    static string Png(IntPtr bitmap)
    {
        Native.DibSection d;
        if (Native.GetObject(bitmap, Marshal.SizeOf(typeof(Native.DibSection)), out d) == 0) return null;
        if (d.BitsPixel != 32 || d.Bits == IntPtr.Zero) return null;
        using (var view = new Bitmap(d.Width, d.Height, d.WidthBytes, PixelFormat.Format32bppPArgb, d.Bits))
        using (var copy = new Bitmap(view))
        using (var stream = new MemoryStream())
        {
            if (d.H > 0) copy.RotateFlip(RotateFlipType.RotateNoneFlipY);  // stored bottom row first
            copy.Save(stream, ImageFormat.Png);
            return "data:image/png;base64," + Convert.ToBase64String(stream.ToArray());
        }
    }
}
