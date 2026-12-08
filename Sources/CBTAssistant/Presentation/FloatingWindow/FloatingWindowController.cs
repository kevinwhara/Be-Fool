using System;
using System.Collections.Generic;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Effects;
using CBTAssistant.AI;
using CBTAssistant.App;
using CBTAssistant.Core;
using CBTAssistant.Diagnostics;
using CBTAssistant.Parser;

namespace CBTAssistant.Presentation
{
    /// <summary>
    /// Manages the compact non-activating floating WPF Window (WS_EX_NOACTIVATE | WS_EX_TOPMOST)
    /// for instant question analysis display without stealing focus from the active CBT window.
    /// </summary>
    public sealed class FloatingWindowController
    {
        public Window Panel { get; private set; }
        private readonly AppCoordinator _coordinator;
        private CancellationTokenSource _dismissCts;
        private long _dismissGeneration;
        private Border _rootCard;
        private StackPanel _contentStack;
        private bool _showAllOptions;

        private static readonly Brush AccentRedBrush = CreateFrozenBrush(255, 192, 57, 43);
        private static readonly Brush AccentRedBadgeBg = CreateFrozenBrush(38, 192, 57, 43);
        private static readonly Brush AccentRedRowBg = CreateFrozenBrush(24, 192, 57, 43);
        private static readonly Brush CardBgBrush = CreateFrozenBrush(248, 255, 255, 255);
        private static readonly Brush CardBorderBrush = CreateFrozenBrush(40, 0, 0, 0);
        private static readonly Brush SectionCardBg = CreateFrozenBrush(255, 245, 245, 247);
        private static readonly Brush DividerBrush = CreateFrozenBrush(25, 0, 0, 0);
        private static readonly Brush TextDarkBrush = CreateFrozenBrush(255, 25, 25, 28);
        private static readonly Brush TextMutedBrush = CreateFrozenBrush(255, 120, 120, 125);
        private static readonly Brush HeaderLabelBrush = CreateFrozenBrush(255, 130, 130, 135);

        private static Brush CreateFrozenBrush(byte a, byte r, byte g, byte b)
        {
            SolidColorBrush brush = new SolidColorBrush(Color.FromArgb(a, r, g, b));
            if (brush.CanFreeze) brush.Freeze();
            return brush;
        }

        public double AutoDismissDuration { get; set; }
        public bool IsDismissCancelled { get; private set; }

        public FloatingWindowController()
            : this(AppCoordinator.Shared)
        {
        }

        public FloatingWindowController(AppCoordinator coordinator)
        {
            _coordinator = coordinator;
            AutoDismissDuration = 12.0;
            if (_coordinator != null)
            {
                _coordinator.StateChanged += OnCoordinatorStateChanged;
            }
        }

        public bool IsVisible
        {
            get { return Panel != null && Panel.IsVisible; }
        }

        public void SetupPanel()
        {
            if (Panel != null) return;
            if (Application.Current == null) return;

            Window win = new Window();
            win.Title = "Be Fool Floating Result";
            win.Width = 420;
            win.SizeToContent = SizeToContent.Height;
            win.WindowStyle = WindowStyle.None;
            win.ResizeMode = ResizeMode.NoResize;
            win.AllowsTransparency = true;
            win.Background = Brushes.Transparent;
            win.Topmost = true;
            win.ShowInTaskbar = false;
            win.ShowActivated = false; // Crucial: never steal focus from active CBT window

            win.SourceInitialized += delegate
            {
                IntPtr hwnd = new WindowInteropHelper(win).Handle;
                if (hwnd != IntPtr.Zero)
                {
                    int exStyle = GetWindowLong(hwnd, GWL_EXSTYLE);
                    SetWindowLong(hwnd, GWL_EXSTYLE, exStyle | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW);
                }
            };

            _rootCard = new Border();
            _rootCard.Width = 410;
            _rootCard.Margin = new Thickness(5);
            _rootCard.Padding = new Thickness(14);
            _rootCard.CornerRadius = new CornerRadius(12);
            _rootCard.Background = CardBgBrush;
            _rootCard.BorderBrush = CardBorderBrush;
            _rootCard.BorderThickness = new Thickness(1);
            _rootCard.Effect = new DropShadowEffect
            {
                BlurRadius = 10,
                ShadowDepth = 2,
                Opacity = 0.14,
                Color = Colors.Black
            };

            _rootCard.MouseEnter += delegate
            {
                CancelAutoDismiss();
            };

            _rootCard.MouseLeftButtonDown += delegate(object s, MouseButtonEventArgs e)
            {
                CancelAutoDismiss();
                try { win.DragMove(); } catch { }
            };

            _contentStack = new StackPanel();
            _rootCard.Child = _contentStack;
            win.Content = _rootCard;

            Panel = win;
            RebuildContent();
        }

