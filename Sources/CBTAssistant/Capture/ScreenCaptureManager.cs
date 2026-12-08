using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using System.Windows.Forms;
using CBTAssistant.Core;
using CBTAssistant.Diagnostics;

namespace CBTAssistant.Capture
{
    public interface IScreenCapturing
    {
        CapturePermissionStatus CheckPermission();
        Task<List<CaptureSource>> FetchAvailableSourcesAsync();
        Task<CapturedFrame> CaptureMainDisplayAsync();
        Task<CapturedFrame> CaptureRegionAsync(Rectangle physicalRegion);
    }

    /// <summary>
    /// Native Windows Screen Capture service capturing display bitmaps directly into volatile memory (RAM).
    /// Never writes screenshots to disk.
    /// </summary>
    public sealed class ScreenCaptureManager : IScreenCapturing
    {
        public static readonly ScreenCaptureManager Shared = new ScreenCaptureManager();

        public ScreenCaptureManager()
        {
        }

        public CapturePermissionStatus CheckPermission()
        {
            return CapturePermissionManager.Shared.CheckPermission();
        }

        public Task<List<CaptureSource>> FetchAvailableSourcesAsync()
        {
            return Task.Run(delegate
            {
                List<CaptureSource> sources = new List<CaptureSource>();
                Screen[] screens = Screen.AllScreens;
                for (int i = 0; i < screens.Length; i++)
                {
                    Screen s = screens[i];
                    sources.Add(new CaptureSource(
                        "display_" + i,
                        s.DeviceName + (s.Primary ? " (Primary)" : ""),
                        CaptureSourceKind.FullDisplay,
                        new Size(s.Bounds.Width, s.Bounds.Height)
                    ));
                }
                return sources;
            });
        }

        public Task<CapturedFrame> CaptureMainDisplayAsync()
        {
            return Task.Run(delegate
            {
                try
                {
                    // Get physical screen resolution accounting for high-DPI scaling
                    IntPtr desktopHwnd = GetDesktopWindow();
                    IntPtr desktopDc = GetWindowDC(desktopHwnd);
                    int width = 0;
                    int height = 0;

                    try
                    {
                        width = GetDeviceCaps(desktopDc, DESKTOPHORZRES);
                        height = GetDeviceCaps(desktopDc, DESKTOPVERTRES);
                    }
                    finally
                    {
                        ReleaseDC(desktopHwnd, desktopDc);
                    }

                    if (width <= 0 || height <= 0)
                    {
                        Screen primary = Screen.PrimaryScreen;
                        Rectangle bounds = primary != null ? primary.Bounds : new Rectangle(0, 0, 1920, 1080);
                        width = Math.Max(bounds.Width, 800);
                        height = Math.Max(bounds.Height, 600);
                    }

                    Bitmap bitmap = new Bitmap(width, height, PixelFormat.Format32bppPArgb);
                    using (Graphics g = Graphics.FromImage(bitmap))
                    {
                        g.CopyFromScreen(0, 0, 0, 0, new Size(width, height), CopyPixelOperation.SourceCopy);
                    }

                    CBTLogger.Shared.Info(
                        CBTLogger.Shared.Capture,
                        string.Format("Captured primary display strictly in memory ({0}x{1})", width, height)
                    );

                    return new CapturedFrame(bitmap);
                }
                catch (Exception ex)
                {
                    throw CBTError.CaptureFailed(ex.Message);
                }
            });
        }

        public Task<CapturedFrame> CaptureRegionAsync(Rectangle physicalRegion)
        {
            return Task.Run(delegate
            {
                try
                {
                    Rectangle virtualBounds = SystemInformation.VirtualScreen;
                    int x = Math.Max(virtualBounds.Left, physicalRegion.X);
                    int y = Math.Max(virtualBounds.Top, physicalRegion.Y);
                    int maxW = Math.Max(16, virtualBounds.Right - x);
                    int maxH = Math.Max(16, virtualBounds.Bottom - y);
                    int w = Math.Min(maxW, Math.Max(16, physicalRegion.Width));
                    int h = Math.Min(maxH, Math.Max(16, physicalRegion.Height));

                    Bitmap bitmap = new Bitmap(w, h, PixelFormat.Format32bppPArgb);
                    using (Graphics g = Graphics.FromImage(bitmap))
                    {
                        g.CopyFromScreen(x, y, 0, 0, new Size(w, h), CopyPixelOperation.SourceCopy);
                    }

                    CBTLogger.Shared.Info(
                        CBTLogger.Shared.Capture,
                        string.Format("Captured selected region strictly in memory ({0}x{1} at {2},{3})", w, h, x, y)
                    );

                    return new CapturedFrame(bitmap);
                }
                catch (Exception ex)
                {
                    throw CBTError.CaptureFailed(ex.Message);
                }
            });
        }

        private const int DESKTOPVERTRES = 117;
        private const int DESKTOPHORZRES = 118;

        [DllImport("user32.dll")]
        private static extern IntPtr GetDesktopWindow();

        [DllImport("user32.dll")]
        private static extern IntPtr GetWindowDC(IntPtr hWnd);

        [DllImport("user32.dll")]
        private static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);

        [DllImport("gdi32.dll")]
        private static extern int GetDeviceCaps(IntPtr hdc, int nIndex);
    }
}
