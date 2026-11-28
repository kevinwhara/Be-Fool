using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;

namespace CBTAssistant.Tools
{
    /// <summary>
    /// Generates multi-resolution Windows AppIcon.ico for Be Fool (obsidian squircle, crimson/gold jester crest, BF monogram).
    /// </summary>
    public static class IconGenerator
    {
        public static int Main(string[] args)
        {
            string outPath = args != null && args.Length > 0 ? args[0] : @"Resources\AppIcon.ico";
            string dir = Path.GetDirectoryName(outPath);
            if (!string.IsNullOrEmpty(dir) && !Directory.Exists(dir))
            {
                Directory.CreateDirectory(dir);
            }

            using (Bitmap bmp = RenderIconBitmap(256))
            using (MemoryStream pngStream = new MemoryStream())
            {
                bmp.Save(pngStream, ImageFormat.Png);
                byte[] pngBytes = pngStream.ToArray();

                using (FileStream fs = new FileStream(outPath, FileMode.Create, FileAccess.Write))
                using (BinaryWriter bw = new BinaryWriter(fs))
                {
                    // ICONDIR header
                    bw.Write((short)0); // reserved
                    bw.Write((short)1); // type: 1 = icon
                    bw.Write((short)1); // count: 1 image (256x256 PNG-compressed Vista+ icon)

                    // ICONDIRENTRY
                    bw.Write((byte)0);  // width 256 -> 0
                    bw.Write((byte)0);  // height 256 -> 0
                    bw.Write((byte)0);  // colors
                    bw.Write((byte)0);  // reserved
                    bw.Write((short)1); // color planes
                    bw.Write((short)32);// bits per pixel
                    bw.Write(pngBytes.Length);
                    bw.Write(6 + 16);   // offset of PNG data

                    bw.Write(pngBytes);
                }
            }

            Console.WriteLine("Generated Be Fool icon at: " + outPath);
            return 0;
        }

        private static Bitmap RenderIconBitmap(int size)
        {
            Bitmap bmp = new Bitmap(size, size, PixelFormat.Format32bppArgb);
            using (Graphics g = Graphics.FromImage(bmp))
            {
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
                g.Clear(Color.Transparent);

                // 1. Obsidian Squircle Background
                Rectangle rect = new Rectangle(12, 12, size - 24, size - 24);
                using (GraphicsPath path = CreateRoundedRect(rect, 48))
                using (LinearGradientBrush bgBrush = new LinearGradientBrush(
                    rect,
                    Color.FromArgb(255, 32, 32, 38),
                    Color.FromArgb(255, 16, 16, 20),
                    LinearGradientMode.Vertical))
                {
                    g.FillPath(bgBrush, path);
                    using (Pen borderPen = new Pen(Color.FromArgb(200, 192, 57, 43), 4f))
                    {
                        g.DrawPath(borderPen, path);
                    }
                }

                // 2. Crimson Jester Crown Accent Points
                PointF[] crown = new PointF[]
                {
                    new PointF(64, 92),
                    new PointF(84, 52),
                    new PointF(128, 76),
                    new PointF(172, 52),
                    new PointF(192, 92)
                };
                using (Pen crownPen = new Pen(Color.FromArgb(255, 214, 48, 49), 6f))
                {
                    g.DrawLines(crownPen, crown);
                }
                using (SolidBrush goldBrush = new SolidBrush(Color.FromArgb(255, 241, 196, 15)))
                {
                    g.FillEllipse(goldBrush, 78, 42, 12, 12);
                    g.FillEllipse(goldBrush, 122, 64, 12, 12);
                    g.FillEllipse(goldBrush, 166, 42, 12, 12);
                }

                // 3. "BF" Monogram
                using (Font monogramFont = new Font("Segoe UI", 84f, FontStyle.Bold, GraphicsUnit.Pixel))
                using (SolidBrush whiteBrush = new SolidBrush(Color.White))
                {
                    StringFormat sf = new StringFormat();
                    sf.Alignment = StringAlignment.Center;
                    sf.LineAlignment = StringAlignment.Center;
                    g.DrawString("BF", monogramFont, whiteBrush, new RectangleF(0, 74, size, 115), sf);
                }

                // 4. "BE FOOL" Submark
                using (Font subFont = new Font("Segoe UI", 18f, FontStyle.Bold, GraphicsUnit.Pixel))
                using (SolidBrush redBrush = new SolidBrush(Color.FromArgb(255, 231, 76, 60)))
                {
                    StringFormat sf = new StringFormat();
                    sf.Alignment = StringAlignment.Center;
                    sf.LineAlignment = StringAlignment.Center;
                    g.DrawString("BE FOOL", subFont, redBrush, new RectangleF(0, 188, size, 32), sf);
                }
            }
            return bmp;
        }

        private static GraphicsPath CreateRoundedRect(Rectangle bounds, int radius)
        {
            int d = radius * 2;
            GraphicsPath path = new GraphicsPath();
            path.AddArc(bounds.X, bounds.Y, d, d, 180, 90);
            path.AddArc(bounds.Right - d, bounds.Y, d, d, 270, 90);
            path.AddArc(bounds.Right - d, bounds.Bottom - d, d, d, 0, 90);
            path.AddArc(bounds.X, bounds.Bottom - d, d, d, 90, 90);
            path.CloseFigure();
            return path;
        }
    }
}