        public void Show()
        {
            if (Application.Current != null)
            {
                SetupPanel();
                if (Panel != null)
                {
                    RebuildContent();
                    UpdatePositionAndSize();
                    if (!Panel.IsVisible)
                    {
                        Panel.Show();
                    }
                }
            }
            IsDismissCancelled = false;
            CBTLogger.Shared.Info(CBTLogger.Shared.Lifecycle, "Presented floating result window");
        }

        public void Hide()
        {
            CancelAutoDismiss();
            if (Panel != null && Panel.IsVisible)
            {
                Panel.Hide();
            }
            CBTLogger.Shared.Info(CBTLogger.Shared.Lifecycle, "Dismissed floating result window");
        }

        public void Close()
        {
            CancelAutoDismiss();
            if (_coordinator != null)
            {
                _coordinator.StateChanged -= OnCoordinatorStateChanged;
            }
            if (Panel != null)
            {
                try { Panel.Close(); } catch { }
                Panel = null;
            }
        }

        public void UpdatePositionAndSize()
        {
            if (Panel == null) return;

            RebuildContent();

            Rect workArea = SystemParameters.WorkArea;
            double targetWidth = 420;
            double margin = 20;

            Panel.Left = Math.Max(workArea.Left + margin, workArea.Right - targetWidth - margin);
            Panel.Top = Math.Max(workArea.Top + margin, workArea.Top + margin);
        }

        public void ScheduleAutoDismiss(double? delay = null)
        {
            CancelAutoDismiss();
            double duration = delay ?? AutoDismissDuration;
            if (duration <= 0) return;

            IsDismissCancelled = false;
            CancellationTokenSource cts = new CancellationTokenSource();
            _dismissCts = cts;
            long generation = Interlocked.Increment(ref _dismissGeneration);

            Task.Run(async delegate
            {
                try
                {
                    await Task.Delay((int)(duration * 1000.0), cts.Token).ConfigureAwait(false);
                    if (cts.Token.IsCancellationRequested || Interlocked.Read(ref _dismissGeneration) != generation) return;

                    if (Application.Current != null && Application.Current.Dispatcher != null)
                    {
                        var unusedOp = Application.Current.Dispatcher.BeginInvoke(new Action(delegate
                        {
                            if (!IsDismissCancelled && Interlocked.Read(ref _dismissGeneration) == generation)
                            {
                                Hide();
                            }
                        }));
                    }
                    else
                    {
                        if (!IsDismissCancelled && Interlocked.Read(ref _dismissGeneration) == generation)
                        {
                            Hide();
                        }
                    }
                }
                catch (OperationCanceledException)
                {
                }
                finally
                {
                    if (ReferenceEquals(_dismissCts, cts))
                    {
                        _dismissCts = null;
                    }
                    try { cts.Dispose(); } catch { }
                }
            });
        }

        public void CancelAutoDismiss()
        {
            Interlocked.Increment(ref _dismissGeneration);
            CancellationTokenSource cts = _dismissCts;
            _dismissCts = null;
            if (cts != null)
            {
                try { cts.Cancel(); } catch (ObjectDisposedException) { } catch { }
            }
            IsDismissCancelled = true;
        }

        private void OnCoordinatorStateChanged(object sender, EventArgs e)
        {
            if (Application.Current != null && Application.Current.Dispatcher != null)
            {
                Application.Current.Dispatcher.BeginInvoke(new Action(delegate
                {
                    if (Panel != null && Panel.IsVisible)
                    {
                        RebuildContent();
                    }
                }));
            }
        }

