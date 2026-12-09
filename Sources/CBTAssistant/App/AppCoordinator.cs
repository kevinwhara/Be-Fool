using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Drawing;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using CBTAssistant.Accessibility;
using CBTAssistant.AI;
using CBTAssistant.Capture;
using CBTAssistant.Core;
using CBTAssistant.Diagnostics;
using CBTAssistant.Input;
using CBTAssistant.OCR;
using CBTAssistant.Parser;
using CBTAssistant.Presentation;
using CBTAssistant.Storage;

namespace CBTAssistant.App
{
    public sealed class ConnectionTestResult
    {
        public bool Success { get; private set; }
        public string Message { get; private set; }

        public ConnectionTestResult(bool success, string message)
        {
            Success = success;
            Message = message ?? string.Empty;
        }
    }

    /// <summary>
    /// Central coordinator for application lifecycle, UI windows, shortcuts, capture, OCR,
    /// UI Automation accessibility, parsing, settings, and AI on Windows.
    /// </summary>
    public sealed class AppCoordinator : INotifyPropertyChanged
    {
        private static readonly object _sharedLock = new object();
        private static AppCoordinator _shared;
        public static AppCoordinator Shared
        {
            get
            {
                if (_shared == null)
                {
                    lock (_sharedLock)
                    {
                        if (_shared == null)
                        {
                            _shared = new AppCoordinator();
                        }
                    }
                }
                return _shared;
            }
        }

        public event PropertyChangedEventHandler PropertyChanged;
        public event EventHandler StateChanged;

        private ProcessingStatus _processingStatus = ProcessingStatus.Idle;
        private ShortcutStatus _shortcutStatus = ShortcutStatus.Disabled;
        private ShortcutConfiguration _shortcutConfiguration = ShortcutConfiguration.Default();
        private ShortcutStatus _regionShortcutStatus = ShortcutStatus.Disabled;
        private ShortcutConfiguration _regionShortcutConfiguration = ShortcutConfiguration.DefaultRegion();
        private CapturePermissionStatus _capturePermissionStatus = CapturePermissionStatus.NotDetermined;
        private bool _isAccessibilityEnabled;
        private bool _isServiceActive = true;
        private bool _isDashboardVisible;
        private AIProviderKind _activeProviderKind = AIProviderKind.Mock;
        private CapturedFrame _lastCapturedFrame;
        private OCRResult _lastOCRResult;
        private AccessibilityExtractionResult _lastAccessibilityResult;
        private ParsedQuestion _lastParsedQuestion;
        private AIAnalysisResponse _lastAIResponse;

        public ProcessingStatus ProcessingStatus
        {
            get { return _processingStatus; }
            private set { _processingStatus = value; NotifyChanged("ProcessingStatus"); }
        }

        public ShortcutStatus ShortcutStatus
        {
            get { return _shortcutStatus; }
            private set { _shortcutStatus = value; NotifyChanged("ShortcutStatus"); }
        }

        public ShortcutConfiguration ShortcutConfiguration
        {
            get { return _shortcutConfiguration; }
            private set { _shortcutConfiguration = value; NotifyChanged("ShortcutConfiguration"); }
        }

        public ShortcutStatus RegionShortcutStatus
        {
            get { return _regionShortcutStatus; }
            private set { _regionShortcutStatus = value; NotifyChanged("RegionShortcutStatus"); }
        }

        public ShortcutConfiguration RegionShortcutConfiguration
        {
            get { return _regionShortcutConfiguration; }
            private set { _regionShortcutConfiguration = value; NotifyChanged("RegionShortcutConfiguration"); }
        }

        public CapturePermissionStatus CapturePermissionStatus
        {
            get { return _capturePermissionStatus; }
            private set { _capturePermissionStatus = value; NotifyChanged("CapturePermissionStatus"); }
        }

        public bool IsAccessibilityEnabled
        {
            get { return _isAccessibilityEnabled; }
            set { _isAccessibilityEnabled = value; NotifyChanged("IsAccessibilityEnabled"); }
        }

        public bool IsServiceActive
        {
            get { return _isServiceActive; }
            set { _isServiceActive = value; NotifyChanged("IsServiceActive"); }
        }

        public bool IsDashboardVisible
        {
            get { return _isDashboardVisible; }
            private set { _isDashboardVisible = value; NotifyChanged("IsDashboardVisible"); }
        }

        public AIProviderKind ActiveProviderKind
        {
            get { return _activeProviderKind; }
            private set { _activeProviderKind = value; NotifyChanged("ActiveProviderKind"); }
        }

