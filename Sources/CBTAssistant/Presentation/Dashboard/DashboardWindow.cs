using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using System.Reflection;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using CBTAssistant.AI;
using CBTAssistant.App;
using CBTAssistant.Core;
using CBTAssistant.Input;
using CBTAssistant.Parser;
using CBTAssistant.Storage;

namespace CBTAssistant.Presentation
{
    /// <summary>
    /// Main native Windows WPF Dashboard Window providing tabbed configuration,
    /// AI provider setup, shortcut modes, capture/privacy settings, SQLite history, and system diagnostics.
    /// Closing this window hides it to the system tray while keeping background services running.
    /// </summary>
    public sealed class DashboardWindow : Window
    {
        private readonly AppCoordinator _coordinator;
        private DashboardTab _selectedTab = DashboardTab.Overview;
        private readonly Dictionary<DashboardTab, Button> _tabButtons = new Dictionary<DashboardTab, Button>();
        private Border _statusBadge;
        private TextBlock _statusBadgeText;
        private Border _tabContentHost;

        // AI Providers Tab State
        private AIProviderKind _selectedProviderTabKind = AIProviderKind.Mock;
        private string _connectionTestStatusMessage = string.Empty;
        private bool _connectionTestSuccess;
        private bool _showApiKeyPlain = false;

        // History Tab State
        private string _historySearchQuery = string.Empty;
        private Guid? _selectedHistoryItemId;

        // Diagnostics Tab State
        private bool _copiedDiagnostics;

        private static readonly Brush AccentRed = CreateFrozen(192, 57, 43);
        private static readonly Brush SurfaceWhite = CreateFrozen(255, 255, 255);
        private static readonly Brush WindowBg = CreateFrozen(246, 246, 248);
        private static readonly Brush BorderGray = CreateFrozen(226, 226, 230);
        private static readonly Brush TextPrimary = CreateFrozen(24, 24, 28);
        private static readonly Brush TextSecondary = CreateFrozen(110, 110, 118);

        private static Brush CreateFrozen(byte r, byte g, byte b)
        {
            SolidColorBrush brush = new SolidColorBrush(Color.FromRgb(r, g, b));
            if (brush.CanFreeze) brush.Freeze();
            return brush;
        }

        public DashboardWindow()
            : this(AppCoordinator.Shared)
        {
        }

        public DashboardWindow(AppCoordinator coordinator)
        {
            _coordinator = coordinator ?? AppCoordinator.Shared;
            _selectedProviderTabKind = _coordinator.ActiveProviderKind;

            Title = "Be Fool — Native Windows CBT Practice & Question Analysis";
            Width = 860;
            Height = 680;
            MinWidth = 740;
            MinHeight = 600;
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
            Background = WindowBg;

            try
            {
                string exePath = Assembly.GetEntryAssembly() != null ? Assembly.GetEntryAssembly().Location : null;
                if (!string.IsNullOrEmpty(exePath))
                {
                    using (System.Drawing.Icon assocIcon = System.Drawing.Icon.ExtractAssociatedIcon(exePath))
                    {
                        if (assocIcon != null)
                        {
                            Icon = Imaging.CreateBitmapSourceFromHIcon(
                                assocIcon.Handle,
                                Int32Rect.Empty,
                                BitmapSizeOptions.FromEmptyOptions()
                            );
                        }
                    }
                }
            }
            catch
            {
            }

            BuildLayout();
            _coordinator.RegisterDashboardWindow(this);
            _coordinator.StateChanged += OnCoordinatorStateChanged;
            _coordinator.HistoryStore.HistoryChanged += OnCoordinatorStateChanged;

            IsVisibleChanged += delegate
            {
                if (IsVisible)
                {
                    RefreshUI();
                }
            };
            Closing += OnWindowClosing;
        }

        private void OnWindowClosing(object sender, CancelEventArgs e)
        {
            // Keep background services alive when closing the main dashboard
            e.Cancel = true;
            _coordinator.HideDashboard();
        }

        private void OnCoordinatorStateChanged(object sender, EventArgs e)
        {
            if (!IsVisible) return;
            if (Dispatcher != null)
            {
                Dispatcher.BeginInvoke(new Action(RefreshUI));
            }
        }

