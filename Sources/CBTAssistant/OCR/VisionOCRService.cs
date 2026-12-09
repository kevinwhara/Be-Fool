using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using CBTAssistant.Core;
using CBTAssistant.Diagnostics;
using Windows.Foundation;
using Windows.Globalization;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;
using Windows.Storage.Streams;

namespace CBTAssistant.OCR
{
    public interface IOCREngine
    {
        Task<OCRResult> RecognizeTextAsync(Bitmap image, List<string> languages);
    }

    /// <summary>
    /// Native Windows Media OCR engine (Windows.Media.Ocr.OcrEngine) processing captured Bitmaps
    /// completely in-memory via InMemoryRandomAccessStream without touching the disk.
    /// </summary>
    public sealed class VisionOCRService : IOCREngine
    {
        public static readonly VisionOCRService Shared = new VisionOCRService();

        private static readonly object _engineLock = new object();
        private static readonly Dictionary<string, OcrEngine> _engineCache = new Dictionary<string, OcrEngine>(StringComparer.OrdinalIgnoreCase);
        private static OcrEngine _profileDefaultEngine;
        private static readonly System.Text.RegularExpressions.Regex QuestionAnchorRegex =
            new System.Text.RegularExpressions.Regex(@"^(?:Soal\s+(?:Nomor\s+)?\d+|Pertanyaan\s+\d+|Question\s+\d+|No\.\s*\d+)", System.Text.RegularExpressions.RegexOptions.IgnoreCase | System.Text.RegularExpressions.RegexOptions.Compiled);

        private static readonly ColorMatrix DarkThemeInvertMatrix = new ColorMatrix(new float[][]
        {
            new float[] { -1.25f,  0,      0,     0, 0 },
            new float[] {  0,     -1.25f,  0,     0, 0 },
            new float[] {  0,      0,     -1.25f, 0, 0 },
            new float[] {  0,      0,      0,     1, 0 },
            new float[] {  1.05f,  1.05f,  1.05f, 0, 1 }
        });

        private static readonly ColorMatrix LightThemeContrastMatrix = new ColorMatrix(new float[][]
        {
            new float[] {  1.22f,  0,      0,     0, 0 },
            new float[] {  0,      1.22f,  0,     0, 0 },
            new float[] {  0,      0,      1.22f, 0, 0 },
            new float[] {  0,      0,      0,     1, 0 },
            new float[] { -0.10f, -0.10f, -0.10f, 0, 1 }
        });

        public VisionOCRService()
        {
        }

        public Task<OCRResult> RecognizeTextAsync(Bitmap image, List<string> languages)
        {
            return RecognizeTextAsync(image, languages, false);
        }