        public CapturedFrame LastCapturedFrame
        {
            get { return _lastCapturedFrame; }
            private set
            {
                if (_lastCapturedFrame != null && !ReferenceEquals(_lastCapturedFrame, value))
                {
                    try { _lastCapturedFrame.Dispose(); } catch { }
                }
                _lastCapturedFrame = value;
                NotifyChanged("LastCapturedFrame");
            }
        }

        public OCRResult LastOCRResult
        {
            get { return _lastOCRResult; }
            set { _lastOCRResult = value; NotifyChanged("LastOCRResult"); }
        }

        public AccessibilityExtractionResult LastAccessibilityResult
        {
            get { return _lastAccessibilityResult; }
            set { _lastAccessibilityResult = value; NotifyChanged("LastAccessibilityResult"); }
        }

        public ParsedQuestion LastParsedQuestion
        {
            get { return _lastParsedQuestion; }
            set { _lastParsedQuestion = value; NotifyChanged("LastParsedQuestion"); }
        }

        public AIAnalysisResponse LastAIResponse
        {
            get { return _lastAIResponse; }
            set { _lastAIResponse = value; NotifyChanged("LastAIResponse"); }
        }

        public ShortcutManager ShortcutManager { get; private set; }
        public ICapturePermissionManaging PermissionManager { get; private set; }
        public IScreenCapturing CaptureManager { get; private set; }
        public IOCREngine OCRService { get; private set; }
        public IAccessibilityReading AccessibilityReader { get; private set; }
        public IAIProviderManaging AIProviderManager { get; private set; }
        public IKeychainManaging KeychainManager { get; private set; }
        public SettingsStore SettingsStore { get; private set; }
        public HistoryStore HistoryStore { get; private set; }
        public FloatingWindowController FloatingWindowController { get; private set; }

        private Window _dashboardWindow;
        private CancellationTokenSource _activeWorkflowCts;
        private Task _activeWorkflowTask;
        private DateTime _activeWorkflowStartedUtc = DateTime.MinValue;

        public AppCoordinator(
            ShortcutManager shortcutManager = null,
            ICapturePermissionManaging permissionManager = null,
            IScreenCapturing captureManager = null,
            IOCREngine ocrService = null,
            IAccessibilityReading accessibilityReader = null,
            IAIProviderManaging aiProviderManager = null,
            IKeychainManaging keychainManager = null,
            SettingsStore settingsStore = null,
            HistoryStore historyStore = null)
        {
            ShortcutManager = shortcutManager ?? ShortcutManager.Shared;
            PermissionManager = permissionManager ?? CapturePermissionManager.Shared;
            CaptureManager = captureManager ?? ScreenCaptureManager.Shared;
            OCRService = ocrService ?? VisionOCRService.Shared;
            AccessibilityReader = accessibilityReader ?? CBTAssistant.Accessibility.AccessibilityReader.Shared;
            AIProviderManager = aiProviderManager ?? CBTAssistant.AI.AIProviderManager.Shared;
            KeychainManager = keychainManager ?? CBTAssistant.Storage.KeychainManager.Shared;
            SettingsStore = settingsStore ?? SettingsStore.Shared;
            HistoryStore = historyStore ?? HistoryStore.Shared;

            AppSettings currentSettings = SettingsStore.Settings;
            _activeProviderKind = currentSettings.ActiveProvider;
            _shortcutConfiguration = currentSettings.ShortcutConfiguration != null
                ? currentSettings.ShortcutConfiguration.Clone()
                : ShortcutConfiguration.Default();
            _regionShortcutConfiguration = currentSettings.RegionShortcutConfiguration != null
                ? currentSettings.RegionShortcutConfiguration.Clone()
                : ShortcutConfiguration.DefaultRegion();
            _isAccessibilityEnabled = currentSettings.IsAccessibilityEnabled;

            FloatingWindowController = new FloatingWindowController(this);
            FloatingWindowController.AutoDismissDuration = currentSettings.AutoDismissDelay;

            AIProviderManager.SetActiveProviderKindAsync(currentSettings.ActiveProvider);

            CBTLogger.Shared.Info(CBTLogger.Shared.Lifecycle, "AppCoordinator initialized with persisted settings");
            CheckCapturePermission();
        }

        public void CheckCapturePermission()
        {
            CapturePermissionStatus = PermissionManager.CheckPermission();
            CBTLogger.Shared.Info(CBTLogger.Shared.Capture, "Capture permission status: " + CapturePermissionStatus);
        }