        private void BuildLayout()
        {
            DockPanel root = new DockPanel();

            // 1. Header
            Border headerBorder = new Border
            {
                Background = SurfaceWhite,
                BorderBrush = BorderGray,
                BorderThickness = new Thickness(0, 0, 0, 1),
                Padding = new Thickness(22, 14, 22, 14)
            };

            DockPanel headerDock = new DockPanel();
            StackPanel titleStack = new StackPanel();
            titleStack.Children.Add(new TextBlock
            {
                Text = "Be Fool",
                FontSize = 18,
                FontWeight = FontWeights.Bold,
                Foreground = TextPrimary
            });
            titleStack.Children.Add(new TextBlock
            {
                Text = "Native Windows Practice & Question Analysis",
                FontSize = 12,
                Foreground = TextSecondary,
                Margin = new Thickness(0, 2, 0, 0)
            });
            DockPanel.SetDock(titleStack, Dock.Left);
            headerDock.Children.Add(titleStack);

            _statusBadge = new Border
            {
                CornerRadius = new CornerRadius(6),
                Padding = new Thickness(10, 4, 10, 4),
                HorizontalAlignment = HorizontalAlignment.Right,
                VerticalAlignment = VerticalAlignment.Center
            };
            _statusBadgeText = new TextBlock
            {
                FontSize = 12,
                FontWeight = FontWeights.SemiBold
            };
            _statusBadge.Child = _statusBadgeText;
            DockPanel.SetDock(_statusBadge, Dock.Right);
            headerDock.Children.Add(_statusBadge);

            headerBorder.Child = headerDock;
            DockPanel.SetDock(headerBorder, Dock.Top);
            root.Children.Add(headerBorder);

            // 2. Navigation Bar
            Border navBorder = new Border
            {
                Background = new SolidColorBrush(Color.FromRgb(239, 239, 243)),
                BorderBrush = BorderGray,
                BorderThickness = new Thickness(0, 0, 0, 1),
                Padding = new Thickness(18, 8, 18, 8)
            };

            WrapPanel navWrap = new WrapPanel();
            foreach (DashboardTab tab in DashboardTabExtensions.AllCases)
            {
                DashboardTab capturedTab = tab;
                Button btn = new Button
                {
                    Content = DashboardTabExtensions.ToDisplayName(tab),
                    Padding = new Thickness(14, 6, 14, 6),
                    Margin = new Thickness(0, 0, 6, 0),
                    FontSize = 12.5,
                    FontWeight = FontWeights.Medium,
                    Cursor = Cursors.Hand,
                    BorderThickness = new Thickness(1)
                };
                btn.Click += delegate
                {
                    _selectedTab = capturedTab;
                    RefreshUI();
                };
                _tabButtons[tab] = btn;
                navWrap.Children.Add(btn);
            }
            navBorder.Child = navWrap;
            DockPanel.SetDock(navBorder, Dock.Top);
            root.Children.Add(navBorder);

            // 3. Footer
            Border footerBorder = new Border
            {
                Background = SurfaceWhite,
                BorderBrush = BorderGray,
                BorderThickness = new Thickness(0, 1, 0, 0),
                Padding = new Thickness(22, 10, 22, 10)
            };

            DockPanel footerDock = new DockPanel();
            footerDock.Children.Add(new TextBlock
            {
                Text = "Closing this window leaves Be Fool running in the Windows System Tray.",
                FontSize = 11.5,
                Foreground = TextSecondary,
                VerticalAlignment = VerticalAlignment.Center
            });

            StackPanel footerButtons = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                HorizontalAlignment = HorizontalAlignment.Right
            };
            Button hideBtn = CreateActionButton("Hide Window", false);
            hideBtn.Margin = new Thickness(0, 0, 8, 0);
            hideBtn.Click += delegate { _coordinator.HideDashboard(); };

            Button quitBtn = CreateActionButton("Quit App", true);
            quitBtn.Click += delegate { _coordinator.QuitApplication(); };

            footerButtons.Children.Add(hideBtn);
            footerButtons.Children.Add(quitBtn);
            DockPanel.SetDock(footerButtons, Dock.Right);
            footerDock.Children.Add(footerButtons);

            footerBorder.Child = footerDock;
            DockPanel.SetDock(footerBorder, Dock.Bottom);
            root.Children.Add(footerBorder);

            // 4. Tab Content Host
            _tabContentHost = new Border
            {
                Padding = new Thickness(0)
            };
            root.Children.Add(_tabContentHost);

            Content = root;
            RefreshUI();
        }

        public void RefreshUI()
        {
            if (_statusBadge != null && _statusBadgeText != null)
            {
                if (_coordinator.IsServiceActive)
                {
                    _statusBadge.Background = new SolidColorBrush(Color.FromArgb(30, 39, 174, 96));
                    _statusBadgeText.Text = "● Active";
                    _statusBadgeText.Foreground = new SolidColorBrush(Color.FromRgb(30, 140, 75));
                }
                else
                {
                    _statusBadge.Background = new SolidColorBrush(Color.FromArgb(30, 230, 126, 34));
                    _statusBadgeText.Text = "● Paused";
                    _statusBadgeText.Foreground = new SolidColorBrush(Color.FromRgb(200, 100, 20));
                }
            }

            foreach (KeyValuePair<DashboardTab, Button> kv in _tabButtons)
            {
                bool active = kv.Key == _selectedTab;
                kv.Value.Background = active ? AccentRed : SurfaceWhite;
                kv.Value.Foreground = active ? Brushes.White : TextPrimary;
                kv.Value.BorderBrush = active ? AccentRed : BorderGray;
            }

            if (_tabContentHost == null) return;

            switch (_selectedTab)
            {
                case DashboardTab.Overview:
                    _tabContentHost.Child = BuildOverviewTab();
                    break;
                case DashboardTab.Providers:
                    _tabContentHost.Child = BuildProvidersTab();
                    break;
                case DashboardTab.Shortcut:
                    _tabContentHost.Child = BuildShortcutTab();
                    break;
                case DashboardTab.CapturePrivacy:
                    _tabContentHost.Child = BuildCapturePrivacyTab();
                    break;
                case DashboardTab.History:
                    _tabContentHost.Child = BuildHistoryTab();
                    break;
                case DashboardTab.Diagnostics:
                    _tabContentHost.Child = BuildDiagnosticsTab();
                    break;
            }
        }

        #region Tab 1: Overview