        private void RebuildContent()
        {
            if (_contentStack == null || _coordinator == null) return;
            _contentStack.Children.Clear();

            // Header bar
            DockPanel header = new DockPanel();
            header.LastChildFill = false;

            StackPanel titleGroup = new StackPanel { Orientation = Orientation.Horizontal };
            TextBlock spark = new TextBlock
            {
                Text = "✦ ",
                Foreground = new SolidColorBrush(Color.FromRgb(192, 57, 43)),
                FontWeight = FontWeights.Bold,
                FontSize = 14,
                VerticalAlignment = VerticalAlignment.Center
            };
            TextBlock appTitle = new TextBlock
            {
                Text = "Be Fool",
                FontWeight = FontWeights.SemiBold,
                FontSize = 14,
                Foreground = new SolidColorBrush(Color.FromRgb(25, 25, 28)),
                VerticalAlignment = VerticalAlignment.Center
            };
            titleGroup.Children.Add(spark);
            titleGroup.Children.Add(appTitle);

            if (_coordinator.LastAIResponse != null)
            {
                Border badge = new Border
                {
                    Background = new SolidColorBrush(Color.FromArgb(22, 0, 0, 0)),
                    CornerRadius = new CornerRadius(4),
                    Padding = new Thickness(6, 2, 6, 2),
                    Margin = new Thickness(8, 0, 0, 0),
                    VerticalAlignment = VerticalAlignment.Center
                };
                badge.Child = new TextBlock
                {
                    Text = _coordinator.LastAIResponse.ProviderDisplayName,
                    FontSize = 10,
                    FontWeight = FontWeights.Medium,
                    Foreground = new SolidColorBrush(Color.FromRgb(70, 70, 75))
                };
                titleGroup.Children.Add(badge);
            }

            DockPanel.SetDock(titleGroup, Dock.Left);
            header.Children.Add(titleGroup);

            Button closeBtn = new Button
            {
                Content = "✕",
                Width = 22,
                Height = 22,
                Background = Brushes.Transparent,
                BorderThickness = new Thickness(0),
                Foreground = new SolidColorBrush(Color.FromRgb(110, 110, 115)),
                FontWeight = FontWeights.Bold,
                Cursor = Cursors.Hand
            };
            closeBtn.Click += delegate { Hide(); };
            DockPanel.SetDock(closeBtn, Dock.Right);
            header.Children.Add(closeBtn);

            _contentStack.Children.Add(header);
            _contentStack.Children.Add(CreateDivider());

            ProcessingStatus status = _coordinator.ProcessingStatus;
            if (status.IsBusy)
            {
                StackPanel busyPanel = new StackPanel { Margin = new Thickness(0, 10, 0, 10) };
                busyPanel.Children.Add(new TextBlock
                {
                    Text = status.DisplayText,
                    FontSize = 13,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = new SolidColorBrush(Color.FromRgb(30, 30, 35))
                });
                busyPanel.Children.Add(new TextBlock
                {
                    Text = "Analyzing visible CBT test question...",
                    FontSize = 11,
                    Foreground = new SolidColorBrush(Color.FromRgb(115, 115, 120)),
                    Margin = new Thickness(0, 3, 0, 0)
                });
                _contentStack.Children.Add(busyPanel);
            }
            else if (status.Kind == ProcessingStateKind.Failed)
            {
                // Milestone 14 requirement: Discreet "Gagal" error indicator suppressing raw technical details
                TextBlock failBlock = new TextBlock
                {
                    Text = "● Gagal",
                    FontSize = 13,
                    FontWeight = FontWeights.Medium,
                    Foreground = new SolidColorBrush(Color.FromRgb(120, 120, 125)),
                    Margin = new Thickness(0, 6, 0, 6)
                };
                _contentStack.Children.Add(failBlock);
            }
            else if (_coordinator.LastAIResponse != null)
            {
                BuildResultContent(_coordinator.LastAIResponse);
            }
            else
            {
                _contentStack.Children.Add(new TextBlock
                {
                    Text = "Siap untuk analisis.",
                    FontSize = 12,
                    Foreground = new SolidColorBrush(Color.FromRgb(120, 120, 125)),
                    Margin = new Thickness(0, 8, 0, 8)
                });
            }
        }