        public void RequestCapturePermission()
        {
            PermissionManager.RequestPermission();
            CheckCapturePermission();
        }

        public void OpenCaptureSettings()
        {
            PermissionManager.OpenSystemSettings();
        }

        public bool CheckAccessibilityPermission()
        {
            return AccessibilityReader.CheckPermission();
        }

        public void RequestAccessibilityPermission()
        {
            AccessibilityReader.RequestPermission();
        }

        public void OpenAccessibilitySettings()
        {
            AccessibilityReader.OpenSystemSettings();
        }

        public void SetAccessibilityEnabled(bool enabled)
        {
            IsAccessibilityEnabled = enabled;
            SettingsStore.Update(delegate(AppSettings s) { s.IsAccessibilityEnabled = enabled; });
        }

        public void SetupShortcut()
        {
            if (!ShortcutConfiguration.IsEnabled)
            {
                ShortcutManager.Register(null, null);
                ShortcutStatus = ShortcutStatus.Disabled;
            }
            else
            {
                try
                {
                    ShortcutManager.Register(ShortcutConfiguration, delegate
                    {
                        if (Application.Current != null && Application.Current.Dispatcher != null)
                        {
                            Application.Current.Dispatcher.BeginInvoke(new Action(HandleShortcutTriggered));
                        }
                        else
                        {
                            HandleShortcutTriggered();
                        }
                    });
                    ShortcutStatus = ShortcutStatus.Registered(ShortcutConfiguration.DisplayString);
                }
                catch (Exception ex)
                {
                    ShortcutStatus = ShortcutStatus.Error(ex.Message);
                    CBTLogger.Shared.Error(CBTLogger.Shared.Shortcut, "Shortcut registration error: " + ex.Message);
                }
            }

            if (RegionShortcutConfiguration == null || !RegionShortcutConfiguration.IsEnabled)
            {
                ShortcutManager.UnregisterRegion();
                RegionShortcutStatus = ShortcutStatus.Disabled;
            }
            else
            {
                try
                {
                    ShortcutManager.RegisterRegion(RegionShortcutConfiguration, delegate
                    {
                        if (Application.Current != null && Application.Current.Dispatcher != null)
                        {
                            Application.Current.Dispatcher.BeginInvoke(new Action(HandleRegionShortcutTriggered));
                        }
                        else
                        {
                            HandleRegionShortcutTriggered();
                        }
                    });
                    RegionShortcutStatus = ShortcutStatus.Registered(RegionShortcutConfiguration.DisplayString);
                }
                catch (Exception ex)
                {
                    RegionShortcutStatus = ShortcutStatus.Error(ex.Message);
                    CBTLogger.Shared.Error(CBTLogger.Shared.Shortcut, "Select Area shortcut registration error: " + ex.Message);
                }
            }
        }

        public void UpdateShortcutConfiguration(ShortcutConfiguration newConfig)
        {
            ShortcutConfiguration = newConfig != null ? newConfig.Clone() : ShortcutConfiguration.Default();
            SettingsStore.Update(delegate(AppSettings s) { s.ShortcutConfiguration = ShortcutConfiguration.Clone(); });
            SetupShortcut();
        }

        public void UpdateRegionShortcutConfiguration(ShortcutConfiguration newConfig)
        {
            RegionShortcutConfiguration = newConfig != null ? newConfig.Clone() : ShortcutConfiguration.DefaultRegion();
            SettingsStore.Update(delegate(AppSettings s) { s.RegionShortcutConfiguration = RegionShortcutConfiguration.Clone(); });
            SetupShortcut();
        }

        public void SetActiveProviderKind(AIProviderKind kind)
        {
            ActiveProviderKind = kind;
            SettingsStore.Update(delegate(AppSettings s) { s.ActiveProvider = kind; });
            AIProviderManager.SetActiveProviderKindAsync(kind);
        }

        public void UpdateModelName(string model, AIProviderKind provider)
        {
            string key = AIProviderKindExtensions.ToDisplayName(provider);
            SettingsStore.Update(delegate(AppSettings s)
            {
                if (s.ProviderModels == null) s.ProviderModels = AppSettings.GetDefaultModels();
                s.ProviderModels[key] = model;
            });
            NotifyChanged("ActiveProviderKind");
        }

        public void UpdateAutoDismissDelay(double delay)
        {
            SettingsStore.Update(delegate(AppSettings s) { s.AutoDismissDelay = delay; });
            if (FloatingWindowController != null)
            {
                FloatingWindowController.AutoDismissDuration = delay;
            }
        }