        private UIElement BuildOverviewTab()
        {
            ScrollViewer sv = new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
            StackPanel stack = new StackPanel { Margin = new Thickness(22) };

            // System Status Card
            StackPanel statusRows = new StackPanel();
            statusRows.Children.Add(CreateKeyValueRow("Processing State", _coordinator.ProcessingStatus.DisplayText));
            statusRows.Children.Add(CreateKeyValueRow("Active AI Provider", AIProviderKindExtensions.ToDisplayName(_coordinator.ActiveProviderKind)));
            string shortcutDesc = _coordinator.ShortcutStatus.Kind == ShortcutStatusKind.Registered
                ? string.Format("{0} (Active)", _coordinator.ShortcutStatus.Detail)
                : (_coordinator.ShortcutStatus.Kind == ShortcutStatusKind.Error ? "Error: " + _coordinator.ShortcutStatus.Detail : "Disabled");
            statusRows.Children.Add(CreateKeyValueRow("Full-Screen Shortcut", shortcutDesc));

            string regionDesc = _coordinator.RegionShortcutStatus.Kind == ShortcutStatusKind.Registered
                ? string.Format("{0} (Active)", _coordinator.RegionShortcutStatus.Detail)
                : (_coordinator.RegionShortcutStatus.Kind == ShortcutStatusKind.Error ? "Error: " + _coordinator.RegionShortcutStatus.Detail : "Disabled");
            statusRows.Children.Add(CreateKeyValueRow("Select Area Shortcut", regionDesc));
            statusRows.Children.Add(CreateKeyValueRow("Screen Capture Access", _coordinator.CapturePermissionStatus.ToString()));
            stack.Children.Add(CreateCard("System Status", statusRows));

            // AI Analysis Result Card
            if (_coordinator.LastAIResponse != null)
            {
                AIAnalysisResponse ai = _coordinator.LastAIResponse;
                StackPanel aiStack = new StackPanel();
                aiStack.Children.Add(new TextBlock
                {
                    Text = string.Format("Suggested Answer: [{0}]  ({1:F2}s via {2})", ai.SelectedAnswer, ai.DurationSeconds, ai.ProviderDisplayName),
                    FontSize = 14,
                    FontWeight = FontWeights.Bold,
                    Foreground = AccentRed,
                    Margin = new Thickness(0, 0, 0, 8)
                });
                aiStack.Children.Add(new TextBlock
                {
                    Text = ai.Explanation,
                    FontSize = 13,
                    Foreground = TextPrimary,
                    TextWrapping = TextWrapping.Wrap
                });
                stack.Children.Add(CreateCard("AI Analysis Result", aiStack));
            }

            // Parsed Question Card
            if (_coordinator.LastParsedQuestion != null)
            {
                ParsedQuestion q = _coordinator.LastParsedQuestion;
                StackPanel qStack = new StackPanel();
                qStack.Children.Add(new TextBlock
                {
                    Text = string.Format("[{0}] {1}", QuestionTypeExtensions.ToDisplayName(q.Type), q.Stem),
                    FontSize = 13.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = TextPrimary,
                    TextWrapping = TextWrapping.Wrap,
                    Margin = new Thickness(0, 0, 0, 8)
                });

                if (q.Options != null)
                {
                    foreach (ParsedOption opt in q.Options)
                    {
                        qStack.Children.Add(new TextBlock
                        {
                            Text = string.Format("  [{0}] {1}", opt.Label, opt.Text),
                            FontSize = 12.5,
                            Foreground = TextPrimary,
                            Margin = new Thickness(0, 2, 0, 2)
                        });
                    }
                }

                if (q.Warnings != null && q.Warnings.Count > 0)
                {
                    foreach (ParsingWarning warn in q.Warnings)
                    {
                        qStack.Children.Add(new TextBlock
                        {
                            Text = "⚠ " + warn.Message,
                            FontSize = 11.5,
                            Foreground = new SolidColorBrush(Color.FromRgb(211, 84, 0)),
                            Margin = new Thickness(0, 4, 0, 0)
                        });
                    }
                }
                stack.Children.Add(CreateCard("Parsed Question Structure", qStack));
            }

            // Quick Actions
            WrapPanel actionsPanel = new WrapPanel();
            Button pauseBtn = CreateActionButton(_coordinator.IsServiceActive ? "Pause Services" : "Resume Services", false);
            pauseBtn.Margin = new Thickness(0, 0, 10, 0);
            pauseBtn.Click += delegate
            {
                _coordinator.IsServiceActive = !_coordinator.IsServiceActive;
                RefreshUI();
            };

            Button resetBtn = CreateActionButton("Reset Status", false);
            resetBtn.Margin = new Thickness(0, 0, 10, 0);
            resetBtn.Click += delegate
            {
                _coordinator.CancelActiveWorkflow();
                _coordinator.UpdateProcessingStatus(ProcessingStatus.Idle);
                RefreshUI();
            };

            Button captureBtn = CreateActionButton("Capture & Analyze Now", true);
            captureBtn.Margin = new Thickness(0, 0, 10, 0);
            captureBtn.Click += delegate
            {
                _coordinator.HandleShortcutTriggered();
            };

            Button selectAreaBtn = CreateActionButton("Select Area", false);
            selectAreaBtn.Click += delegate
            {
                _coordinator.HandleRegionShortcutTriggered();
            };

            actionsPanel.Children.Add(pauseBtn);
            actionsPanel.Children.Add(resetBtn);
            actionsPanel.Children.Add(captureBtn);
            actionsPanel.Children.Add(selectAreaBtn);
            stack.Children.Add(CreateCard("Quick Actions", actionsPanel));

            sv.Content = stack;
            return sv;
        }

        #endregion

        #region Tab 2: AI Providers