        public async Task<OCRResult> RecognizeTextAsync(Bitmap image, List<string> languages, bool isRegionCapture)
        {
            if (image == null)
            {
                throw CBTError.OCRRecognitionFailed("Image is null.");
            }

            Stopwatch sw = Stopwatch.StartNew();

            try
            {
                OcrEngine engine = CreateEngine(languages);
                if (engine == null)
                {
                    throw CBTError.OCRRecognitionFailed("Windows.Media.Ocr engine is not available for current user profile languages.");
                }

                float origWidth = Math.Max(1, image.Width);
                float origHeight = Math.Max(1, image.Height);

                // Adaptive upscaling: small/cropped regions get up to 2.0x (crucial for small 11-13px CBT fonts),
                // while full-screen 1080p/1440p gets up to 1.5x and 2880x1800 gets 1.25x (capped at 3600px wide).
                bool shouldUpscale = origWidth >= 32 && origHeight >= 24 && origWidth <= 3200;
                float scale = 1.0f;
                if (shouldUpscale)
                {
                    float maxScale = origWidth < 1400 ? 2.0f : 1.5f;
                    scale = Math.Min(maxScale, Math.Max(1.15f, 3600.0f / origWidth));
                    if (origHeight * scale > 2400.0f)
                    {
                        scale = Math.Max(1.0f, 2400.0f / origHeight);
                    }
                }
                int targetW = Math.Max(1, (int)Math.Round(origWidth * scale));
                int targetH = Math.Max(1, (int)Math.Round(origHeight * scale));

                List<RecognizedTextLine> recognizedLines = new List<RecognizedTextLine>();

                Bitmap ocrBitmap = image;
                bool ownsOcrBitmap = false;
                bool isDark = IsDarkThemeImage(image);
                // Always preprocess (upscale or contrast-boost / dark-invert) so low-contrast gray badges & text are crisp for Windows.Media.Ocr
                ocrBitmap = new Bitmap(targetW, targetH, PixelFormat.Format32bppPArgb);
                ownsOcrBitmap = true;
                using (Graphics g = Graphics.FromImage(ocrBitmap))
                {
                    g.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic;
                    g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.HighQuality;
                    g.PixelOffsetMode = System.Drawing.Drawing2D.PixelOffsetMode.HighQuality;
                    g.CompositingQuality = System.Drawing.Drawing2D.CompositingQuality.HighQuality;

                    using (ImageAttributes ia = new ImageAttributes())
                    {
                        ia.SetColorMatrix(isDark ? DarkThemeInvertMatrix : LightThemeContrastMatrix);
                        g.DrawImage(image, new Rectangle(0, 0, targetW, targetH), 0, 0, image.Width, image.Height, GraphicsUnit.Pixel, ia);
                    }
                }

                try
                {
                    using (SoftwareBitmap softwareBitmap = CreateSoftwareBitmapDirect(ocrBitmap))
                    {
                        OcrResult winOcrResult = await AwaitWinRT(engine.RecognizeAsync(softwareBitmap)).ConfigureAwait(false);
                        if (winOcrResult != null && winOcrResult.Lines != null)
                        {
                            foreach (OcrLine line in winOcrResult.Lines)
                            {
                                if (string.IsNullOrWhiteSpace(line.Text)) continue;

                                RectangleF normBox = ComputeNormalizedBoundingBox(line, targetW, targetH);
                                recognizedLines.Add(new RecognizedTextLine(line.Text.Trim(), 0.96f, normBox));
                            }
                        }
                    }
                }
                finally
                {
                    if (ownsOcrBitmap && ocrBitmap != null)
                    {
                        ocrBitmap.Dispose();
                    }
                }

                List<RecognizedTextLine> sortedLines = SortTextLines(recognizedLines, isRegionCapture);
                sw.Stop();

                CBTLogger.Shared.Info(
                    CBTLogger.Shared.OCR,
                    string.Format("Windows Media OCR recognized {0} lines in {1:F2}s", sortedLines.Count, sw.Elapsed.TotalSeconds)
                );

                return new OCRResult(sortedLines, languages, sw.Elapsed.TotalSeconds);
            }
            catch (CBTError)
            {
                throw;
            }
            catch (Exception ex)
            {
                throw CBTError.OCRRecognitionFailed(ex.Message);
            }
        }

        private static SoftwareBitmap CreateSoftwareBitmapDirect(Bitmap bmp)
        {
            int w = bmp.Width;
            int h = bmp.Height;
            BitmapData data = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppPArgb);
            try
            {
                int rowBytes = w * 4;
                byte[] pixels = new byte[rowBytes * h];
                int stride = data.Stride;
                if (stride == rowBytes)
                {
                    Marshal.Copy(data.Scan0, pixels, 0, pixels.Length);
                }
                else
                {
                    for (int y = 0; y < h; y++)
                    {
                        IntPtr srcRow = new IntPtr(data.Scan0.ToInt64() + (long)y * stride);
                        Marshal.Copy(srcRow, pixels, y * rowBytes, rowBytes);
                    }
                }

                using (DataWriter writer = new DataWriter())
                {
                    writer.WriteBytes(pixels);
                    IBuffer buffer = writer.DetachBuffer();
                    return SoftwareBitmap.CreateCopyFromBuffer(buffer, BitmapPixelFormat.Bgra8, w, h, BitmapAlphaMode.Premultiplied);
                }
            }
            finally
            {
                bmp.UnlockBits(data);
            }
        }