        public void SetHistoryEnabled(bool enabled)
        {
            SettingsStore.Update(delegate(AppSettings s) { s.IsHistoryEnabled = enabled; });
            if (!enabled)
            {
                HistoryStore.ClearAll();
            }
        }

        public void UpdateRetentionDays(int days)
        {
            SettingsStore.Update(delegate(AppSettings s) { s.RetentionDays = days; });
            HistoryStore.ApplyRetentionPolicy();
        }

        public void SetInMemoryOnlyCapture(bool enabled)
        {
            SettingsStore.Update(delegate(AppSettings s) { s.IsInMemoryOnlyCapture = enabled; });
        }

        public void SaveAPIKey(string key, AIProviderKind provider)
        {
            KeychainManager.SaveKey(key, provider);
        }

        public void DeleteAPIKey(AIProviderKind provider)
        {
            KeychainManager.DeleteKey(provider);
        }

        public bool HasAPIKey(AIProviderKind provider)
        {
            return KeychainManager.HasKey(provider);
        }

        public async Task<ConnectionTestResult> TestProviderConnectionAsync(AIProviderKind kind)
        {
            string key = KeychainManager.GetKey(kind);
            if (kind != AIProviderKind.Mock && string.IsNullOrWhiteSpace(key))
            {
                return new ConnectionTestResult(
                    false,
                    string.Format("No API key configured in Windows Credential Manager for {0}.", AIProviderKindExtensions.ToDisplayName(kind))
                );
            }

            try
            {
                bool success = await AIProviderManager.TestConnectionAsync(kind, key).ConfigureAwait(false);
                if (success)
                {
                    return new ConnectionTestResult(true, string.Format("Successfully connected to {0}!", AIProviderKindExtensions.ToDisplayName(kind)));
                }
                return new ConnectionTestResult(false, string.Format("{0} API test failed.", AIProviderKindExtensions.ToDisplayName(kind)));
            }
            catch (Exception ex)
            {
                return new ConnectionTestResult(false, ex.Message);
            }
        }

        public void HandleShortcutTriggered()
        {
            if (!IsServiceActive)
            {
                CBTLogger.Shared.Info(CBTLogger.Shared.Shortcut, "Shortcut received but background services are paused");
                return;
            }

            if (ProcessingStatus.IsBusy || _activeWorkflowCts != null)
            {
                if (_activeWorkflowStartedUtc != DateTime.MinValue &&
                    (DateTime.UtcNow - _activeWorkflowStartedUtc).TotalSeconds > 45.0)
                {
                    CBTLogger.Shared.Warning(CBTLogger.Shared.Lifecycle, "Active workflow exceeded 45s; resetting stuck state before new trigger");
                    CancelActiveWorkflow();
                }
                else
                {
                    CBTLogger.Shared.Info(CBTLogger.Shared.Shortcut, "Shortcut received while analysis is already in progress; preventing duplicate trigger");
                    return;
                }
            }

            CheckCapturePermission();
            if (CapturePermissionStatus != CapturePermissionStatus.Authorized)
            {
                CBTLogger.Shared.Warning(CBTLogger.Shared.Capture, "Capture attempted without authorized permission");
                UpdateProcessingStatus(ProcessingStatus.Failed(CBTError.CapturePermissionDenied()));
                ShowDashboard();
                return;
            }

            CBTLogger.Shared.Info(CBTLogger.Shared.Shortcut, "Triggering question analysis workflow");
            UpdateProcessingStatus(ProcessingStatus.Capturing);

            CancellationTokenSource cts = new CancellationTokenSource();
            _activeWorkflowCts = cts;
            _activeWorkflowStartedUtc = DateTime.UtcNow;
            _activeWorkflowTask = RunWorkflowAsync(cts);
        }