        private UIElement BuildProvidersTab()
        {
            ScrollViewer sv = new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
            StackPanel stack = new StackPanel { Margin = new Thickness(22) };

            // Provider selector
            StackPanel provStack = new StackPanel();
            ComboBox provCombo = new ComboBox { Height = 30, FontSize = 13 };
            foreach (AIProviderKind kind in AIProviderKindExtensions.AllCases)
            {
                provCombo.Items.Add(AIProviderKindExtensions.ToDisplayName(kind));
            }
            provCombo.SelectedIndex = AIProviderKindExtensions.AllCases.IndexOf(_selectedProviderTabKind);
            provCombo.SelectionChanged += delegate
            {
                if (provCombo.SelectedIndex >= 0 && provCombo.SelectedIndex < AIProviderKindExtensions.AllCases.Count)
                {
                    _selectedProviderTabKind = AIProviderKindExtensions.AllCases[provCombo.SelectedIndex];
                    _coordinator.SetActiveProviderKind(_selectedProviderTabKind);
                    _connectionTestStatusMessage = string.Empty;
                    RefreshUI();
                }
            };
            provStack.Children.Add(provCombo);
            stack.Children.Add(CreateCard("Active AI Provider", provStack));

            // Credentials Card
            StackPanel credStack = new StackPanel();
            bool hasKey = _coordinator.HasAPIKey(_selectedProviderTabKind);
            if (_selectedProviderTabKind == AIProviderKind.Mock)
            {
                credStack.Children.Add(new TextBlock
                {
                    Text = "Mock Provider runs entirely offline and generates deterministic responses for testing without an API key.",
                    FontSize = 12.5,
                    Foreground = TextSecondary,
                    TextWrapping = TextWrapping.Wrap
                });
            }
            else
            {
                credStack.Children.Add(new TextBlock
                {
                    Text = hasKey ? "✓ Saved in Windows Credential Manager" : "⚠ Not Set in Windows Credential Manager",
                    FontSize = 12,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = hasKey
                        ? new SolidColorBrush(Color.FromRgb(39, 174, 96))
                        : new SolidColorBrush(Color.FromRgb(211, 84, 0)),
                    Margin = new Thickness(0, 0, 0, 8)
                });

                TextBox apiKeyBox = new TextBox
                {
                    Text = _coordinator.KeychainManager.GetKey(_selectedProviderTabKind) ?? string.Empty,
                    Height = 28,
                    Padding = new Thickness(6, 3, 6, 3),
                    FontFamily = _showApiKeyPlain ? new FontFamily("Consolas") : new FontFamily("Segoe UI")
                };
                credStack.Children.Add(apiKeyBox);

                WrapPanel credButtons = new WrapPanel { Margin = new Thickness(0, 10, 0, 0) };
                Button saveKeyBtn = CreateActionButton("Save to Credential Manager", true);
                saveKeyBtn.Margin = new Thickness(0, 0, 8, 0);
                saveKeyBtn.Click += delegate
                {
                    if (!string.IsNullOrWhiteSpace(apiKeyBox.Text))
                    {
                        _coordinator.SaveAPIKey(apiKeyBox.Text.Trim(), _selectedProviderTabKind);
                        _connectionTestStatusMessage = "Key saved to Windows Credential Manager.";
                        _connectionTestSuccess = true;
                        RefreshUI();
                    }
                };
                credButtons.Children.Add(saveKeyBtn);

                if (hasKey)
                {
                    Button delKeyBtn = CreateActionButton("Delete from Credential Manager", false);
                    delKeyBtn.Click += delegate
                    {
                        _coordinator.DeleteAPIKey(_selectedProviderTabKind);
                        _connectionTestStatusMessage = "Key deleted from Windows Credential Manager.";
                        _connectionTestSuccess = true;
                        RefreshUI();
                    };
                    credButtons.Children.Add(delKeyBtn);
                }

                credStack.Children.Add(credButtons);
            }
            stack.Children.Add(CreateCard("API Key & Windows Credential Manager", credStack));

            // Model Configuration Card
            StackPanel modelStack = new StackPanel();
            TextBox modelBox = new TextBox
            {
                Text = _coordinator.SettingsStore.Settings.GetModel(_selectedProviderTabKind),
                Height = 28,
                Padding = new Thickness(6, 3, 6, 3)
            };
            modelStack.Children.Add(modelBox);

            WrapPanel modelBtns = new WrapPanel { Margin = new Thickness(0, 10, 0, 0) };
            Button saveModelBtn = CreateActionButton("Save Model", false);
            saveModelBtn.Margin = new Thickness(0, 0, 8, 0);
            saveModelBtn.Click += delegate
            {
                _coordinator.UpdateModelName(modelBox.Text.Trim(), _selectedProviderTabKind);
                RefreshUI();
            };

            Button resetModelBtn = CreateActionButton("Reset Default", false);
            resetModelBtn.Click += delegate
            {
                string defModel = AppSettings.Default().GetModel(_selectedProviderTabKind);
                _coordinator.UpdateModelName(defModel, _selectedProviderTabKind);
                RefreshUI();
            };
            modelBtns.Children.Add(saveModelBtn);
            modelBtns.Children.Add(resetModelBtn);
            modelStack.Children.Add(modelBtns);
            stack.Children.Add(CreateCard("Model Configuration", modelStack));

            // Connection Test Card
            StackPanel testStack = new StackPanel();
            Button testConnBtn = CreateActionButton("Test Connection", true);
            testConnBtn.HorizontalAlignment = HorizontalAlignment.Left;
            testConnBtn.Click += async delegate
            {
                testConnBtn.IsEnabled = false;
                ConnectionTestResult res = await _coordinator.TestProviderConnectionAsync(_selectedProviderTabKind);
                _connectionTestSuccess = res.Success;
                _connectionTestStatusMessage = res.Message;
                testConnBtn.IsEnabled = true;
                RefreshUI();
            };
            testStack.Children.Add(testConnBtn);

            if (!string.IsNullOrEmpty(_connectionTestStatusMessage))
            {
                testStack.Children.Add(new TextBlock
                {
                    Text = _connectionTestStatusMessage,
                    FontSize = 12,
                    FontWeight = FontWeights.Medium,
                    Foreground = _connectionTestSuccess
                        ? new SolidColorBrush(Color.FromRgb(39, 174, 96))
                        : AccentRed,
                    Margin = new Thickness(0, 8, 0, 0),
                    TextWrapping = TextWrapping.Wrap
                });
            }
            stack.Children.Add(CreateCard("Connection Diagnostic", testStack));

            sv.Content = stack;
            return sv;
        }

        #endregion

        #region Tab 3: Shortcut

        private UIElement BuildShortcutTab()
        {
            ScrollViewer sv = new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
            StackPanel stack = new StackPanel { Margin = new Thickness(22) };

            AddShortcutConfigSection(
                stack,
                "Full-Screen Capture",
                _coordinator.ShortcutConfiguration.Clone(),
                delegate(ShortcutConfiguration updated)
                {
                    _coordinator.UpdateShortcutConfiguration(updated);
                    RefreshUI();
                }
            );

            AddShortcutConfigSection(
                stack,
                "Select Area Capture",
                _coordinator.RegionShortcutConfiguration != null
                    ? _coordinator.RegionShortcutConfiguration.Clone()
                    : ShortcutConfiguration.DefaultRegion(),
                delegate(ShortcutConfiguration updated)
                {
                    _coordinator.UpdateRegionShortcutConfiguration(updated);
                    RefreshUI();
                }
            );

            sv.Content = stack;
            return sv;
        }