        private void BuildResultContent(AIAnalysisResponse result)
        {
            ParsedQuestion question = _coordinator.LastParsedQuestion;

            // 1. Question Context
            if (question != null && !string.IsNullOrWhiteSpace(question.Stem))
            {
                _contentStack.Children.Add(CreateSectionHeader("QUESTION"));
                Border qBox = new Border
                {
                    Background = new SolidColorBrush(Color.FromRgb(245, 245, 247)),
                    CornerRadius = new CornerRadius(6),
                    Padding = new Thickness(8),
                    Margin = new Thickness(0, 2, 0, 8)
                };
                qBox.Child = new TextBlock
                {
                    Text = question.Stem,
                    FontSize = 12,
                    FontWeight = FontWeights.Medium,
                    Foreground = new SolidColorBrush(Color.FromRgb(35, 35, 40)),
                    TextWrapping = TextWrapping.Wrap
                };
                _contentStack.Children.Add(qBox);
            }

            // 2. Suggested Answer with Full Option Text
            _contentStack.Children.Add(CreateSectionHeader("SUGGESTED ANSWER"));
            ParsedOption matched = FindMatchingOption(question, result.SelectedAnswer);

            Border ansCard = new Border
            {
                Background = new SolidColorBrush(Color.FromRgb(245, 245, 247)),
                CornerRadius = new CornerRadius(6),
                Padding = new Thickness(8),
                Margin = new Thickness(0, 2, 0, 8)
            };

            DockPanel ansRow = new DockPanel();
            Border ansBadge = new Border
            {
                Background = new SolidColorBrush(Color.FromArgb(38, 192, 57, 43)),
                CornerRadius = new CornerRadius(6),
                Padding = new Thickness(10, 4, 10, 4),
                Margin = new Thickness(0, 0, 10, 0),
                VerticalAlignment = VerticalAlignment.Top
            };
            ansBadge.Child = new TextBlock
            {
                Text = result.SelectedAnswer,
                FontSize = 15,
                FontWeight = FontWeights.Bold,
                Foreground = new SolidColorBrush(Color.FromRgb(192, 57, 43))
            };
            DockPanel.SetDock(ansBadge, Dock.Left);
            ansRow.Children.Add(ansBadge);

            if (matched != null && !string.IsNullOrWhiteSpace(matched.Text))
            {
                ansRow.Children.Add(new TextBlock
                {
                    Text = matched.Text,
                    FontSize = 13,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = new SolidColorBrush(Color.FromRgb(25, 25, 30)),
                    TextWrapping = TextWrapping.Wrap,
                    VerticalAlignment = VerticalAlignment.Center
                });
            }

            ansCard.Child = ansRow;
            _contentStack.Children.Add(ansCard);

            // 3. Optional expandable list of all parsed choices
            if (question != null && question.Options != null && question.Options.Count > 1)
            {
                Button toggleChoicesBtn = new Button
                {
                    Content = (_showAllOptions ? "▾ Hide all choices" : string.Format("▸ View all {0} choices", question.Options.Count)),
                    Background = Brushes.Transparent,
                    BorderThickness = new Thickness(0),
                    Foreground = new SolidColorBrush(Color.FromRgb(105, 105, 110)),
                    FontSize = 11,
                    HorizontalAlignment = HorizontalAlignment.Left,
                    Cursor = Cursors.Hand,
                    Margin = new Thickness(0, 0, 0, 6)
                };
                toggleChoicesBtn.Click += delegate
                {
                    _showAllOptions = !_showAllOptions;
                    CancelAutoDismiss();
                    RebuildContent();
                };
                _contentStack.Children.Add(toggleChoicesBtn);

                if (_showAllOptions)
                {
                    StackPanel optsList = new StackPanel { Margin = new Thickness(0, 0, 0, 8) };
                    foreach (ParsedOption opt in question.Options)
                    {
                        bool isSel = IsOptionSelected(opt.Label, result.SelectedAnswer);
                        Border optRow = new Border
                        {
                            Background = isSel
                                ? new SolidColorBrush(Color.FromArgb(24, 192, 57, 43))
                                : Brushes.Transparent,
                            CornerRadius = new CornerRadius(4),
                            Padding = new Thickness(6, 3, 6, 3),
                            Margin = new Thickness(0, 1, 0, 1)
                        };
                        optRow.Child = new TextBlock
                        {
                            Text = string.Format("[{0}] {1}", opt.Label, opt.Text),
                            FontSize = 11.5,
                            FontWeight = isSel ? FontWeights.Bold : FontWeights.Normal,
                            Foreground = isSel
                                ? new SolidColorBrush(Color.FromRgb(192, 57, 43))
                                : new SolidColorBrush(Color.FromRgb(80, 80, 85)),
                            TextWrapping = TextWrapping.Wrap
                        };
                        optsList.Children.Add(optRow);
                    }
                    _contentStack.Children.Add(optsList);
                }
            }

            // 4. Explanation
            _contentStack.Children.Add(CreateSectionHeader("EXPLANATION"));
            _contentStack.Children.Add(new TextBlock
            {
                Text = result.Explanation,
                FontSize = 12,
                Foreground = new SolidColorBrush(Color.FromRgb(45, 45, 50)),
                TextWrapping = TextWrapping.Wrap,
                Margin = new Thickness(0, 2, 0, 8)
            });

            _contentStack.Children.Add(CreateDivider());

            // 5. Metadata Footer
            DockPanel footer = new DockPanel();
            TextBlock metaLeft = new TextBlock
            {
                Text = string.Format(
                    CultureInfo.InvariantCulture,
                    "Confidence: {0}%  •  {1:F2}s",
                    (int)(result.Confidence * 100),
                    result.DurationSeconds
                ),
                FontSize = 10.5,
                Foreground = new SolidColorBrush(Color.FromRgb(125, 125, 130))
            };
            DockPanel.SetDock(metaLeft, Dock.Left);
            footer.Children.Add(metaLeft);

            TextBlock metaRight = new TextBlock
            {
                Text = "Hover to pause",
                FontSize = 10.5,
                Foreground = new SolidColorBrush(Color.FromRgb(125, 125, 130)),
                HorizontalAlignment = HorizontalAlignment.Right
            };
            DockPanel.SetDock(metaRight, Dock.Right);
            footer.Children.Add(metaRight);

            _contentStack.Children.Add(footer);
        }

