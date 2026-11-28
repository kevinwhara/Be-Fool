using System;
using System.Drawing;

namespace CBTAssistant.Capture
{
    public enum CaptureSourceKind
    {
        FullDisplay,
        ApplicationWindow
    }

    public sealed class CaptureSource
    {
        public string Id { get; private set; }
        public string Name { get; private set; }
        public CaptureSourceKind Kind { get; private set; }
        public Size Dimensions { get; private set; }

        public CaptureSource(string id, string name, CaptureSourceKind kind, Size dimensions)
        {
            Id = id;
            Name = name;
            Kind = kind;
            Dimensions = dimensions;
        }
    }

    /// <summary>
    /// Holds a single captured frame strictly in volatile RAM (Bitmap).
    /// </summary>
    public sealed class CapturedFrame : IDisposable
    {
        public Bitmap Image { get; private set; }
        private readonly int _width;
        private readonly int _height;
        public int Width { get { return Image != null ? Image.Width : _width; } }
        public int Height { get { return Image != null ? Image.Height : _height; } }
        public DateTime CapturedAt { get; private set; }

        public CapturedFrame(Bitmap image)
        {
            if (image == null) throw new ArgumentNullException("image");
            Image = image;
            _width = image.Width;
            _height = image.Height;
            CapturedAt = DateTime.UtcNow;
        }

        public void ReleaseImageMemory()
        {
            if (Image != null)
            {
                try { Image.Dispose(); } catch { }
                Image = null;
            }
        }

        public void Dispose()
        {
            ReleaseImageMemory();
        }
    }
}