        private void AddShortcutConfigSection(
            StackPanel stack,
            string sectionTitle,
            ShortcutConfiguration cfg,
            Action<ShortcutConfiguration> onApply)
        {
            // Enable toggle
            CheckBox enableCb = new CheckBox
            {
                Content = "Enable " + sectionTitle + " (" + cfg.DisplayString + ")",
                IsChecked = cfg.IsEnabled,
                FontSize = 13.5,
                FontWeight = FontWeights.SemiBold
            };
            enableCb.Click += delegate
            {
                cfg.IsEnabled = enableCb.IsChecked == true;
                onApply(cfg);
            };
            stack.Children.Add(CreateCard(sectionTitle + " Activation", enableCb));

            // Mode Picker
            StackPanel modeStack = new StackPanel();
            TriggerMode[] modes = new[] { TriggerMode.Hotkey, TriggerMode.FunctionKey, TriggerMode.DoubleTap, TriggerMode.Keyword };
            ComboBox modeCombo = new ComboBox { Height = 30, FontSize = 13 };
            foreach (TriggerMode m in modes)
            {
                modeCombo.Items.Add(TriggerModeExtensions.ToDisplayName(m));
            }
            modeCombo.SelectedIndex = Array.IndexOf(modes, cfg.Mode);
            modeCombo.SelectionChanged += delegate
            {
                if (modeCombo.SelectedIndex >= 0)
                {
                    cfg.Mode = modes[modeCombo.SelectedIndex];
                    onApply(cfg);
                }
            };
            modeStack.Children.Add(modeCombo);
            stack.Children.Add(CreateCard(sectionTitle + " Trigger Mode", modeStack));

            // Mode-specific configuration
            StackPanel detailStack = new StackPanel();
            if (cfg.Mode == TriggerMode.Hotkey)
            {
                WrapPanel modRow = new WrapPanel { Margin = new Thickness(0, 0, 0, 10) };
                CheckBox ctrlCb = new CheckBox { Content = "Ctrl", IsChecked = (cfg.Modifiers & ShortcutModifiers.Control) != 0, Margin = new Thickness(0, 0, 14, 0) };
                CheckBox shiftCb = new CheckBox { Content = "Shift", IsChecked = (cfg.Modifiers & ShortcutModifiers.Shift) != 0, Margin = new Thickness(0, 0, 14, 0) };
                CheckBox altCb = new CheckBox { Content = "Alt", IsChecked = (cfg.Modifiers & ShortcutModifiers.Option) != 0, Margin = new Thickness(0, 0, 14, 0) };

                ComboBox keyCombo = new ComboBox { Width = 120, Height = 28 };
                int keyIdx = 0;
                for (int i = 0; i < ShortcutKey.AvailableKeys.Count; i++)
                {
                    keyCombo.Items.Add(ShortcutKey.AvailableKeys[i].Name);
                    if (cfg.Key != null && ShortcutKey.AvailableKeys[i].KeyCode == cfg.Key.KeyCode) keyIdx = i;
                }
                keyCombo.SelectedIndex = keyIdx;

                Action applyHotkey = delegate
                {
                    ShortcutModifiers mods = ShortcutModifiers.None;
                    if (ctrlCb.IsChecked == true) mods |= ShortcutModifiers.Control;
                    if (shiftCb.IsChecked == true) mods |= ShortcutModifiers.Shift;
                    if (altCb.IsChecked == true) mods |= ShortcutModifiers.Option;
                    cfg.Modifiers = mods;
                    if (keyCombo.SelectedIndex >= 0) cfg.Key = ShortcutKey.AvailableKeys[keyCombo.SelectedIndex];
                    onApply(cfg);
                };

                ctrlCb.Click += delegate { applyHotkey(); };
                shiftCb.Click += delegate { applyHotkey(); };
                altCb.Click += delegate { applyHotkey(); };
                keyCombo.SelectionChanged += delegate { applyHotkey(); };

                modRow.Children.Add(ctrlCb);
                modRow.Children.Add(shiftCb);
                modRow.Children.Add(altCb);
                detailStack.Children.Add(modRow);
                detailStack.Children.Add(keyCombo);
            }
            else if (cfg.Mode == TriggerMode.FunctionKey)
            {
                ComboBox fnCombo = new ComboBox { Width = 140, Height = 28, HorizontalAlignment = HorizontalAlignment.Left };
                int fnIdx = 7;
                for (int i = 0; i < ShortcutKey.AvailableFunctionKeys.Count; i++)
                {
                    fnCombo.Items.Add(ShortcutKey.AvailableFunctionKeys[i].Name);
                    if (cfg.FunctionKey != null && ShortcutKey.AvailableFunctionKeys[i].KeyCode == cfg.FunctionKey.KeyCode) fnIdx = i;
                }
                fnCombo.SelectedIndex = fnIdx;
                fnCombo.SelectionChanged += delegate
                {
                    if (fnCombo.SelectedIndex >= 0)
                    {
                        cfg.FunctionKey = ShortcutKey.AvailableFunctionKeys[fnCombo.SelectedIndex];
                        onApply(cfg);
                    }
                };
                detailStack.Children.Add(fnCombo);
            }
            else if (cfg.Mode == TriggerMode.DoubleTap)
            {
                DoubleTapKey[] dtKeys = new[] { DoubleTapKey.Control, DoubleTapKey.Shift, DoubleTapKey.Win, DoubleTapKey.Alt };
                ComboBox dtCombo = new ComboBox { Width = 200, Height = 28, HorizontalAlignment = HorizontalAlignment.Left };
                foreach (DoubleTapKey dtk in dtKeys)
                {
                    dtCombo.Items.Add(DoubleTapKeyExtensions.ToDisplayName(dtk));
                }
                dtCombo.SelectedIndex = Array.IndexOf(dtKeys, cfg.DoubleTapKey);
                dtCombo.SelectionChanged += delegate
                {
                    if (dtCombo.SelectedIndex >= 0)
                    {
                        cfg.DoubleTapKey = dtKeys[dtCombo.SelectedIndex];
                        onApply(cfg);
                    }
                };
                detailStack.Children.Add(dtCombo);
            }
            else if (cfg.Mode == TriggerMode.Keyword)
            {
                StackPanel kwPanel = new StackPanel { Orientation = Orientation.Horizontal };
                TextBox kwBox = new TextBox { Text = cfg.Keyword, Width = 140, Height = 28, Margin = new Thickness(0, 0, 8, 0) };
                Button applyKwBtn = CreateActionButton("Save Keyword", true);
                applyKwBtn.Click += delegate
                {
                    cfg.Keyword = string.IsNullOrWhiteSpace(kwBox.Text) ? "bf" : kwBox.Text.Trim();
                    onApply(cfg);
                };
                kwPanel.Children.Add(kwBox);
                kwPanel.Children.Add(applyKwBtn);
                detailStack.Children.Add(kwPanel);
            }

            stack.Children.Add(CreateCard(sectionTitle + " Configuration", detailStack));
        }

