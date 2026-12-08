using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;
using CBTAssistant.Core;
using CBTAssistant.Diagnostics;

namespace CBTAssistant.Input
{
    public interface IShortcutManaging
    {
        void Register(ShortcutConfiguration configuration, Action handler);
        void RegisterRegion(ShortcutConfiguration configuration, Action handler);
        void Unregister();
        void UnregisterRegion();
        bool IsRegistered { get; }
    }

    /// <summary>
    /// Native Windows event manager supporting dual independent global triggers (Full-Screen + Select Area)
    /// via Win32 RegisterHotKey and a dedicated background message-loop thread for low-level keyboard hooks.
    /// </summary>
    public sealed class ShortcutManager : IShortcutManaging, IDisposable
    {
        public static readonly ShortcutManager Shared = new ShortcutManager();

        private const int PRIMARY_HOTKEY_ID = 0xBF01;
        private const int REGION_HOTKEY_ID = 0xBF02;
        private const int WM_HOTKEY = 0x0312;
        private const int WH_KEYBOARD_LL = 13;
        private const int WM_KEYDOWN = 0x0100;
        private const int WM_SYSKEYDOWN = 0x0104;
        private const int WM_KEYUP = 0x0101;
        private const int WM_SYSKEYUP = 0x0105;

        private readonly object _lock = new object();
        private Thread _pumpThread;
        private Control _pumpMarshalControl;
        private HotKeyMessageWindow _messageWindow;
        private IntPtr _hookHandle = IntPtr.Zero;
        private LowLevelKeyboardProc _hookProcDelegate;

        private readonly TriggerBinding _primaryBinding = new TriggerBinding(PRIMARY_HOTKEY_ID);
        private readonly TriggerBinding _regionBinding = new TriggerBinding(REGION_HOTKEY_ID);

        public ShortcutManager()
        {
        }

        public bool IsRegistered
        {
            get
            {
                lock (_lock)
                {
                    return _primaryBinding.IsActive || _regionBinding.IsActive;
                }
            }
        }

        public bool IsPrimaryRegistered
        {
            get
            {
                lock (_lock)
                {
                    return _primaryBinding.IsActive;
                }
            }
        }

        public bool IsRegionRegistered
        {
            get
            {
                lock (_lock)
                {
                    return _regionBinding.IsActive;
                }
            }
        }

        private void EnsurePumpThread()
        {
            if (_pumpMarshalControl != null && _pumpThread != null && _pumpThread.IsAlive)
            {
                return;
            }

            using (ManualResetEventSlim ready = new ManualResetEventSlim(false))
            {
                Control createdControl = null;
                Thread t = new Thread(delegate()
                {
                    Control ctrl = new Control();
                    IntPtr unusedHandle = ctrl.Handle;
                    createdControl = ctrl;
                    ready.Set();
                    System.Windows.Forms.Application.Run();
                });
                t.IsBackground = true;
                t.Name = "BeFool.ShortcutPump";
                t.SetApartmentState(ApartmentState.STA);
                t.Start();
                ready.Wait(3000);
                _pumpThread = t;
                _pumpMarshalControl = createdControl;
            }
        }

        private void RunOnPumpThread(Action action)
        {
            EnsurePumpThread();
            Control ctrl = _pumpMarshalControl;
            if (ctrl != null && !ctrl.IsDisposed && ctrl.InvokeRequired)
            {
                ctrl.Invoke(action);
            }
            else
            {
                action();
            }
        }

        public void Register(ShortcutConfiguration configuration, Action handler)
        {
            lock (_lock)
            {
                RunOnPumpThread(delegate
                {
                    RegisterSlot(_primaryBinding, configuration, handler, "Primary");
                });
            }
        }

        public void RegisterRegion(ShortcutConfiguration configuration, Action handler)
        {
            lock (_lock)
            {
                RunOnPumpThread(delegate
                {
                    RegisterSlot(_regionBinding, configuration, handler, "Select Area");
                });
            }
        }

