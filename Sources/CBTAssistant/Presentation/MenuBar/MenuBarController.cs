using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using System.Windows.Forms;
using CBTAssistant.App;
using CBTAssistant.Core;
using CBTAssistant.Diagnostics;
using CBTAssistant.Input;
using Microsoft.Win32;

namespace CBTAssistant.Presentation
{
    /// <summary>
    /// Manages the Windows System Tray (NotifyIcon) status indicator, context menu, and power sleep/wake observers.
    /// </summary>
    public sealed class MenuBarController : IDisposable
    {
        private NotifyIcon _notifyIcon;
        private ContextMenuStrip _contextMenu;
        private readonly AppCoordinator _coordinator;
        private bool _isSetup;

        public NotifyIcon NotifyIcon { get { return _notifyIcon; } }

        public MenuBarController()
            : this(AppCoordinator.Shared)
        {
        }

        public MenuBarController(AppCoordinator coordinator)
        {
            _coordinator = coordinator ?? AppCoordinator.Shared;
        }

        public void Setup()
        {
            if (_isSetup) return;
            _isSetup = true;

            _contextMenu = new ContextMenuStrip();
            _notifyIcon = new NotifyIcon();
            _notifyIcon.ContextMenuStrip = _contextMenu;
            _notifyIcon.Visible = true;
            _notifyIcon.DoubleClick += delegate { HandleOpenDashboard(); };

            UpdateStatusIcon();
            RebuildMenu();

            _coordinator.StateChanged += OnCoordinatorStateChanged;
            SystemEvents.PowerModeChanged += OnPowerModeChanged;

            CBTLogger.Shared.Info(CBTLogger.Shared.Lifecycle, "MenuBarController (System Tray NotifyIcon) setup complete");
        }

        private void OnCoordinatorStateChanged(object sender, EventArgs e)
        {
            if (System.Windows.Application.Current != null && System.Windows.Application.Current.Dispatcher != null)
            {
                System.Windows.Application.Current.Dispatcher.BeginInvoke(new Action(delegate
                {
                    UpdateStatusIcon();
                    RebuildMenu();
                }));
            }
            else
            {
                UpdateStatusIcon();
                RebuildMenu();
            }
        }

        private void OnPowerModeChanged(object sender, PowerModeChangedEventArgs e)
        {
            if (e.Mode == PowerModes.Suspend)
            {
                CBTLogger.Shared.Info(CBTLogger.Shared.Lifecycle, "System sleep detected; cancelling active background processes");
                if (_coordinator.ProcessingStatus.IsBusy)
                {
                    _coordinator.CancelActiveWorkflow();
                }
            }
            else if (e.Mode == PowerModes.Resume)
            {
                CBTLogger.Shared.Info(CBTLogger.Shared.Lifecycle, "System wake detected; background services restored");
                RebuildMenu();
            }
        }

        public void UpdateStatusIcon()
        {
            if (_notifyIcon == null) return;

            Color badgeColor;
            if (!_coordinator.IsServiceActive)
            {
                badgeColor = Color.FromArgb(230, 126, 34); // Amber paused
            }
            else if (_coordinator.ProcessingStatus.IsBusy)
            {
                badgeColor = Color.FromArgb(52, 152, 219); // Blue busy
            }
            else if (_coordinator.ProcessingStatus.Kind == ProcessingStateKind.Failed)
            {
                badgeColor = Color.FromArgb(214, 48, 49); // Red error
            }
            else
            {
                badgeColor = Color.FromArgb(192, 57, 43); // Be Fool Crimson Ready
            }

            Icon oldIcon = _notifyIcon.Icon;
            _notifyIcon.Icon = CreateTrayIcon(badgeColor);
            if (oldIcon != null)
            {
                try { oldIcon.Dispose(); } catch { }
            }

            string tip = string.Format("Be Fool: {0}", _coordinator.IsServiceActive ? _coordinator.ProcessingStatus.DisplayText : "Paused");
            if (tip.Length > 63) tip = tip.Substring(0, 63);
            _notifyIcon.Text = tip;
        }