        public void HandleRegionShortcutTriggered()
        {
            if (!IsServiceActive)
            {
                CBTLogger.Shared.Info(CBTLogger.Shared.Shortcut, "Select Area shortcut received but background services are paused");
                return;
            }

            if (ProcessingStatus.IsBusy || _activeWorkflowCts != null)
            {
                if (_activeWorkflowStartedUtc != DateTime.MinValue &&
                    (DateTime.UtcNow - _activeWorkflowStartedUtc).TotalSeconds > 45.0)
                {
                    CBTLogger.Shared.Warning(CBTLogger.Shared.Lifecycle, "Active workflow exceeded 45s; resetting stuck state before Select Area trigger");
                    CancelActiveWorkflow();
                }
                else
                {
                    CBTLogger.Shared.Info(CBTLogger.Shared.Shortcut, "Select Area shortcut received while analysis is already in progress");
                    return;
                }
            }

            CheckCapturePermission();
            if (CapturePermissionStatus != CapturePermissionStatus.Authorized)
            {
                CBTLogger.Shared.Warning(CBTLogger.Shared.Capture, "Region capture attempted without authorized permission");
                UpdateProcessingStatus(ProcessingStatus.Failed(CBTError.CapturePermissionDenied()));
                ShowDashboard();
                return;
            }

            CBTLogger.Shared.Info(CBTLogger.Shared.Shortcut, "Triggering Select Area question analysis workflow");
            UpdateProcessingStatus(ProcessingStatus.Capturing);

            CancellationTokenSource cts = new CancellationTokenSource();
            _activeWorkflowCts = cts;
            _activeWorkflowStartedUtc = DateTime.UtcNow;
            _activeWorkflowTask = RunRegionWorkflowAsync(cts);
        }

        private async Task RunRegionWorkflowAsync(CancellationTokenSource cts)
        {
            try
            {
                cts.Token.ThrowIfCancellationRequested();

                bool hadVisibleOverlay = HasAnyVisibleAppWindow();
                if (hadVisibleOverlay)
                {
                    SetWindowsTemporarilyTransparentForCapture(true);
                }

                Rectangle? selectedRegion;
                try
                {
                    selectedRegion = await RegionSelectionOverlay.SelectRegionAsync(cts.Token);
                }
                catch
                {
                    if (hadVisibleOverlay) SetWindowsTemporarilyTransparentForCapture(false);
                    throw;
                }

                if (!selectedRegion.HasValue)
                {
                    if (hadVisibleOverlay) SetWindowsTemporarilyTransparentForCapture(false);
                    UpdateProcessingStatus(ProcessingStatus.Idle);
                    return;
                }

                CapturedFrame frame;
                try
                {
                    await Task.Delay(25, cts.Token);
                    frame = await CaptureManager.CaptureRegionAsync(selectedRegion.Value);
                }
                finally
                {
                    if (hadVisibleOverlay) SetWindowsTemporarilyTransparentForCapture(false);
                }

                await ProcessCapturedFrameAsync(frame, true, cts.Token);

                cts.Token.ThrowIfCancellationRequested();
                await AnalyzeCurrentQuestionAsync(null, cts.Token);
            }
            catch (OperationCanceledException)
            {
                CBTLogger.Shared.Info(CBTLogger.Shared.Lifecycle, "Select Area workflow cancelled");
                UpdateProcessingStatus(ProcessingStatus.Idle);
                if (FloatingWindowController != null)
                {
                    FloatingWindowController.Hide();
                }
            }
            catch (CBTError cbtErr)
            {
                UpdateProcessingStatus(ProcessingStatus.Failed(cbtErr));
                if (FloatingWindowController != null)
                {
                    FloatingWindowController.ScheduleAutoDismiss(3.0);
                }
            }
            catch (Exception ex)
            {
                UpdateProcessingStatus(ProcessingStatus.Failed(CBTError.General(ex.Message)));
                if (FloatingWindowController != null)
                {
                    FloatingWindowController.ScheduleAutoDismiss(3.0);
                }
            }
            finally
            {
                if (ReferenceEquals(_activeWorkflowCts, cts))
                {
                    _activeWorkflowCts = null;
                    _activeWorkflowTask = null;
                    _activeWorkflowStartedUtc = DateTime.MinValue;
                }
                try { cts.Dispose(); } catch { }
            }
        }

        private async Task RunWorkflowAsync(CancellationTokenSource cts)
        {
            try
            {
                cts.Token.ThrowIfCancellationRequested();
                await PerformCaptureAsync(cts.Token);

                cts.Token.ThrowIfCancellationRequested();
                await AnalyzeCurrentQuestionAsync(null, cts.Token);
            }
            catch (OperationCanceledException)
            {
                CBTLogger.Shared.Info(CBTLogger.Shared.Lifecycle, "Workflow execution cancelled");
                UpdateProcessingStatus(ProcessingStatus.Idle);
                if (FloatingWindowController != null)
                {
                    FloatingWindowController.Hide();
                }
            }
            catch (CBTError cbtErr)
            {
                UpdateProcessingStatus(ProcessingStatus.Failed(cbtErr));
                if (FloatingWindowController != null)
                {
                    FloatingWindowController.ScheduleAutoDismiss(3.0);
                }
            }
            catch (Exception ex)
            {
                UpdateProcessingStatus(ProcessingStatus.Failed(CBTError.General(ex.Message)));
                if (FloatingWindowController != null)
                {
                    FloatingWindowController.ScheduleAutoDismiss(3.0);
                }
            }
            finally
            {
                if (ReferenceEquals(_activeWorkflowCts, cts))
                {
                    _activeWorkflowCts = null;
                    _activeWorkflowTask = null;
                    _activeWorkflowStartedUtc = DateTime.MinValue;
                }
                try { cts.Dispose(); } catch { }
            }
        }