        public void Unregister()
        {
            lock (_lock)
            {
                if (_pumpMarshalControl != null && !_pumpMarshalControl.IsDisposed && _pumpThread != null && _pumpThread.IsAlive)
                {
                    RunOnPumpThread(UnregisterAllLocked);
                }
                else
                {
                    UnregisterAllLocked();
                }
            }
        }

        public void UnregisterRegion()
        {
            lock (_lock)
            {
                if (_pumpMarshalControl != null && !_pumpMarshalControl.IsDisposed && _pumpThread != null && _pumpThread.IsAlive)
                {
                    RunOnPumpThread(delegate
                    {
                        UnregisterSlot(_regionBinding);
                        SyncLowLevelHook();
                    });
                }
                else
                {
                    UnregisterSlot(_regionBinding);
                    SyncLowLevelHook();
                }
            }
        }

        public void Dispose()
        {
            lock (_lock)
            {
                if (_pumpMarshalControl != null && !_pumpMarshalControl.IsDisposed && _pumpThread != null && _pumpThread.IsAlive)
                {
                    try
                    {
                        RunOnPumpThread(delegate
                        {
                            UnregisterAllLocked();
                            if (_messageWindow != null)
                            {
                                _messageWindow.Dispose();
                                _messageWindow = null;
                            }
                            System.Windows.Forms.Application.ExitThread();
                        });
                    }
                    catch { }
                    try { _pumpMarshalControl.Dispose(); } catch { }
                    _pumpMarshalControl = null;
                    _pumpThread = null;
                }
                else
                {
                    UnregisterAllLocked();
                    if (_messageWindow != null)
                    {
                        _messageWindow.Dispose();
                        _messageWindow = null;
                    }
                }
            }
        }

        private void UnregisterAllLocked()
        {
            UnregisterSlot(_primaryBinding);
            UnregisterSlot(_regionBinding);
            SyncLowLevelHook();
        }

        private void UnregisterSlot(TriggerBinding slot)
        {
            if (slot.IsHotKeyRegistered && _messageWindow != null && _messageWindow.Handle != IntPtr.Zero)
            {
                UnregisterHotKey(_messageWindow.Handle, slot.HotKeyId);
            }
            slot.Reset();
        }

        private void RegisterSlot(TriggerBinding slot, ShortcutConfiguration configuration, Action handler, string slotLabel)
        {
            UnregisterSlot(slot);

            if (configuration == null || !configuration.IsEnabled)
            {
                SyncLowLevelHook();
                return;
            }

            slot.ActionHandler = handler;

            switch (configuration.Mode)
            {
                case TriggerMode.Hotkey:
                    uint mods = ShortcutModifiersExtensions.ToWin32Modifiers(configuration.Modifiers);
                    uint vk = configuration.Key != null ? configuration.Key.KeyCode : 0x20;
                    if (mods == 0)
                    {
                        slot.ConfigureSingleKey((int)vk);
                    }
                    else
                    {
                        RegisterSlotHotKey(slot, vk, mods);
                    }
                    CBTLogger.Shared.Info(CBTLogger.Shared.Shortcut, string.Format("Registered {0} Win32 Hotkey: {1}", slotLabel, configuration.DisplayString));
                    break;

                case TriggerMode.FunctionKey:
                    uint fnVk = configuration.FunctionKey != null ? configuration.FunctionKey.KeyCode : 0x77;
                    RegisterSlotHotKey(slot, fnVk, 0);
                    CBTLogger.Shared.Info(CBTLogger.Shared.Shortcut, string.Format("Registered {0} Function Key: {1}", slotLabel, configuration.DisplayString));
                    break;

                case TriggerMode.DoubleTap:
                    slot.ConfigureDoubleTap(configuration.DoubleTapKey);
                    CBTLogger.Shared.Info(CBTLogger.Shared.Shortcut, string.Format("Registered {0} Double-Tap trigger: {1}", slotLabel, configuration.DisplayString));
                    break;

                case TriggerMode.Keyword:
                    slot.ConfigureKeyword(configuration.Keyword);
                    CBTLogger.Shared.Info(CBTLogger.Shared.Shortcut, string.Format("Registered {0} Keyword trigger: \"{1}\"", slotLabel, configuration.Keyword));
                    break;
            }

            SyncLowLevelHook();
        }