        public void RebuildMenu()
        {
            if (_contextMenu == null) return;

            _contextMenu.Items.Clear();

            string headerTitle = string.Format("Be Fool — {0}", _coordinator.IsServiceActive ? _coordinator.ProcessingStatus.DisplayText : "Paused");
            ToolStripMenuItem headerItem = new ToolStripMenuItem(headerTitle);
            headerItem.Enabled = false;
            _contextMenu.Items.Add(headerItem);

            string shortcutTitle;
            if (_coordinator.ShortcutStatus.Kind == ShortcutStatusKind.Registered)
            {
                shortcutTitle = string.Format("Shortcut: {0} (Active)", _coordinator.ShortcutStatus.Detail);
            }
            else if (_coordinator.ShortcutStatus.Kind == ShortcutStatusKind.Error)
            {
                shortcutTitle = string.Format("Shortcut Error: {0}", _coordinator.ShortcutStatus.Detail);
            }
            else
            {
                shortcutTitle = "Shortcut: Disabled";
            }

            ToolStripMenuItem shortcutItem = new ToolStripMenuItem(shortcutTitle);
            shortcutItem.Enabled = false;
            _contextMenu.Items.Add(shortcutItem);

            string regionShortcutTitle;
            if (_coordinator.RegionShortcutStatus.Kind == ShortcutStatusKind.Registered)
            {
                regionShortcutTitle = string.Format("Select Area: {0} (Active)", _coordinator.RegionShortcutStatus.Detail);
            }
            else if (_coordinator.RegionShortcutStatus.Kind == ShortcutStatusKind.Error)
            {
                regionShortcutTitle = string.Format("Select Area Error: {0}", _coordinator.RegionShortcutStatus.Detail);
            }
            else
            {
                regionShortcutTitle = "Select Area: Disabled";
            }
            ToolStripMenuItem regionShortcutItem = new ToolStripMenuItem(regionShortcutTitle);
            regionShortcutItem.Enabled = false;
            _contextMenu.Items.Add(regionShortcutItem);

            _contextMenu.Items.Add(new ToolStripSeparator());

            ToolStripMenuItem openDashboardItem = new ToolStripMenuItem("Open Dashboard");
            openDashboardItem.Click += delegate { HandleOpenDashboard(); };
            _contextMenu.Items.Add(openDashboardItem);

            ToolStripMenuItem captureNowItem = new ToolStripMenuItem("Capture & Analyze Now");
            captureNowItem.Click += delegate { _coordinator.HandleShortcutTriggered(); };
            _contextMenu.Items.Add(captureNowItem);

            ToolStripMenuItem selectAreaNowItem = new ToolStripMenuItem("Select Area & Analyze");
            selectAreaNowItem.Click += delegate { _coordinator.HandleRegionShortcutTriggered(); };
            _contextMenu.Items.Add(selectAreaNowItem);

            string toggleShortcutTitle = _coordinator.ShortcutConfiguration.IsEnabled ? "Disable Shortcut" : "Enable Shortcut";
            ToolStripMenuItem toggleShortcutItem = new ToolStripMenuItem(toggleShortcutTitle);
            toggleShortcutItem.Click += delegate { HandleToggleShortcut(); };
            _contextMenu.Items.Add(toggleShortcutItem);

            string serviceToggleTitle = _coordinator.IsServiceActive ? "Pause Services" : "Resume Services";
            ToolStripMenuItem toggleServicesItem = new ToolStripMenuItem(serviceToggleTitle);
            toggleServicesItem.Click += delegate { HandleToggleServices(); };
            _contextMenu.Items.Add(toggleServicesItem);

            if (_coordinator.ProcessingStatus.Kind != ProcessingStateKind.Idle)
            {
                ToolStripMenuItem resetItem = new ToolStripMenuItem("Reset Status");
                resetItem.Click += delegate
                {
                    _coordinator.CancelActiveWorkflow();
                    _coordinator.UpdateProcessingStatus(ProcessingStatus.Idle);
                };
                _contextMenu.Items.Add(resetItem);
            }

            _contextMenu.Items.Add(new ToolStripSeparator());

            ToolStripMenuItem quitItem = new ToolStripMenuItem("Quit Be Fool");
            quitItem.Click += delegate { _coordinator.QuitApplication(); };
            _contextMenu.Items.Add(quitItem);
        }