        private static Task<T> AwaitWinRT<T>(IAsyncOperation<T> operation)
        {
            TaskCompletionSource<T> tcs = new TaskCompletionSource<T>();
            operation.Completed = delegate(IAsyncOperation<T> asyncInfo, AsyncStatus asyncStatus)
            {
                try
                {
                    if (asyncStatus == AsyncStatus.Completed)
                    {
                        tcs.TrySetResult(asyncInfo.GetResults());
                    }
                    else if (asyncStatus == AsyncStatus.Canceled)
                    {
                        tcs.TrySetCanceled();
                    }
                    else
                    {
                        Exception err = asyncInfo.ErrorCode ?? new Exception("WinRT async operation failed.");
                        tcs.TrySetException(err);
                    }
                }
                catch (Exception ex)
                {
                    tcs.TrySetException(ex);
                }
            };
            return tcs.Task;
        }

        private static OcrEngine CreateEngine(List<string> languages)
        {
            lock (_engineLock)
            {
                if (languages != null)
                {
                    foreach (string langTag in languages)
                    {
                        if (string.IsNullOrWhiteSpace(langTag)) continue;
                        OcrEngine cached;
                        if (_engineCache.TryGetValue(langTag, out cached) && cached != null)
                        {
                            return cached;
                        }

                        try
                        {
                            Language lang = new Language(langTag);
                            if (OcrEngine.IsLanguageSupported(lang))
                            {
                                OcrEngine byLang = OcrEngine.TryCreateFromLanguage(lang);
                                if (byLang != null)
                                {
                                    _engineCache[langTag] = byLang;
                                    return byLang;
                                }
                            }
                        }
                        catch
                        {
                        }
                    }
                }

                if (_profileDefaultEngine == null)
                {
                    _profileDefaultEngine = OcrEngine.TryCreateFromUserProfileLanguages();
                }
                return _profileDefaultEngine;
            }
        }

        private static RectangleF ComputeNormalizedBoundingBox(OcrLine line, float imgWidth, float imgHeight)
        {
            if (line.Words == null || line.Words.Count == 0)
            {
                return new RectangleF(0, 0, 0, 0);
            }

            double minX = double.MaxValue;
            double minY = double.MaxValue;
            double maxX = double.MinValue;
            double maxY = double.MinValue;

            foreach (OcrWord word in line.Words)
            {
                Windows.Foundation.Rect r = word.BoundingRect;
                if (r.X < minX) minX = r.X;
                if (r.Y < minY) minY = r.Y;
                if (r.X + r.Width > maxX) maxX = r.X + r.Width;
                if (r.Y + r.Height > maxY) maxY = r.Y + r.Height;
            }

            float normX = (float)(minX / imgWidth);
            // Convert top-down pixel Y to normalized bottom-to-top Y
            float normY = 1.0f - (float)(maxY / imgHeight);
            float normW = (float)((maxX - minX) / imgWidth);
            float normH = (float)((maxY - minY) / imgHeight);

            return new RectangleF(normX, normY, normW, normH);
        }

        /// <summary>
        /// Sorts recognized text lines in natural reading order (top-to-bottom, left-to-right),
        /// and merges fragments that lie on the same horizontal row and column into a single line
        /// while filtering out right-hand navigation grid numbers when a multi-column layout is present.
        /// BoundingBox.Y uses normalized bottom-to-top coordinates (larger Y = higher on screen).
        /// </summary>
        public static List<RecognizedTextLine> SortTextLines(List<RecognizedTextLine> lines)
        {
            return SortTextLines(lines, false);
        }