        public void CancelActiveWorkflow()
        {
            CancellationTokenSource cts = _activeWorkflowCts;
            _activeWorkflowCts = null;
            _activeWorkflowTask = null;
            _activeWorkflowStartedUtc = DateTime.MinValue;
            if (cts != null)
            {
                CBTLogger.Shared.Info(CBTLogger.Shared.Lifecycle, "Cancelling active workflow task");
                try { cts.Cancel(); } catch (ObjectDisposedException) { } catch { }
            }
            if (ProcessingStatus.IsBusy)
            {
                UpdateProcessingStatus(ProcessingStatus.Idle);
            }
            if (FloatingWindowController != null)
            {
                FloatingWindowController.Hide();
            }
        }

        private bool HasAnyVisibleAppWindow()
        {
            try
            {
                if (Application.Current != null && Application.Current.Dispatcher != null)
                {
                    bool visible = false;
                    Application.Current.Dispatcher.Invoke(new Action(delegate
                    {
                        bool dashVis = _dashboardWindow != null && _dashboardWindow.IsVisible && _dashboardWindow.Opacity > 0.01;
                        bool floatVis = FloatingWindowController != null && FloatingWindowController.Panel != null &&
                                        FloatingWindowController.Panel.IsVisible && FloatingWindowController.Panel.Opacity > 0.01;
                        visible = dashVis || floatVis;
                    }));
                    return visible;
                }
            }
            catch
            {
            }
            return false;
        }

        private void SetWindowsTemporarilyTransparentForCapture(bool transparent)
        {
            try
            {
                if (Application.Current != null && Application.Current.Dispatcher != null)
                {
                    Application.Current.Dispatcher.Invoke(new Action(delegate
                    {
                        if (_dashboardWindow != null && _dashboardWindow.IsVisible)
                        {
                            _dashboardWindow.Opacity = transparent ? 0.0 : 1.0;
                        }
                        if (FloatingWindowController != null && FloatingWindowController.Panel != null && FloatingWindowController.Panel.IsVisible)
                        {
                            FloatingWindowController.Panel.Opacity = transparent ? 0.0 : 1.0;
                        }
                    }));
                }
            }
            catch
            {
            }
        }

        public async Task<ParsedQuestion> PerformCaptureAsync(CancellationToken cancellationToken = default(CancellationToken))
        {
            // 1. Try UI Automation Accessibility inspection if enabled
            if (IsAccessibilityEnabled && AccessibilityReader.CheckPermission())
            {
                try
                {
                    AccessibilityExtractionResult axResult = await AccessibilityReader.ExtractFrontmostTextAsync();
                    if (axResult != null && !string.IsNullOrWhiteSpace(axResult.Text))
                    {
                        LastAccessibilityResult = axResult;
                        RecognizedTextLine syntheticLine = new RecognizedTextLine(axResult.Text, 1.0f, RectangleF.Empty);
                        OCRResult ocrEquivalent = new OCRResult(
                            new List<RecognizedTextLine> { syntheticLine },
                            new List<string> { "uia-native" },
                            0.01
                        );
                        LastOCRResult = ocrEquivalent;

                        UpdateProcessingStatus(ProcessingStatus.ParsingQuestion);
                        QuestionParser parser = new QuestionParser();
                        ParsedQuestion parsed = parser.Parse(ocrEquivalent);
                        LastParsedQuestion = parsed;

                        CBTLogger.Shared.Info(CBTLogger.Shared.Lifecycle, "Extracted and parsed question via Windows UI Automation");
                        return parsed;
                    }
                }
                catch (Exception ex)
                {
                    CBTLogger.Shared.Warning(
                        CBTLogger.Shared.Lifecycle,
                        string.Format("UI Automation text extraction failed ({0}); falling back to Windows Media OCR", ex.Message)
                    );
                }
            }

            // 2. Standard Screen Capture + Windows Media OCR pipeline
            try
            {
                UpdateProcessingStatus(ProcessingStatus.Capturing);
                bool hadVisibleOverlay = HasAnyVisibleAppWindow();
                if (hadVisibleOverlay)
                {
                    SetWindowsTemporarilyTransparentForCapture(true);
                }
                CapturedFrame frame;
                try
                {
                    if (hadVisibleOverlay)
                    {
                        await Task.Delay(16, cancellationToken);
                    }
                    frame = await CaptureManager.CaptureMainDisplayAsync();
                }
                finally
                {
                    if (hadVisibleOverlay)
                    {
                        SetWindowsTemporarilyTransparentForCapture(false);
                    }
                }
                return await ProcessCapturedFrameAsync(frame, false, cancellationToken);
            }
            catch (OperationCanceledException)
            {
                throw;
            }
            catch (CBTError cbtErr)
            {
                UpdateProcessingStatus(ProcessingStatus.Failed(cbtErr));
                throw;
            }
            catch (Exception ex)
            {
                CBTError wrapped = CBTError.CaptureFailed(ex.Message);
                UpdateProcessingStatus(ProcessingStatus.Failed(wrapped));
                throw wrapped;
            }
        }

