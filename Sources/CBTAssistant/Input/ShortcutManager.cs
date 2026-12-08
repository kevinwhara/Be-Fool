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
        void Unregister();
        bool IsRegistered { get; }
    }

    /// <summary>
    /// Native Windows event manager supporting Win32 RegisterHotKey (Hotkeys & Function Keys)
    /// and opt-in volatile in-memory keyboard hooks for Double-Tap modifiers and Keyword sequences.
    /// </summary>
    public sealed class ShortcutManager : IShortcutManaging, IDisposable
    {
        public static readonly ShortcutManager Shared = new ShortcutManager();

        private const int HOTKEY_ID = 0xBF01;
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
        private bool _isHotKeyRegistered;
        private IntPtr _hookHandle = IntPtr.Zero;
        private LowLevelKeyboardProc _hookProcDelegate;
        private Action _actionHandler;

        // Double-tap tracking state
        private DoubleTapKey _targetDoubleTapKey;
        private bool _isDoubleTapMode;
        private bool _modifierCurrentlyDown;
        private DateTime _lastModifierPressTime = DateTime.MinValue;

        // Single-key hook tracking state (when Modifiers == None, e.g. Space bar, so normal typing still works)
        private bool _isSingleKeyMode;
        private int _targetSingleKeyVk;
        private bool _singleKeyCurrentlyDown;
        private bool _isHotkeyFallbackMode;
        private int _targetHotkeyVk;
        private uint _targetHotkeyModifiers;
        private bool _hotkeyComboCurrentlyDown;
        private bool _isKeywordMode;
        private string _targetKeyword = string.Empty;
        private string _keyBuffer = string.Empty;

        public ShortcutManager()
        {
        }

        public bool IsRegistered
        {
            get
            {
                lock (_lock)
                {
                    return _isHotKeyRegistered || _hookHandle != IntPtr.Zero;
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
                    IntPtr unusedHandle = ctrl.Handle; // Force Win32 HWND creation on this thread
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
                if (configuration == null || !configuration.IsEnabled)
                {
                    RunOnPumpThread(UnregisterLocked);
                    return;
                }

                RunOnPumpThread(delegate
                {
                    UnregisterLocked();
                    _actionHandler = handler;

                    switch (configuration.Mode)
                    {
                        case TriggerMode.Hotkey:
                            uint mods = ShortcutModifiersExtensions.ToWin32Modifiers(configuration.Modifiers);
                            uint vk = configuration.Key != null ? configuration.Key.KeyCode : 0x20;
                            if (mods == 0)
                            {
                                RegisterSingleKeyMonitor((int)vk);
                            }
                            else
                            {
                                RegisterWin32HotKey(vk, mods);
                            }
                            CBTLogger.Shared.Info(CBTLogger.Shared.Shortcut, "Registered Win32 Hotkey: " + configuration.DisplayString);
                            break;

                        case TriggerMode.FunctionKey:
                            uint fnVk = configuration.FunctionKey != null ? configuration.FunctionKey.KeyCode : 0x77;
                            RegisterWin32HotKey(fnVk, 0);
                            CBTLogger.Shared.Info(CBTLogger.Shared.Shortcut, "Registered Function Key: " + configuration.DisplayString);
                            break;

                        case TriggerMode.DoubleTap:
                            RegisterDoubleTapMonitor(configuration.DoubleTapKey);
                            CBTLogger.Shared.Info(CBTLogger.Shared.Shortcut, "Registered Double-Tap trigger: " + configuration.DisplayString);
                            break;

                        case TriggerMode.Keyword:
                            RegisterKeywordMonitor(configuration.Keyword);
                            CBTLogger.Shared.Info(CBTLogger.Shared.Shortcut, string.Format("Registered Keyword trigger: \"{0}\"", configuration.Keyword));
                            break;
                    }
                });
            }
        }

        public void Unregister()
        {
            lock (_lock)
            {
                if (_pumpMarshalControl != null && !_pumpMarshalControl.IsDisposed && _pumpThread != null && _pumpThread.IsAlive)
                {
                    RunOnPumpThread(UnregisterLocked);
                }
                else
                {
                    UnregisterLocked();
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
                            UnregisterLocked();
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
                    UnregisterLocked();
                    if (_messageWindow != null)
                    {
                        _messageWindow.Dispose();
                        _messageWindow = null;
                    }
                }
            }
        }

        private void UnregisterLocked()
        {
            if (_isHotKeyRegistered && _messageWindow != null && _messageWindow.Handle != IntPtr.Zero)
            {
                UnregisterHotKey(_messageWindow.Handle, HOTKEY_ID);
            }
            _isHotKeyRegistered = false;

            if (_hookHandle != IntPtr.Zero)
            {
                UnhookWindowsHookEx(_hookHandle);
                _hookHandle = IntPtr.Zero;
            }
            _hookProcDelegate = null;

            _isSingleKeyMode = false;
            _singleKeyCurrentlyDown = false;
            _isHotkeyFallbackMode = false;
            _hotkeyComboCurrentlyDown = false;
            _isDoubleTapMode = false;
            _isKeywordMode = false;
            _modifierCurrentlyDown = false;
            _keyBuffer = string.Empty;
            _actionHandler = null;
        }

        private void RegisterSingleKeyMonitor(int vkCode)
        {
            _isSingleKeyMode = true;
            _isDoubleTapMode = false;
            _isKeywordMode = false;
            _targetSingleKeyVk = vkCode;
            _singleKeyCurrentlyDown = false;
            InstallLowLevelHook();
        }

        private void RegisterWin32HotKey(uint vk, uint modifiers)
        {
            if (_messageWindow == null || _messageWindow.Handle == IntPtr.Zero)
            {
                if (_messageWindow != null)
                {
                    try { _messageWindow.Dispose(); } catch { }
                }
                _messageWindow = new HotKeyMessageWindow(this);
            }

            bool ok = RegisterHotKey(_messageWindow.Handle, HOTKEY_ID, modifiers, vk);
            if (!ok)
            {
                int err = Marshal.GetLastWin32Error();
                CBTLogger.Shared.Warning(
                    CBTLogger.Shared.Shortcut,
                    string.Format("RegisterHotKey failed (Win32 error {0}); activating low-level keyboard hook fallback", err)
                );
                _isHotKeyRegistered = true;
                if (System.Windows.Application.Current != null)
                {
                    _isHotkeyFallbackMode = true;
                    _targetHotkeyVk = (int)vk;
                    _targetHotkeyModifiers = modifiers;
                    _hotkeyComboCurrentlyDown = false;
                    InstallLowLevelHook();
                }
                return;
            }

            _isHotKeyRegistered = true;
        }

        private void RegisterDoubleTapMonitor(DoubleTapKey key)
        {
            _isDoubleTapMode = true;
            _isKeywordMode = false;
            _targetDoubleTapKey = key;
            _modifierCurrentlyDown = false;
            _lastModifierPressTime = DateTime.MinValue;
            InstallLowLevelHook();
        }

        private void RegisterKeywordMonitor(string keyword)
        {
            string clean = (keyword ?? string.Empty).Trim().ToLowerInvariant();
            if (string.IsNullOrEmpty(clean)) clean = "bf";

            _isKeywordMode = true;
            _isDoubleTapMode = false;
            _targetKeyword = clean;
            _keyBuffer = string.Empty;
            InstallLowLevelHook();
        }

        private void InstallLowLevelHook()
        {
            _hookProcDelegate = HookCallback;
            using (Process curProcess = Process.GetCurrentProcess())
            using (ProcessModule curModule = curProcess.MainModule)
            {
                IntPtr moduleHandle = GetModuleHandle(curModule.ModuleName);
                _hookHandle = SetWindowsHookEx(WH_KEYBOARD_LL, _hookProcDelegate, moduleHandle, 0);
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

                    if (_isHotkeyFallbackMode)
                    {
                        if (vkCode == _targetHotkeyVk)
                        {
                            if (msg == WM_KEYDOWN || msg == WM_SYSKEYDOWN)
                            {
                                if (!_hotkeyComboCurrentlyDown && AreModifiersPressed(_targetHotkeyModifiers))
                                {
                                    _hotkeyComboCurrentlyDown = true;
                                    TriggerAction();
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
                                    TriggerAction();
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
                                        TriggerAction();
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
                        // Only process A-Z and 0-9 characters for rolling in-memory keyword match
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
                                TriggerAction();
                            }
                        }
                    }
                }
            }
            catch
            {
            }

            return CallNextHookEx(_hookHandle, nCode, wParam, lParam);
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
                    return vk == 0x11 || vk == 0xA2 || vk == 0xA3; // VK_CONTROL, VK_LCONTROL, VK_RCONTROL
                case DoubleTapKey.Shift:
                    return vk == 0x10 || vk == 0xA0 || vk == 0xA1; // VK_SHIFT, VK_LSHIFT, VK_RSHIFT
                case DoubleTapKey.Win:
                    return vk == 0x5B || vk == 0x5C; // VK_LWIN, VK_RWIN
                case DoubleTapKey.Alt:
                    return vk == 0x12 || vk == 0xA4 || vk == 0xA5; // VK_MENU, VK_LMENU, VK_RMENU
                default:
                    return false;
            }
        }

        private static char VkToChar(int vk)
        {
            if (vk >= 0x41 && vk <= 0x5A) // A-Z
            {
                return (char)('a' + (vk - 0x41));
            }
            if (vk >= 0x30 && vk <= 0x39) // 0-9
            {
                return (char)('0' + (vk - 0x30));
            }
            return '\0';
        }

        internal void TriggerAction()
        {
            Action callback = _actionHandler;
            if (callback != null)
            {
                callback();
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
                if (m.Msg == WM_HOTKEY && m.WParam.ToInt32() == HOTKEY_ID)
                {
                    _owner.TriggerAction();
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