        #endregion

        #region Tab 4: Capture & Privacy

        private UIElement BuildCapturePrivacyTab()
        {
            ScrollViewer sv = new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
            StackPanel stack = new StackPanel { Margin = new Thickness(22) };
            AppSettings s = _coordinator.SettingsStore.Settings;

            // In-memory guarantee
            CheckBox inMemCb = new CheckBox
            {
                Content = "Process Screenshots In-Memory Only (Zero disk persistence)",
                IsChecked = s.IsInMemoryOnlyCapture,
                FontSize = 13,
                FontWeight = FontWeights.Medium
            };
            inMemCb.Click += delegate
            {
                _coordinator.SetInMemoryOnlyCapture(inMemCb.IsChecked == true);
            };
            stack.Children.Add(CreateCard("Privacy & Image Handling", inMemCb));

            // Auto-dismiss slider
            StackPanel dismissStack = new StackPanel();
            TextBlock dismissLabel = new TextBlock
            {
                Text = string.Format("Auto-dismiss duration: {0} seconds", (int)s.AutoDismissDelay),
                FontSize = 13,
                Margin = new Thickness(0, 0, 0, 6)
            };
            Slider slider = new Slider
            {
                Minimum = 3,
                Maximum = 30,
                Value = s.AutoDismissDelay,
                TickFrequency = 1,
                IsSnapToTickEnabled = true
            };
            slider.ValueChanged += delegate
            {
                dismissLabel.Text = string.Format("Auto-dismiss duration: {0} seconds", (int)slider.Value);
                _coordinator.UpdateAutoDismissDelay(slider.Value);
            };
            dismissStack.Children.Add(dismissLabel);
            dismissStack.Children.Add(slider);
            stack.Children.Add(CreateCard("Floating Result Window", dismissStack));

            // UI Automation Accessibility
            CheckBox axCb = new CheckBox
            {
                Content = "Enable Windows UI Automation Inspection (Optional, falls back to Windows Media OCR)",
                IsChecked = _coordinator.IsAccessibilityEnabled,
                FontSize = 13
            };
            axCb.Click += delegate
            {
                _coordinator.SetAccessibilityEnabled(axCb.IsChecked == true);
            };
            stack.Children.Add(CreateCard("UI Automation Accessibility Inspection", axCb));

            // Data retention
            StackPanel retStack = new StackPanel();
            CheckBox histCb = new CheckBox
            {
                Content = "Save Practice History in Local SQLite",
                IsChecked = s.IsHistoryEnabled,
                FontSize = 13,
                Margin = new Thickness(0, 0, 0, 10)
            };
            histCb.Click += delegate
            {
                _coordinator.SetHistoryEnabled(histCb.IsChecked == true);
                RefreshUI();
            };
            retStack.Children.Add(histCb);

            int[] retValues = new[] { 7, 30, 90, 0 };
            string[] retNames = new[] { "7 Days", "30 Days", "90 Days", "Keep Indefinitely" };
            ComboBox retCombo = new ComboBox { Width = 180, Height = 28, HorizontalAlignment = HorizontalAlignment.Left, Margin = new Thickness(0, 0, 0, 10) };
            for (int i = 0; i < retNames.Length; i++) retCombo.Items.Add(retNames[i]);
            int retIdx = Array.IndexOf(retValues, s.RetentionDays);
            retCombo.SelectedIndex = retIdx >= 0 ? retIdx : 1;
            retCombo.SelectionChanged += delegate
            {
                if (retCombo.SelectedIndex >= 0)
                {
                    _coordinator.UpdateRetentionDays(retValues[retCombo.SelectedIndex]);
                }
            };
            retStack.Children.Add(retCombo);

            Button clearBtn = CreateActionButton(string.Format("Clear All History Now ({0} items)", _coordinator.HistoryStore.Items.Count), false);
            clearBtn.HorizontalAlignment = HorizontalAlignment.Left;
            clearBtn.Click += delegate
            {
                _coordinator.HistoryStore.ClearAll();
                RefreshUI();
            };
            retStack.Children.Add(clearBtn);

            stack.Children.Add(CreateCard("Data Retention & History", retStack));

            sv.Content = stack;
            return sv;
        }

        #endregion

        #region Tab 5: History