        public async Task<ParsedQuestion> PerformRegionCaptureAsync(Rectangle physicalRegion, CancellationToken cancellationToken = default(CancellationToken))
        {
            try
            {
                UpdateProcessingStatus(ProcessingStatus.Capturing);
                CapturedFrame frame = await CaptureManager.CaptureRegionAsync(physicalRegion);
                return await ProcessCapturedFrameAsync(frame, true, cancellationToken);
            }
            catch (OperationCanceledException)
            {
                throw;
            }
            catch (CBTError cbtErr)
            {
                UpdateProcessingStatus(ProcessingStatus.Failed(cbtErr));
                throw;
            }
            catch (Exception ex)
            {
                CBTError wrapped = CBTError.CaptureFailed(ex.Message);
                UpdateProcessingStatus(ProcessingStatus.Failed(wrapped));
                throw wrapped;
            }
        }

        private async Task<ParsedQuestion> ProcessCapturedFrameAsync(CapturedFrame frame, bool isRegionCapture, CancellationToken cancellationToken)
        {
            LastCapturedFrame = frame;

            if (FloatingWindowController != null && Application.Current != null && Application.Current.Dispatcher != null)
            {
                var unusedShow = Application.Current.Dispatcher.BeginInvoke(new Action(delegate
                {
                    FloatingWindowController.Show();
                }));
            }

            cancellationToken.ThrowIfCancellationRequested();

            UpdateProcessingStatus(ProcessingStatus.RecognizingOCR);
            OCRResult ocrResult;
            try
            {
                VisionOCRService visionEngine = OCRService as VisionOCRService;
                Task<OCRResult> ocrTask = visionEngine != null
                    ? visionEngine.RecognizeTextAsync(frame.Image, new List<string> { "en-US", "id-ID" }, isRegionCapture)
                    : OCRService.RecognizeTextAsync(frame.Image, new List<string> { "en-US", "id-ID" });
                Task ocrTimeout = Task.Delay(15000, cancellationToken);
                Task finishedOcr = await Task.WhenAny(ocrTask, ocrTimeout);
                if (finishedOcr != ocrTask)
                {
                    cancellationToken.ThrowIfCancellationRequested();
                    throw CBTError.OCRRecognitionFailed("Windows Media OCR timed out after 15s.");
                }
                ocrResult = await ocrTask;
            }
            finally
            {
                // Immediately release the multi-megabyte raw screen Bitmap from RAM once OCR finishes
                frame.ReleaseImageMemory();
            }
            LastOCRResult = ocrResult;

            if (ocrResult == null || string.IsNullOrWhiteSpace(ocrResult.FullText))
            {
                throw CBTError.EmptyOCRResult();
            }

            cancellationToken.ThrowIfCancellationRequested();

            UpdateProcessingStatus(ProcessingStatus.ParsingQuestion);
            QuestionParser parser = new QuestionParser();
            ParsedQuestion parsed = parser.Parse(ocrResult);
            LastParsedQuestion = parsed;

            if (string.IsNullOrWhiteSpace(parsed.Stem) && (parsed.Options == null || parsed.Options.Count == 0))
            {
                throw CBTError.EmptyOCRResult();
            }

            UpdateProcessingStatus(ProcessingStatus.Idle);
            return parsed;
        }

