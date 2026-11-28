using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Text;

namespace CBTAssistant.Tools
{
    /// <summary>
    /// Converts Resources\AppIcon.icns (macOS ICNS bundle containing embedded PNG chunks) into a multi-resolution
    /// Windows AppIcon.ico (16x16, 32x32, 48x48, 64x64, 128x128, 256x256), falling back to vector rendering if .icns is absent.
    /// </summary>
    public static class IconGenerator
    {
        public static int Main(string[] args)
        {
            string outPath = args != null && args.Length > 0 ? args[0] : @"Resources\AppIcon.ico";
            string icnsPath = args != null && args.Length > 1 ? args[1] : @"Resources\AppIcon.icns";

            string dir = Path.GetDirectoryName(outPath);
            if (!string.IsNullOrEmpty(dir) && !Directory.Exists(dir))
            {
                Directory.CreateDirectory(dir);
            }

            if (File.Exists(icnsPath) && TryConvertIcnsToIco(icnsPath, outPath))
            {
                Console.WriteLine("Converted AppIcon.icns -> Windows multi-res AppIcon.ico at: " + outPath);
                return 0;
            }

            using (Bitmap bmp = RenderIconBitmap(256))
            {
                WriteMultiResolutionIco(bmp, outPath);
            }

            Console.WriteLine("Generated Be Fool icon at: " + outPath);
            return 0;
        }

        private static bool TryConvertIcnsToIco(string icnsPath, string icoOutPath)
        {
            try
            {
                byte[] bytes = File.ReadAllBytes(icnsPath);
                if (bytes.Length < 16 || Encoding.ASCII.GetString(bytes, 0, 4) != "icns")
                {
                    return false;
                }

                // Find the highest-resolution embedded PNG inside the ICNS container (PNG magic: 89 50 4E 47)
                byte[] bestPng = null;
                int pos = 8;
                while (pos + 8 <= bytes.Length)
                {
                    int chunkLen = (bytes[pos + 4] << 24) | (bytes[pos + 5] << 16) | (bytes[pos + 6] << 8) | bytes[pos + 7];
                    if (chunkLen <= 8 || pos + chunkLen > bytes.Length) break;

                    int dataStart = pos + 8;
                    int dataLen = chunkLen - 8;
                    if (dataLen > 16 &&
                        bytes[dataStart] == 0x89 &&
                        bytes[dataStart + 1] == 0x50 &&
                        bytes[dataStart + 2] == 0x4E &&
                        bytes[dataStart + 3] == 0x47)
                    {
                        if (bestPng == null || dataLen > bestPng.Length)
                        {
                            bestPng = new byte[dataLen];
                            Buffer.BlockCopy(bytes, dataStart, bestPng, 0, dataLen);
                        }
                    }

                    pos += chunkLen;
                }

                if (bestPng == null) return false;

                using (MemoryStream ms = new MemoryStream(bestPng))
                using (Bitmap masterBmp = new Bitmap(ms))
                {
                    WriteMultiResolutionIco(masterBmp, icoOutPath);
                }
                return true;
            }
            catch
            {
                return false;
            }
        }

        private static void WriteMultiResolutionIco(Bitmap masterBmp, string outPath)
        {
            int[] sizes = new int[] { 16, 32, 48, 64, 128, 256 };
            List<byte[]> pngFrames = new List<byte[]>();

            foreach (int sz in sizes)
            {
                using (Bitmap resized = new Bitmap(sz, sz, PixelFormat.Format32bppArgb))
                {
                    using (Graphics g = Graphics.FromImage(resized))
                    {
                        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                        g.SmoothingMode = SmoothingMode.HighQuality;
                        g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                        g.Clear(Color.Transparent);
                        g.DrawImage(masterBmp, new Rectangle(0, 0, sz, sz));
                    }
                    using (MemoryStream ms = new MemoryStream())
                    {
                        resized.Save(ms, ImageFormat.Png);
                        pngFrames.Add(ms.ToArray());
                    }
                }
            }

            using (FileStream fs = new FileStream(outPath, FileMode.Create, FileAccess.Write))
            using (BinaryWriter bw = new BinaryWriter(fs))
            {
                // ICONDIR header
                bw.Write((short)0);
                bw.Write((short)1); // 1 = Icon
                bw.Write((short)sizes.Length);

                int offset = 6 + (16 * sizes.Length);
                for (int i = 0; i < sizes.Length; i++)
                {
                    int sz = sizes[i];
                    byte[] data = pngFrames[i];
                    bw.Write((byte)(sz >= 256 ? 0 : sz));
                    bw.Write((byte)(sz >= 256 ? 0 : sz));
                    bw.Write((byte)0);
                    bw.Write((byte)0);
                    bw.Write((short)1);
                    bw.Write((short)32);
                    bw.Write(data.Length);
                    bw.Write(offset);
                    offset += data.Length;
                }

                for (int i = 0; i < pngFrames.Count; i++)
                {
                    bw.Write(pngFrames[i]);
                }
            }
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