        private void RegisterSlotHotKey(TriggerBinding slot, uint vk, uint modifiers)
        {
            if (_messageWindow == null || _messageWindow.Handle == IntPtr.Zero)
            {
                if (_messageWindow != null)
                {
                    try { _messageWindow.Dispose(); } catch { }
                }
                _messageWindow = new HotKeyMessageWindow(this);
            }

            bool ok = RegisterHotKey(_messageWindow.Handle, slot.HotKeyId, modifiers, vk);
            slot.IsHotKeyRegistered = true;
            if (!ok)
            {
                int err = Marshal.GetLastWin32Error();
                CBTLogger.Shared.Warning(
                    CBTLogger.Shared.Shortcut,
                    string.Format("RegisterHotKey (id {0}) failed (Win32 error {1}); activating low-level keyboard hook fallback", slot.HotKeyId, err)
                );
                if (System.Windows.Application.Current != null)
                {
                    slot.ConfigureHotkeyFallback((int)vk, modifiers);
                }
            }
        }

        private void SyncLowLevelHook()
        {
            bool needHook = _primaryBinding.NeedsLowLevelHook || _regionBinding.NeedsLowLevelHook;
            if (needHook && _hookHandle == IntPtr.Zero)
            {
                _hookProcDelegate = HookCallback;
                using (Process curProcess = Process.GetCurrentProcess())
                using (ProcessModule curModule = curProcess.MainModule)
                {
                    IntPtr moduleHandle = GetModuleHandle(curModule.ModuleName);
                    _hookHandle = SetWindowsHookEx(WH_KEYBOARD_LL, _hookProcDelegate, moduleHandle, 0);
                }
            }
            else if (!needHook && _hookHandle != IntPtr.Zero)
            {
                UnhookWindowsHookEx(_hookHandle);
                _hookHandle = IntPtr.Zero;
                _hookProcDelegate = null;
            }
        }

        private IntPtr HookCallback(int nCode, IntPtr wParam, IntPtr lParam)
        {
            try
            {
                if (nCode >= 0)
                {
                    int msg = wParam.ToInt32();
                    int vkCode = Marshal.ReadInt32(lParam);
                    _primaryBinding.ProcessKeyEvent(msg, vkCode);
                    _regionBinding.ProcessKeyEvent(msg, vkCode);
                }
            }
            catch
            {
            }

            return CallNextHookEx(_hookHandle, nCode, wParam, lParam);
        }

        internal void TriggerHotKey(int hotKeyId)
        {
            if (hotKeyId == PRIMARY_HOTKEY_ID)
            {
                _primaryBinding.Fire();
            }
            else if (hotKeyId == REGION_HOTKEY_ID)
            {
                _regionBinding.Fire();
            }
        }

        private static bool AreModifiersPressed(uint mods)
        {
            if ((mods & ShortcutModifiersExtensions.MOD_CONTROL) != 0 && (GetAsyncKeyState(0x11) & 0x8000) == 0) return false;
            if ((mods & ShortcutModifiersExtensions.MOD_SHIFT) != 0 && (GetAsyncKeyState(0x10) & 0x8000) == 0) return false;
            if ((mods & ShortcutModifiersExtensions.MOD_ALT) != 0 && (GetAsyncKeyState(0x12) & 0x8000) == 0) return false;
            return true;
        }

        private static bool IsMatchingModifierKey(int vk, DoubleTapKey key)
        {
            switch (key)
            {
                case DoubleTapKey.Control:
                    return vk == 0x11 || vk == 0xA2 || vk == 0xA3;
                case DoubleTapKey.Shift:
                    return vk == 0x10 || vk == 0xA0 || vk == 0xA1;
                case DoubleTapKey.Win:
                    return vk == 0x5B || vk == 0x5C;
                case DoubleTapKey.Alt:
                    return vk == 0x12 || vk == 0xA4 || vk == 0xA5;
                default:
                    return false;
            }
        }