        public static List<RecognizedTextLine> SortTextLines(List<RecognizedTextLine> lines, bool isRegionCapture)
        {
            if (lines == null || lines.Count == 0) return new List<RecognizedTextLine>();

            // If this is a real multi-line screen OCR (with non-empty bounding boxes),
            // use a tight row tolerance based on line height and merge horizontal fragments on the same row.
            int validLayoutBoxes = 0;
            foreach (RecognizedTextLine l in lines)
            {
                if (l.BoundingBox.Height > 0 && l.BoundingBox.Height <= 0.16f)
                {
                    validLayoutBoxes++;
                }
            }
            bool hasRealLayoutBoxes = lines.Count >= (isRegionCapture ? 2 : 6) && validLayoutBoxes >= (lines.Count * 2) / 3;

            if (!hasRealLayoutBoxes)
            {
                List<RecognizedTextLine> copy = new List<RecognizedTextLine>(lines);
                copy.Sort(delegate(RecognizedTextLine a, RecognizedTextLine b)
                {
                    float verticalThreshold = 0.025f;
                    float diffY = a.BoundingBox.Y - b.BoundingBox.Y;
                    if (Math.Abs(diffY) > verticalThreshold)
                    {
                        return b.BoundingBox.Y.CompareTo(a.BoundingBox.Y);
                    }
                    return a.BoundingBox.X.CompareTo(b.BoundingBox.X);
                });
                return copy;
            }

            // 1. For full-screen captures, filter out browser bar and sidebar navigation grid numbers.
            //    For Select Area captures, preserve every line inside the user's selected region.
            List<RecognizedTextLine> filtered = new List<RecognizedTextLine>();
            if (isRegionCapture)
            {
                foreach (RecognizedTextLine l in lines)
                {
                    if (!string.IsNullOrWhiteSpace(l.Text))
                    {
                        filtered.Add(l);
                    }
                }
            }
            else
            {
                foreach (RecognizedTextLine l in lines)
                {
                    string t = (l.Text ?? string.Empty).Trim();
                    if (string.IsNullOrEmpty(t)) continue;

                    // Strip top browser tab & address bar rows (top 4.5% of screen: Y >= 0.955)
                    if (l.BoundingBox.Y >= 0.955f)
                    {
                        continue;
                    }

                    // Strip left or right sidebar navigation grid numbers & timer headers
                    if (l.BoundingBox.X >= 0.65f || (l.BoundingBox.X <= 0.25f && (l.BoundingBox.X + l.BoundingBox.Width) <= 0.27f))
                    {
                        if (IsPureNumberSequence(t) ||
                            t.IndexOf("Navigasi", StringComparison.OrdinalIgnoreCase) >= 0 ||
                            t.IndexOf("Nomor Soal", StringComparison.OrdinalIgnoreCase) >= 0 ||
                            t.IndexOf("Daftar Soal", StringComparison.OrdinalIgnoreCase) >= 0 ||
                            t.IndexOf("Waktu Tersisa", StringComparison.OrdinalIgnoreCase) >= 0)
                        {
                            continue;
                        }
                    }

                    filtered.Add(l);
                }
            }

            if (filtered.Count == 0)
            {
                filtered = new List<RecognizedTextLine>(lines);
            }

            // 1b. For full-screen captures, if a "Soal Nomor X" anchor exists, softly exclude far-left sidebars
            //     while keeping a generous 15% left margin so left-aligned radio buttons (O A / O B) are never dropped.
            if (!isRegionCapture)
            {
                RecognizedTextLine questionAnchor = null;
                foreach (RecognizedTextLine l in filtered)
                {
                    string t = (l.Text ?? string.Empty).Trim();
                    if (QuestionAnchorRegex.IsMatch(t))
                    {
                        questionAnchor = l;
                        break;
                    }
                }

                if (questionAnchor != null)
                {
                    float minCardX = Math.Max(0.0f, questionAnchor.BoundingBox.X - 0.15f);
                    float maxCardY = Math.Min(1.0f, questionAnchor.BoundingBox.Y + 0.03f);
                    List<RecognizedTextLine> cardScoped = new List<RecognizedTextLine>();
                    foreach (RecognizedTextLine l in filtered)
                    {
                        if (l.BoundingBox.X >= minCardX && l.BoundingBox.Y <= maxCardY)
                        {
                            cardScoped.Add(l);
                        }
                    }
                    if (cardScoped.Count >= 2)
                    {
                        filtered = cardScoped;
                    }
                }
            }

            // 2. Sort strictly by vertical center descending (top to bottom)
            filtered.Sort(delegate(RecognizedTextLine a, RecognizedTextLine b)
            {
                float centerA = a.BoundingBox.Y + (a.BoundingBox.Height * 0.5f);
                float centerB = b.BoundingBox.Y + (b.BoundingBox.Height * 0.5f);
                return centerB.CompareTo(centerA);
            });

            // 3. Group fragments into horizontal rows using tight vertical tolerance (0.008f)
            List<List<RecognizedTextLine>> rows = new List<List<RecognizedTextLine>>();
            foreach (RecognizedTextLine item in filtered)
            {
                float itemCenterY = item.BoundingBox.Y + (item.BoundingBox.Height * 0.5f);
                bool placed = false;

                foreach (List<RecognizedTextLine> row in rows)
                {
                    RecognizedTextLine anchor = row[0];
                    float anchorCenterY = anchor.BoundingBox.Y + (anchor.BoundingBox.Height * 0.5f);
                    float tol = Math.Max(0.0075f, Math.Min(0.035f, Math.Max(anchor.BoundingBox.Height, item.BoundingBox.Height) * 0.70f));
                    if (Math.Abs(itemCenterY - anchorCenterY) <= tol)
                    {
                        row.Add(item);
                        placed = true;
                        break;
                    }
                }

                if (!placed)
                {
                    rows.Add(new List<RecognizedTextLine> { item });
                }
            }

            // 4. Within each row, sort left-to-right and merge horizontally adjacent fragments
            // (e.g. "O" + "A" + "Shalat Idul Adha" -> "O A Shalat Idul Adha")
            List<RecognizedTextLine> mergedResult = new List<RecognizedTextLine>();
            foreach (List<RecognizedTextLine> row in rows)
            {
                row.Sort(delegate(RecognizedTextLine a, RecognizedTextLine b)
                {
                    return a.BoundingBox.X.CompareTo(b.BoundingBox.X);
                });

                RecognizedTextLine current = row[0];
                for (int i = 1; i < row.Count; i++)
                {
                    RecognizedTextLine next = row[i];
                    float currentRight = current.BoundingBox.X + current.BoundingBox.Width;
                    float gapX = next.BoundingBox.X - currentRight;

                    // Merge if on the same visual column (horizontal gap < 6.5% of screen width)
                    if (gapX < 0.065f)
                    {
                        string combinedText = (current.Text + " " + next.Text).Trim();
                        float minX = Math.Min(current.BoundingBox.X, next.BoundingBox.X);
                        float minY = Math.Min(current.BoundingBox.Y, next.BoundingBox.Y);
                        float maxX = Math.Max(currentRight, next.BoundingBox.X + next.BoundingBox.Width);
                        float maxY = Math.Max(current.BoundingBox.Y + current.BoundingBox.Height, next.BoundingBox.Y + next.BoundingBox.Height);
                        float avgConf = (current.Confidence + next.Confidence) * 0.5f;

                        current = new RecognizedTextLine(
                            combinedText,
                            avgConf,
                            new RectangleF(minX, minY, maxX - minX, maxY - minY)
                        );
                    }
                    else
                    {
                        mergedResult.Add(current);
                        current = next;
                    }
                }
                mergedResult.Add(current);
            }

            return mergedResult;
        }

