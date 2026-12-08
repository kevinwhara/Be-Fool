using System;
using System.Drawing;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;

namespace CBTAssistant.Presentation
{
    /// <summary>
    /// Lightweight full-screen transparent overlay allowing the user to drag-select
    /// a specific screen region for OCR + AI analysis (Esc or Right-Click to cancel).
    /// </summary>
    public static class RegionSelectionOverlay
    {
        public static Task<Rectangle?> SelectRegionAsync(CancellationToken cancellationToken = default(CancellationToken))
        {
            TaskCompletionSource<Rectangle?> tcs = new TaskCompletionSource<Rectangle?>();

            if (Application.Current == null || Application.Current.Dispatcher == null)
            {
                tcs.TrySetResult(null);
                return tcs.Task;
            }

            Application.Current.Dispatcher.BeginInvoke(new Action(delegate
            {
                try
                {
                    if (cancellationToken.IsCancellationRequested)
                    {
                        tcs.TrySetResult(null);
                        return;
                    }

                    double vLeft = SystemParameters.VirtualScreenLeft;
                    double vTop = SystemParameters.VirtualScreenTop;
                    double vWidth = Math.Max(800, SystemParameters.VirtualScreenWidth);
                    double vHeight = Math.Max(600, SystemParameters.VirtualScreenHeight);

                    Window overlay = new Window
                    {
                        Title = "Be Fool Region Selector",
                        WindowStyle = WindowStyle.None,
                        ResizeMode = ResizeMode.NoResize,
                        AllowsTransparency = true,
                        UseLayoutRounding = true,
                        Background = new SolidColorBrush(System.Windows.Media.Color.FromArgb(68, 0, 0, 0)),
                        Topmost = true,
                        ShowInTaskbar = false,
                        Cursor = Cursors.Cross,
                        Left = vLeft,
                        Top = vTop,
                        Width = vWidth,
                        Height = vHeight
                    };

                    Canvas canvas = new Canvas
                    {
                        Width = vWidth,
                        Height = vHeight,
                        Background = System.Windows.Media.Brushes.Transparent
                    };

                    Border hintPill = new Border
                    {
                        Background = new SolidColorBrush(System.Windows.Media.Color.FromArgb(225, 24, 24, 28)),
                        CornerRadius = new CornerRadius(8),
                        Padding = new Thickness(14, 7, 14, 7),
                        Child = new TextBlock
                        {
                            Text = "Drag to select area  •  ESC / Right-Click to cancel",
                            Foreground = System.Windows.Media.Brushes.White,
                            FontSize = 12,
                            FontWeight = FontWeights.SemiBold
                        }
                    };
                    Canvas.SetLeft(hintPill, Math.Max(20, (SystemParameters.PrimaryScreenWidth - 320) * 0.5));
                    Canvas.SetTop(hintPill, 20);
                    canvas.Children.Add(hintPill);

                    Border selectionRect = new Border
                    {
                        BorderBrush = new SolidColorBrush(System.Windows.Media.Color.FromRgb(192, 57, 43)),
                        BorderThickness = new Thickness(2),
                        Background = new SolidColorBrush(System.Windows.Media.Color.FromArgb(28, 255, 255, 255)),
                        Visibility = Visibility.Collapsed
                    };
                    RenderOptions.SetEdgeMode(selectionRect, EdgeMode.Aliased);
                    canvas.Children.Add(selectionRect);

                    Border sizeBadge = new Border
                    {
                        Background = new SolidColorBrush(System.Windows.Media.Color.FromArgb(230, 192, 57, 43)),
                        CornerRadius = new CornerRadius(4),
                        Padding = new Thickness(6, 2, 6, 2),
                        Visibility = Visibility.Collapsed
                    };
                    TextBlock sizeText = new TextBlock
                    {
                        Foreground = System.Windows.Media.Brushes.White,
                        FontSize = 11,
                        FontWeight = FontWeights.Bold
                    };
                    sizeBadge.Child = sizeText;
                    canvas.Children.Add(sizeBadge);

                    overlay.Content = canvas;

                    bool isDragging = false;
                    System.Windows.Point startPoint = new System.Windows.Point();
                    bool resolved = false;
                    CancellationTokenRegistration ctr = default(CancellationTokenRegistration);

                    Action<Rectangle?> finish = delegate(Rectangle? result)
                    {
                        if (resolved) return;
                        resolved = true;
                        try { ctr.Dispose(); } catch { }
                        try { overlay.Close(); } catch { }
                        tcs.TrySetResult(result);
                    };

                    if (cancellationToken.CanBeCanceled)
                    {
                        ctr = cancellationToken.Register(delegate
                        {
                            if (Application.Current != null && Application.Current.Dispatcher != null)
                            {
                                Application.Current.Dispatcher.BeginInvoke(new Action(delegate { finish(null); }));
                            }
                        });
                    }

                    overlay.KeyDown += delegate(object s, KeyEventArgs e)
                    {
                        if (e.Key == Key.Escape)
                        {
                            e.Handled = true;
                            finish(null);
                        }
                    };

                    overlay.MouseRightButtonDown += delegate(object s, MouseButtonEventArgs e)
                    {
                        e.Handled = true;
                        finish(null);
                    };

                    canvas.MouseLeftButtonDown += delegate(object s, MouseButtonEventArgs e)
                    {
                        isDragging = true;
                        startPoint = e.GetPosition(canvas);
                        Canvas.SetLeft(selectionRect, startPoint.X);
                        Canvas.SetTop(selectionRect, startPoint.Y);
                        selectionRect.Width = 0;
                        selectionRect.Height = 0;
                        selectionRect.Visibility = Visibility.Visible;
                        sizeBadge.Visibility = Visibility.Collapsed;
                        canvas.CaptureMouse();
                    };

                    canvas.MouseMove += delegate(object s, MouseEventArgs e)
                    {
                        if (!isDragging) return;
                        System.Windows.Point cur = e.GetPosition(canvas);
                        double x = Math.Min(startPoint.X, cur.X);
                        double y = Math.Min(startPoint.Y, cur.Y);
                        double w = Math.Abs(cur.X - startPoint.X);
                        double h = Math.Abs(cur.Y - startPoint.Y);

                        Canvas.SetLeft(selectionRect, x);
                        Canvas.SetTop(selectionRect, y);
                        selectionRect.Width = w;
                        selectionRect.Height = h;

                        if (w >= 16 && h >= 16)
                        {
                            sizeText.Text = string.Format("{0} × {1}", (int)w, (int)h);
                            Canvas.SetLeft(sizeBadge, x);
                            Canvas.SetTop(sizeBadge, Math.Max(4, y - 24));
                            sizeBadge.Visibility = Visibility.Visible;
                        }
                        else
                        {
                            sizeBadge.Visibility = Visibility.Collapsed;
                        }
                    };

                    canvas.MouseLeftButtonUp += delegate(object s, MouseButtonEventArgs e)
                    {
                        if (!isDragging) return;
                        isDragging = false;
                        try { canvas.ReleaseMouseCapture(); } catch { }

                        System.Windows.Point cur = e.GetPosition(canvas);
                        double x = Math.Min(startPoint.X, cur.X);
                        double y = Math.Min(startPoint.Y, cur.Y);
                        double w = Math.Abs(cur.X - startPoint.X);
                        double h = Math.Abs(cur.Y - startPoint.Y);

                        if (w < 16 || h < 16)
                        {
                            finish(null);
                            return;
                        }

                        // Convert WPF DIPs relative to virtual screen to physical screen pixels
                        System.Windows.Point topLeftScreenDip = new System.Windows.Point(vLeft + x, vTop + y);
                        System.Windows.Point bottomRightScreenDip = new System.Windows.Point(vLeft + x + w, vTop + y + h);

                        double scaleX = 1.0;
                        double scaleY = 1.0;
                        try
                        {
                            PresentationSource source = PresentationSource.FromVisual(overlay);
                            if (source != null && source.CompositionTarget != null)
                            {
                                Matrix m = source.CompositionTarget.TransformToDevice;
                                scaleX = m.M11;
                                scaleY = m.M22;
                            }
                        }
                        catch { }

                        int physX = (int)Math.Round(topLeftScreenDip.X * scaleX);
                        int physY = (int)Math.Round(topLeftScreenDip.Y * scaleY);
                        int physW = Math.Max(16, (int)Math.Round((bottomRightScreenDip.X - topLeftScreenDip.X) * scaleX));
                        int physH = Math.Max(16, (int)Math.Round((bottomRightScreenDip.Y - topLeftScreenDip.Y) * scaleY));

                        finish(new Rectangle(physX, physY, physW, physH));
                    };

                    overlay.Closed += delegate
                    {
                        finish(null);
                    };

                    overlay.Show();
                    overlay.Activate();
                    overlay.Focus();
                }
                catch
                {
                    tcs.TrySetResult(null);
                }
            }));

            return tcs.Task;
        }
    }
}