        private static char VkToChar(int vk)
        {
            if (vk >= 0x41 && vk <= 0x5A)
            {
                return (char)('a' + (vk - 0x41));
            }
            if (vk >= 0x30 && vk <= 0x39)
            {
                return (char)('0' + (vk - 0x30));
            }
            return '\0';
        }

        private sealed class TriggerBinding
        {
            public int HotKeyId { get; private set; }
            public Action ActionHandler { get; set; }
            public bool IsHotKeyRegistered { get; set; }

            private bool _isSingleKeyMode;
            private int _targetSingleKeyVk;
            private bool _singleKeyCurrentlyDown;

            private bool _isHotkeyFallbackMode;
            private int _targetHotkeyVk;
            private uint _targetHotkeyModifiers;
            private bool _hotkeyComboCurrentlyDown;

            private bool _isDoubleTapMode;
            private DoubleTapKey _targetDoubleTapKey;
            private bool _modifierCurrentlyDown;
            private DateTime _lastModifierPressTime = DateTime.MinValue;

            private bool _isKeywordMode;
            private string _targetKeyword = string.Empty;
            private string _keyBuffer = string.Empty;

            public TriggerBinding(int hotKeyId)
            {
                HotKeyId = hotKeyId;
            }

            public bool NeedsLowLevelHook
            {
                get { return _isSingleKeyMode || _isHotkeyFallbackMode || _isDoubleTapMode || _isKeywordMode; }
            }

            public bool IsActive
            {
                get { return IsHotKeyRegistered || NeedsLowLevelHook; }
            }

            public void Reset()
            {
                IsHotKeyRegistered = false;
                _isSingleKeyMode = false;
                _singleKeyCurrentlyDown = false;
                _isHotkeyFallbackMode = false;
                _hotkeyComboCurrentlyDown = false;
                _isDoubleTapMode = false;
                _modifierCurrentlyDown = false;
                _lastModifierPressTime = DateTime.MinValue;
                _isKeywordMode = false;
                _targetKeyword = string.Empty;
                _keyBuffer = string.Empty;
                ActionHandler = null;
            }

            public void ConfigureSingleKey(int vkCode)
            {
                _isSingleKeyMode = true;
                _targetSingleKeyVk = vkCode;
                _singleKeyCurrentlyDown = false;
            }

            public void ConfigureHotkeyFallback(int vkCode, uint modifiers)
            {
                _isHotkeyFallbackMode = true;
                _targetHotkeyVk = vkCode;
                _targetHotkeyModifiers = modifiers;
                _hotkeyComboCurrentlyDown = false;
            }

            public void ConfigureDoubleTap(DoubleTapKey key)
            {
                _isDoubleTapMode = true;
                _targetDoubleTapKey = key;
                _modifierCurrentlyDown = false;
                _lastModifierPressTime = DateTime.MinValue;
            }

            public void ConfigureKeyword(string keyword)
            {
                string clean = (keyword ?? string.Empty).Trim().ToLowerInvariant();
                if (string.IsNullOrEmpty(clean)) clean = "bf";
                _isKeywordMode = true;
                _targetKeyword = clean;
                _keyBuffer = string.Empty;
            }

            public void Fire()
            {
                Action callback = ActionHandler;
                if (callback != null)
                {
                    callback();
                }
            }