        private static TextBlock CreateSectionHeader(string title)
        {
            return new TextBlock
            {
                Text = title,
                FontSize = 10,
                FontWeight = FontWeights.Bold,
                Foreground = new SolidColorBrush(Color.FromRgb(130, 130, 135)),
                Margin = new Thickness(0, 2, 0, 2)
            };
        }

        private static Border CreateDivider()
        {
            return new Border
            {
                Height = 1,
                Background = new SolidColorBrush(Color.FromArgb(25, 0, 0, 0)),
                Margin = new Thickness(0, 8, 0, 8)
            };
        }

        private static ParsedOption FindMatchingOption(ParsedQuestion question, string answer)
        {
            if (question == null || question.Options == null) return null;
            string trimmed = (answer ?? string.Empty).Trim();

            foreach (ParsedOption opt in question.Options)
            {
                if (string.Equals(opt.Label, trimmed, StringComparison.OrdinalIgnoreCase))
                {
                    return opt;
                }
            }

            foreach (ParsedOption opt in question.Options)
            {
                if (trimmed.IndexOf("[" + opt.Label + "]", StringComparison.OrdinalIgnoreCase) >= 0 ||
                    trimmed.IndexOf("(" + opt.Label + ")", StringComparison.OrdinalIgnoreCase) >= 0 ||
                    trimmed.StartsWith(opt.Label + ".", StringComparison.OrdinalIgnoreCase))
                {
                    return opt;
                }
            }

            return null;
        }

        private static bool IsOptionSelected(string label, string answer)
        {
            string trimmed = (answer ?? string.Empty).Trim();
            if (string.Equals(label, trimmed, StringComparison.OrdinalIgnoreCase)) return true;
            return trimmed.IndexOf("[" + label + "]", StringComparison.OrdinalIgnoreCase) >= 0 ||
                   trimmed.IndexOf("(" + label + ")", StringComparison.OrdinalIgnoreCase) >= 0 ||
                   trimmed.StartsWith(label + ".", StringComparison.OrdinalIgnoreCase);
        }

        private const int GWL_EXSTYLE = -20;
        private const int WS_EX_TOOLWINDOW = 0x00000080;
        private const int WS_EX_NOACTIVATE = 0x08000000;

        [DllImport("user32.dll")]
        private static extern int GetWindowLong(IntPtr hWnd, int nIndex);

        [DllImport("user32.dll")]
        private static extern int SetWindowLong(IntPtr hWnd, int nIndex, int dwNewLong);
    }
}