        private void HandleOpenDashboard()
        {
            _coordinator.ShowDashboard();
        }

        private void HandleToggleShortcut()
        {
            ShortcutConfiguration updated = _coordinator.ShortcutConfiguration.Clone();
            updated.IsEnabled = !updated.IsEnabled;
            _coordinator.UpdateShortcutConfiguration(updated);
        }

        private void HandleToggleServices()
        {
            _coordinator.IsServiceActive = !_coordinator.IsServiceActive;
            CBTLogger.Shared.Info(CBTLogger.Shared.Lifecycle, "Service active state changed to: " + _coordinator.IsServiceActive);
        }

        private static Bitmap _cachedBaseAppBitmap;

        private static Bitmap GetBaseAppBitmap()
        {
            if (_cachedBaseAppBitmap != null) return _cachedBaseAppBitmap;
            try
            {
                System.Reflection.Assembly entry = System.Reflection.Assembly.GetEntryAssembly();
                string exePath = entry != null ? entry.Location : null;
                if (!string.IsNullOrEmpty(exePath) && System.IO.File.Exists(exePath))
                {
                    using (Icon assoc = Icon.ExtractAssociatedIcon(exePath))
                    {
                        if (assoc != null)
                        {
                            _cachedBaseAppBitmap = assoc.ToBitmap();
                            return _cachedBaseAppBitmap;
                        }
                    }
                }
            }
            catch
            {
            }
            return null;
        }

        private static Icon CreateTrayIcon(Color accentColor)
        {
            using (Bitmap bmp = new Bitmap(32, 32))
            {
                using (Graphics g = Graphics.FromImage(bmp))
                {
                    g.SmoothingMode = SmoothingMode.AntiAlias;
                    g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                    g.Clear(Color.Transparent);

                    Bitmap baseAppBmp = GetBaseAppBitmap();
                    if (baseAppBmp != null)
                    {
                        g.DrawImage(baseAppBmp, new Rectangle(0, 0, 32, 32));
                        using (SolidBrush statusDot = new SolidBrush(accentColor))
                        using (Pen dotBorder = new Pen(Color.FromArgb(24, 24, 28), 1.5f))
                        {
                            g.FillEllipse(statusDot, 21, 21, 10, 10);
                            g.DrawEllipse(dotBorder, 21, 21, 10, 10);
                        }
                    }
                    else
                    {
                        using (SolidBrush bgBrush = new SolidBrush(Color.FromArgb(24, 24, 28)))
                        {
                            g.FillEllipse(bgBrush, 1, 1, 30, 30);
                        }

                        using (Pen ringPen = new Pen(accentColor, 2.5f))
                        {
                            g.DrawEllipse(ringPen, 2, 2, 28, 28);
                        }

                        using (Font f = new Font("Segoe UI", 10.5f, FontStyle.Bold, GraphicsUnit.Pixel))
                        using (SolidBrush textBrush = new SolidBrush(Color.White))
                        using (StringFormat sf = new StringFormat())
                        {
                            sf.Alignment = StringAlignment.Center;
                            sf.LineAlignment = StringAlignment.Center;
                            g.DrawString("BF", f, textBrush, new RectangleF(0, 1, 32, 30), sf);
                        }
                    }
                }

                IntPtr hIcon = bmp.GetHicon();
                try
                {
                    using (Icon temp = Icon.FromHandle(hIcon))
                    {
                        return (Icon)temp.Clone();
                    }
                }
                finally
                {
                    DestroyIcon(hIcon);
                }
            }
        }

        public void Dispose()
        {
            _coordinator.StateChanged -= OnCoordinatorStateChanged;
            SystemEvents.PowerModeChanged -= OnPowerModeChanged;

            if (_notifyIcon != null)
            {
                _notifyIcon.Visible = false;
                _notifyIcon.Dispose();
                _notifyIcon = null;
            }
            if (_contextMenu != null)
            {
                _contextMenu.Dispose();
                _contextMenu = null;
            }
        }

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool DestroyIcon(IntPtr hIcon);
    }
}