        public async Task AnalyzeCurrentQuestionAsync(string apiKey = null, CancellationToken cancellationToken = default(CancellationToken))
        {
            ParsedQuestion question = LastParsedQuestion;
            if (question == null)
            {
                CBTLogger.Shared.Warning(CBTLogger.Shared.AI, "Analyze called without a parsed question available");
                CBTError err = CBTError.ParsingFailed("No parsed question available to analyze.");
                UpdateProcessingStatus(ProcessingStatus.Failed(err));
                throw err;
            }

            string effectiveKey = !string.IsNullOrEmpty(apiKey) ? apiKey : KeychainManager.GetKey(ActiveProviderKind);

            if (ActiveProviderKind != AIProviderKind.Mock && string.IsNullOrWhiteSpace(effectiveKey))
            {
                CBTError err = CBTError.ApiKeyMissing(AIProviderKindExtensions.ToDisplayName(ActiveProviderKind));
                UpdateProcessingStatus(ProcessingStatus.Failed(err));
                ShowDashboard();
                throw err;
            }

            string configuredModel = SettingsStore.Settings.GetModel(ActiveProviderKind);
            UpdateProcessingStatus(ProcessingStatus.QueryingAI(AIProviderKindExtensions.ToDisplayName(ActiveProviderKind)));
            if (FloatingWindowController != null)
            {
                FloatingWindowController.Show();
            }

            try
            {
                AIAnalysisResponse response = await AIProviderManager.AnalyzeAsync(
                    question,
                    effectiveKey,
                    configuredModel,
                    30.0,
                    cancellationToken
                );

                LastAIResponse = response;
                UpdateProcessingStatus(ProcessingStatus.Completed);
                if (FloatingWindowController != null)
                {
                    FloatingWindowController.UpdatePositionAndSize();
                }

                if (SettingsStore.Settings.IsHistoryEnabled)
                {
                    HistoryStore.Add(new HistoryItem(question, response));
                }

                if (FloatingWindowController != null)
                {
                    FloatingWindowController.ScheduleAutoDismiss(SettingsStore.Settings.AutoDismissDelay);
                }
            }
            catch (OperationCanceledException)
            {
                throw;
            }
            catch (CBTError cbtErr)
            {
                UpdateProcessingStatus(ProcessingStatus.Failed(cbtErr));
                throw;
            }
            catch (Exception ex)
            {
                CBTError wrapped = CBTError.General(ex.Message);
                UpdateProcessingStatus(ProcessingStatus.Failed(wrapped));
                throw wrapped;
            }
        }

        public void RegisterDashboardWindow(Window window)
        {
            _dashboardWindow = window;
            IsDashboardVisible = window != null && window.IsVisible;
        }

        public void ShowDashboard()
        {
            if (_dashboardWindow != null)
            {
                if (!_dashboardWindow.IsVisible)
                {
                    _dashboardWindow.Show();
                }
                if (_dashboardWindow.WindowState == WindowState.Minimized)
                {
                    _dashboardWindow.WindowState = WindowState.Normal;
                }
                _dashboardWindow.Activate();
                IsDashboardVisible = true;
            }
            else
            {
                IsDashboardVisible = true;
            }
        }

        public void HideDashboard()
        {
            if (_dashboardWindow != null)
            {
                _dashboardWindow.Hide();
            }
            IsDashboardVisible = false;
        }

        public void ToggleDashboard()
        {
            if (IsDashboardVisible)
            {
                HideDashboard();
            }
            else
            {
                ShowDashboard();
            }
        }

        public void UpdateProcessingStatus(ProcessingStatus status)
        {
            ProcessingStatus = status ?? ProcessingStatus.Idle;
            CBTLogger.Shared.Info(CBTLogger.Shared.Lifecycle, "Processing status changed to: " + ProcessingStatus.DisplayText);
        }

        public void QuitApplication()
        {
            CBTLogger.Shared.Info(CBTLogger.Shared.Lifecycle, "Explicit application quit initiated; cancelling active tasks and unregistering shortcuts");
            CancelActiveWorkflow();
            ShortcutManager.Unregister();
            if (FloatingWindowController != null)
            {
                FloatingWindowController.Close();
            }
            if (Application.Current != null)
            {
                Application.Current.Shutdown();
            }
        }

        private void NotifyChanged(string propertyName)
        {
            PropertyChangedEventHandler propHandler = PropertyChanged;
            if (propHandler != null)
            {
                propHandler(this, new PropertyChangedEventArgs(propertyName));
            }

            EventHandler stateHandler = StateChanged;
            if (stateHandler != null)
            {
                stateHandler(this, EventArgs.Empty);
            }
        }
    }
}