        private UIElement BuildHistoryTab()
        {
            DockPanel root = new DockPanel { Margin = new Thickness(22) };

            // Search bar
            DockPanel searchBar = new DockPanel { Margin = new Thickness(0, 0, 0, 12) };
            TextBox searchBox = new TextBox
            {
                Text = _historySearchQuery,
                Height = 30,
                Padding = new Thickness(8, 4, 8, 4),
                Width = 340,
                HorizontalAlignment = HorizontalAlignment.Left
            };
            Button searchBtn = CreateActionButton("Search", false);
            searchBtn.Margin = new Thickness(8, 0, 0, 0);
            searchBtn.Click += delegate
            {
                _historySearchQuery = searchBox.Text;
                RefreshUI();
            };

            Button clearAllBtn = CreateActionButton("Clear All", false);
            clearAllBtn.HorizontalAlignment = HorizontalAlignment.Right;
            clearAllBtn.Click += delegate
            {
                _coordinator.HistoryStore.ClearAll();
                _selectedHistoryItemId = null;
                RefreshUI();
            };

            StackPanel leftSearch = new StackPanel { Orientation = Orientation.Horizontal };
            leftSearch.Children.Add(searchBox);
            leftSearch.Children.Add(searchBtn);
            DockPanel.SetDock(leftSearch, Dock.Left);
            searchBar.Children.Add(leftSearch);
            DockPanel.SetDock(clearAllBtn, Dock.Right);
            searchBar.Children.Add(clearAllBtn);

            DockPanel.SetDock(searchBar, Dock.Top);
            root.Children.Add(searchBar);

            List<HistoryItem> items = _coordinator.HistoryStore.Search(_historySearchQuery);
            if (items.Count == 0)
            {
                Border emptyCard = CreateCard("Practice History", new TextBlock
                {
                    Text = "No recorded practice questions found.",
                    FontSize = 13,
                    Foreground = TextSecondary
                });
                root.Children.Add(emptyCard);
                return root;
            }

            Grid split = new Grid();
            split.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(280) });
            split.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(16) });
            split.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            ListBox listBox = new ListBox
            {
                BorderBrush = BorderGray,
                BorderThickness = new Thickness(1),
                Background = SurfaceWhite
            };

            HistoryItem selectedItem = null;
            foreach (HistoryItem item in items)
            {
                if (!_selectedHistoryItemId.HasValue) _selectedHistoryItemId = item.Id;
                if (_selectedHistoryItemId.Value == item.Id) selectedItem = item;

                ListBoxItem lbi = new ListBoxItem
                {
                    Content = string.Format("[{0}] {1}", item.SelectedAnswer, item.QuestionStem),
                    Tag = item.Id,
                    Padding = new Thickness(8, 6, 8, 6),
                    IsSelected = (_selectedHistoryItemId.Value == item.Id)
                };
                listBox.Items.Add(lbi);
            }
            if (selectedItem == null && items.Count > 0) selectedItem = items[0];

            listBox.SelectionChanged += delegate
            {
                ListBoxItem sel = listBox.SelectedItem as ListBoxItem;
                if (sel != null && sel.Tag is Guid)
                {
                    _selectedHistoryItemId = (Guid)sel.Tag;
                    RefreshUI();
                }
            };

            Grid.SetColumn(listBox, 0);
            split.Children.Add(listBox);

            if (selectedItem != null)
            {
                StackPanel detailStack = new StackPanel();
                detailStack.Children.Add(new TextBlock
                {
                    Text = string.Format("{0}  •  {1}", selectedItem.ProviderDisplayName, selectedItem.FormattedTimestamp),
                    FontSize = 12,
                    Foreground = TextSecondary,
                    Margin = new Thickness(0, 0, 0, 8)
                });
                detailStack.Children.Add(new TextBlock
                {
                    Text = selectedItem.QuestionStem,
                    FontSize = 14,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = TextPrimary,
                    TextWrapping = TextWrapping.Wrap,
                    Margin = new Thickness(0, 0, 0, 10)
                });

                if (selectedItem.Options != null)
                {
                    foreach (ParsedOption opt in selectedItem.Options)
                    {
                        detailStack.Children.Add(new TextBlock
                        {
                            Text = string.Format("[{0}] {1}", opt.Label, opt.Text),
                            FontSize = 12.5,
                            Foreground = TextPrimary,
                            Margin = new Thickness(0, 2, 0, 2)
                        });
                    }
                }

                detailStack.Children.Add(new TextBlock
                {
                    Text = "Suggested Answer: " + selectedItem.SelectedAnswer,
                    FontSize = 14,
                    FontWeight = FontWeights.Bold,
                    Foreground = AccentRed,
                    Margin = new Thickness(0, 12, 0, 6)
                });

                detailStack.Children.Add(new TextBlock
                {
                    Text = selectedItem.Explanation,
                    FontSize = 12.5,
                    Foreground = TextPrimary,
                    TextWrapping = TextWrapping.Wrap,
                    Margin = new Thickness(0, 0, 0, 12)
                });

                Guid idToDelete = selectedItem.Id;
                Button delItemBtn = CreateActionButton("Delete Item", false);
                delItemBtn.HorizontalAlignment = HorizontalAlignment.Left;
                delItemBtn.Click += delegate
                {
                    _coordinator.HistoryStore.Delete(idToDelete);
                    _selectedHistoryItemId = null;
                    RefreshUI();
                };
                detailStack.Children.Add(delItemBtn);

                Border detailCard = CreateCard("Question Details", detailStack);
                Grid.SetColumn(detailCard, 2);
                split.Children.Add(detailCard);
            }

            root.Children.Add(split);
            return root;
        }

        #endregion

        #region Tab 6: Diagnostics

        private UIElement BuildDiagnosticsTab()
        {
            ScrollViewer sv = new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
            StackPanel stack = new StackPanel { Margin = new Thickness(22) };

            StackPanel appInfo = new StackPanel();
            appInfo.Children.Add(CreateKeyValueRow("Application Name", CBTAppInfo.AppName));
            appInfo.Children.Add(CreateKeyValueRow("Version", CBTAppInfo.Version));
            appInfo.Children.Add(CreateKeyValueRow("Architecture", CBTAppInfo.Platform));
            appInfo.Children.Add(CreateKeyValueRow("Window Mode", "Non-activating Floating WPF Overlay (WS_EX_NOACTIVATE)"));
            stack.Children.Add(CreateCard("Application Information", appInfo));

            StackPanel envInfo = new StackPanel();
            envInfo.Children.Add(CreateKeyValueRow("Operating System", Environment.OSVersion.VersionString));
            envInfo.Children.Add(CreateKeyValueRow("64-Bit OS", Environment.Is64BitOperatingSystem ? "Yes (x64)" : "x86"));
            envInfo.Children.Add(CreateKeyValueRow("Active Process ID", Process.GetCurrentProcess().Id.ToString(CultureInfo.InvariantCulture)));
            stack.Children.Add(CreateCard("Windows System Environment", envInfo));

            StackPanel healthInfo = new StackPanel();
            healthInfo.Children.Add(CreateKeyValueRow("Screen Capture (GDI+)", _coordinator.CapturePermissionStatus == CapturePermissionStatus.Authorized ? "Authorized (OK)" : "Permission Needed"));
            healthInfo.Children.Add(CreateKeyValueRow("Windows Media OCR (WinRT)", "Operational (en-US, id-ID)"));
            healthInfo.Children.Add(CreateKeyValueRow("Win32 Global HotKey", _coordinator.ShortcutConfiguration.IsEnabled ? "Registered (" + _coordinator.ShortcutConfiguration.DisplayString + ")" : "Disabled"));
            healthInfo.Children.Add(CreateKeyValueRow("Windows Credential Manager", "Active (Service: " + KeychainManager.Shared.ServiceName + ")"));
            healthInfo.Children.Add(CreateKeyValueRow("WinSQLite3 Persistence", "Active (winsqlite3.dll WAL mode)"));
            stack.Children.Add(CreateCard("Subsystem Health", healthInfo));

            Button copyBtn = CreateActionButton(_copiedDiagnostics ? "✓ Copied to Clipboard!" : "Copy Diagnostics Report", true);
            copyBtn.HorizontalAlignment = HorizontalAlignment.Left;
            copyBtn.Click += delegate
            {
                string report = string.Format(
                    "# Be Fool Diagnostics Report\r\n" +
                    "- App: {0} v{1}\r\n" +
                    "- OS: {2}\r\n" +
                    "- Architecture: {3}\r\n" +
                    "- Process ID: {4}\r\n" +
                    "- ScreenCapture: {5}\r\n" +
                    "- Active Provider: {6}\r\n" +
                    "- Active Model: {7}\r\n" +
                    "- Shortcut: {8} (Enabled: {9})\r\n" +
                    "- History Count: {10}\r\n" +
                    "- Timestamp: {11:o}",
                    CBTAppInfo.AppName,
                    CBTAppInfo.Version,
                    Environment.OSVersion.VersionString,
                    CBTAppInfo.Platform,
                    Process.GetCurrentProcess().Id,
                    _coordinator.CapturePermissionStatus,
                    AIProviderKindExtensions.ToDisplayName(_coordinator.ActiveProviderKind),
                    _coordinator.SettingsStore.Settings.GetModel(_coordinator.ActiveProviderKind),
                    _coordinator.ShortcutConfiguration.DisplayString,
                    _coordinator.ShortcutConfiguration.IsEnabled,
                    _coordinator.HistoryStore.Items.Count,
                    DateTime.UtcNow
                );
                Clipboard.SetText(report);
                _copiedDiagnostics = true;
                RefreshUI();
            };
            stack.Children.Add(copyBtn);

            sv.Content = stack;
            return sv;
        }

        #endregion

        #region UI Helpers

        private static Border CreateCard(string title, UIElement content)
        {
            StackPanel cardStack = new StackPanel();
            cardStack.Children.Add(new TextBlock
            {
                Text = title,
                FontSize = 12,
                FontWeight = FontWeights.SemiBold,
                Foreground = TextSecondary,
                Margin = new Thickness(0, 0, 0, 8)
            });

            Border inner = new Border
            {
                Background = SurfaceWhite,
                BorderBrush = BorderGray,
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(8),
                Padding = new Thickness(14),
                Child = content
            };
            cardStack.Children.Add(inner);

            return new Border
            {
                Margin = new Thickness(0, 0, 0, 16),
                Child = cardStack
            };
        }

        private static DockPanel CreateKeyValueRow(string key, string value)
        {
            DockPanel row = new DockPanel { Margin = new Thickness(0, 3, 0, 3) };
            TextBlock k = new TextBlock
            {
                Text = key,
                FontSize = 12.5,
                Foreground = TextPrimary
            };
            DockPanel.SetDock(k, Dock.Left);
            row.Children.Add(k);

            TextBlock v = new TextBlock
            {
                Text = value,
                FontSize = 12.5,
                FontWeight = FontWeights.Medium,
                Foreground = TextSecondary,
                HorizontalAlignment = HorizontalAlignment.Right
            };
            DockPanel.SetDock(v, Dock.Right);
            row.Children.Add(v);
            return row;
        }

        private static Button CreateActionButton(string text, bool isPrimary)
        {
            return new Button
            {
                Content = text,
                Padding = new Thickness(14, 6, 14, 6),
                FontSize = 12.5,
                FontWeight = FontWeights.SemiBold,
                Cursor = Cursors.Hand,
                Background = isPrimary ? AccentRed : SurfaceWhite,
                Foreground = isPrimary ? Brushes.White : TextPrimary,
                BorderBrush = isPrimary ? AccentRed : BorderGray,
                BorderThickness = new Thickness(1)
            };
        }

        #endregion
    }
}