            public void ProcessKeyEvent(int msg, int vkCode)
            {
                if (_isHotkeyFallbackMode)
                {
                    if (vkCode == _targetHotkeyVk)
                    {
                        if (msg == WM_KEYDOWN || msg == WM_SYSKEYDOWN)
                        {
                            if (!_hotkeyComboCurrentlyDown && AreModifiersPressed(_targetHotkeyModifiers))
                            {
                                _hotkeyComboCurrentlyDown = true;
                                Fire();
                            }
                        }
                        else if (msg == WM_KEYUP || msg == WM_SYSKEYUP)
                        {
                            _hotkeyComboCurrentlyDown = false;
                        }
                    }
                }
                else if (_isSingleKeyMode)
                {
                    if (vkCode == _targetSingleKeyVk)
                    {
                        if (msg == WM_KEYDOWN || msg == WM_SYSKEYDOWN)
                        {
                            if (!_singleKeyCurrentlyDown)
                            {
                                _singleKeyCurrentlyDown = true;
                                Fire();
                            }
                        }
                        else if (msg == WM_KEYUP || msg == WM_SYSKEYUP)
                        {
                            _singleKeyCurrentlyDown = false;
                        }
                    }
                }
                else if (_isDoubleTapMode)
                {
                    if (IsMatchingModifierKey(vkCode, _targetDoubleTapKey))
                    {
                        if (msg == WM_KEYDOWN || msg == WM_SYSKEYDOWN)
                        {
                            if (!_modifierCurrentlyDown)
                            {
                                _modifierCurrentlyDown = true;
                                DateTime now = DateTime.UtcNow;
                                double elapsedMs = (now - _lastModifierPressTime).TotalMilliseconds;
                                if (elapsedMs <= 380.0)
                                {
                                    _lastModifierPressTime = DateTime.MinValue;
                                    Fire();
                                }
                                else
                                {
                                    _lastModifierPressTime = now;
                                }
                            }
                        }
                        else if (msg == WM_KEYUP || msg == WM_SYSKEYUP)
                        {
                            _modifierCurrentlyDown = false;
                        }
                    }
                }
                else if (_isKeywordMode && msg == WM_KEYDOWN)
                {
                    char ch = VkToChar(vkCode);
                    if (ch != '\0')
                    {
                        _keyBuffer += ch;
                        int maxBuffer = Math.Max(_targetKeyword.Length, 8);
                        if (_keyBuffer.Length > maxBuffer)
                        {
                            _keyBuffer = _keyBuffer.Substring(_keyBuffer.Length - maxBuffer);
                        }

                        if (_keyBuffer.EndsWith(_targetKeyword, StringComparison.OrdinalIgnoreCase))
                        {
                            _keyBuffer = string.Empty;
                            Fire();
                        }
                    }
                }
            }
        }

        private sealed class HotKeyMessageWindow : NativeWindow, IDisposable
        {
            private readonly ShortcutManager _owner;

            public HotKeyMessageWindow(ShortcutManager owner)
            {
                _owner = owner;
                CreateHandle(new CreateParams());
            }

            protected override void WndProc(ref Message m)
            {
                if (m.Msg == WM_HOTKEY)
                {
                    _owner.TriggerHotKey(m.WParam.ToInt32());
                }
                base.WndProc(ref m);
            }

            public void Dispose()
            {
                if (Handle != IntPtr.Zero)
                {
                    DestroyHandle();
                }
            }
        }

        #region Win32 User32 & Kernel32 P/Invoke

        private delegate IntPtr LowLevelKeyboardProc(int nCode, IntPtr wParam, IntPtr lParam);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool UnregisterHotKey(IntPtr hWnd, int id);

        [DllImport("user32.dll", CharSet = CharSet.Auto, SetLastError = true)]
        private static extern IntPtr SetWindowsHookEx(int idHook, LowLevelKeyboardProc lpfn, IntPtr hMod, uint dwThreadId);

        [DllImport("user32.dll", CharSet = CharSet.Auto, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool UnhookWindowsHookEx(IntPtr hhk);

        [DllImport("user32.dll", CharSet = CharSet.Auto, SetLastError = true)]
        private static extern IntPtr CallNextHookEx(IntPtr hhk, int nCode, IntPtr wParam, IntPtr lParam);

        [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
        private static extern IntPtr GetModuleHandle(string lpModuleName);

        [DllImport("user32.dll")]
        private static extern short GetAsyncKeyState(int vKey);

        #endregion
    }
}