        private static bool IsPureNumberSequence(string text)
        {
            if (string.IsNullOrWhiteSpace(text)) return false;
            string[] parts = text.Split(new[] { ' ', '\t' }, StringSplitOptions.RemoveEmptyEntries);
            if (parts.Length == 0) return false;
            foreach (string p in parts)
            {
                int n;
                if (!int.TryParse(p, out n)) return false;
            }
            return true;
        }

        private static bool IsDarkThemeImage(Bitmap bmp)
        {
            try
            {
                // Fast LockBits luminance sampling instead of slow GDI+ GetPixel calls
                int w = bmp.Width;
                int h = bmp.Height;
                BitmapData data = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
                try
                {
                    int stride = Math.Abs(data.Stride);
                    int stepX = Math.Max(1, w / 16);
                    int stepY = Math.Max(1, h / 16);
                    long sumLum = 0;
                    int count = 0;
                    byte[] rowBuf = new byte[stride];

                    for (int y = stepY; y < h; y += stepY)
                    {
                        IntPtr rowPtr = new IntPtr(data.Scan0.ToInt64() + (long)y * data.Stride);
                        System.Runtime.InteropServices.Marshal.Copy(rowPtr, rowBuf, 0, stride);
                        for (int x = stepX; x < w; x += stepX)
                        {
                            int idx = x * 4;
                            if (idx + 2 < stride)
                            {
                                int b = rowBuf[idx];
                                int g = rowBuf[idx + 1];
                                int r = rowBuf[idx + 2];
                                sumLum += (r * 299 + g * 587 + b * 114) / 1000;
                                count++;
                            }
                        }
                    }
                    return count > 0 && (sumLum / count) < 85;
                }
                finally
                {
                    bmp.UnlockBits(data);
                }
            }
            catch
            {
                return false;
            }
        }
    }
}
