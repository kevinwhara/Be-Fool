using System;
using System.Collections.Generic;

namespace CBTAssistant.Input
{
    public enum TriggerMode
    {
        Hotkey,
        FunctionKey,
        DoubleTap,
        Keyword
    }

    public static class TriggerModeExtensions
    {
        public static string ToDisplayName(TriggerMode mode)
        {
            switch (mode)
            {
                case TriggerMode.Hotkey:
                    return "Hotkey Combo (Ctrl+Shift+...)";
                case TriggerMode.FunctionKey:
                    return "Single Function Key (F1-F12)";
                case TriggerMode.DoubleTap:
                    return "Double-Tap Key";
                case TriggerMode.Keyword:
                    return "Keyword Sequence";
                default:
                    return "Hotkey Combo (Ctrl+Shift+...)";
            }
        }
    }

    public enum DoubleTapKey
    {
        Control,
        Shift,
        Win,
        Alt
    }

    public static class DoubleTapKeyExtensions
    {
        public static string ToDisplayName(DoubleTapKey key)
        {
            switch (key)
            {
                case DoubleTapKey.Control:
                    return "Control (Ctrl Ctrl)";
                case DoubleTapKey.Shift:
                    return "Shift (Shift Shift)";
                case DoubleTapKey.Win:
                    return "Windows (Win Win)";
                case DoubleTapKey.Alt:
                    return "Alt (Alt Alt)";
                default:
                    return "Control (Ctrl Ctrl)";
            }
        }
    }

    /// <summary>
    /// Modifier keys supported for global Windows hotkeys.
    /// </summary>
    [Flags]
    public enum ShortcutModifiers : uint
    {
        None = 0,
        Command = 1 << 0, // Maps to Ctrl/Win primary modifier on Windows (or ⌘ symbol for parity)
        Option = 1 << 1,  // Maps to Alt (MOD_ALT)
        Control = 1 << 2, // Maps to Ctrl (MOD_CONTROL)
        Shift = 1 << 3    // Maps to Shift (MOD_SHIFT)
    }

    public static class ShortcutModifiersExtensions
    {
        // Win32 RegisterHotKey modifiers
        public const uint MOD_ALT = 0x0001;
        public const uint MOD_CONTROL = 0x0002;
        public const uint MOD_SHIFT = 0x0004;
        public const uint MOD_WIN = 0x0008;

        public static uint ToWin32Modifiers(ShortcutModifiers mods)
        {
            uint flags = 0;
            if ((mods & ShortcutModifiers.Command) != 0) flags |= MOD_CONTROL;
            if ((mods & ShortcutModifiers.Control) != 0) flags |= MOD_CONTROL;
            if ((mods & ShortcutModifiers.Option) != 0) flags |= MOD_ALT;
            if ((mods & ShortcutModifiers.Shift) != 0) flags |= MOD_SHIFT;
            return flags;
        }

        public static string ToDisplayString(ShortcutModifiers mods)
        {
            string symbols = string.Empty;
            if ((mods & ShortcutModifiers.Control) != 0) symbols += "Ctrl+";
            if ((mods & ShortcutModifiers.Option) != 0) symbols += "Alt+";
            if ((mods & ShortcutModifiers.Shift) != 0) symbols += "Shift+";
            if ((mods & ShortcutModifiers.Command) != 0 && (mods & ShortcutModifiers.Control) == 0) symbols += "Ctrl+";
            return symbols;
        }
    }

    /// <summary>
    /// Represents a physical virtual-key code (VK_*) for a global shortcut on Windows.
    /// </summary>
    public sealed class ShortcutKey : IEquatable<ShortcutKey>
    {
        public uint KeyCode { get; set; }
        public string Name { get; set; }

        public ShortcutKey()
        {
            KeyCode = 0x43; // 'C'
            Name = "C";
        }

        public ShortcutKey(uint keyCode, string name)
        {
            KeyCode = keyCode;
            Name = name ?? string.Empty;
        }

        // Standard Windows Virtual Key (VK) codes
        public static readonly ShortcutKey KeyC = new ShortcutKey(0x43, "C");
        public static readonly ShortcutKey KeyX = new ShortcutKey(0x58, "X");
        public static readonly ShortcutKey KeyA = new ShortcutKey(0x41, "A");
        public static readonly ShortcutKey KeyS = new ShortcutKey(0x53, "S");
        public static readonly ShortcutKey KeyD = new ShortcutKey(0x44, "D");
        public static readonly ShortcutKey KeyZ = new ShortcutKey(0x5A, "Z");
        public static readonly ShortcutKey KeySpace = new ShortcutKey(0x20, "Space");
        public static readonly ShortcutKey KeyReturn = new ShortcutKey(0x0D, "Return");
        public static readonly ShortcutKey Key1 = new ShortcutKey(0x31, "1");
        public static readonly ShortcutKey Key2 = new ShortcutKey(0x32, "2");

        // Function keys VK_F1 (0x70) .. VK_F12 (0x7B)
        public static readonly ShortcutKey KeyF1 = new ShortcutKey(0x70, "F1");
        public static readonly ShortcutKey KeyF2 = new ShortcutKey(0x71, "F2");
        public static readonly ShortcutKey KeyF3 = new ShortcutKey(0x72, "F3");
        public static readonly ShortcutKey KeyF4 = new ShortcutKey(0x73, "F4");
        public static readonly ShortcutKey KeyF5 = new ShortcutKey(0x74, "F5");
        public static readonly ShortcutKey KeyF6 = new ShortcutKey(0x75, "F6");
        public static readonly ShortcutKey KeyF7 = new ShortcutKey(0x76, "F7");
        public static readonly ShortcutKey KeyF8 = new ShortcutKey(0x77, "F8");
        public static readonly ShortcutKey KeyF9 = new ShortcutKey(0x78, "F9");
        public static readonly ShortcutKey KeyF10 = new ShortcutKey(0x79, "F10");
        public static readonly ShortcutKey KeyF11 = new ShortcutKey(0x7A, "F11");
        public static readonly ShortcutKey KeyF12 = new ShortcutKey(0x7B, "F12");

        public static readonly List<ShortcutKey> AvailableKeys = new List<ShortcutKey>
        {
            KeyC, KeyX, KeyA, KeyS, KeyD, KeyZ, KeySpace, KeyReturn, Key1, Key2
        };

        public static readonly List<ShortcutKey> AvailableFunctionKeys = new List<ShortcutKey>
        {
            KeyF1, KeyF2, KeyF3, KeyF4, KeyF5, KeyF6,
            KeyF7, KeyF8, KeyF9, KeyF10, KeyF11, KeyF12
        };

        public bool Equals(ShortcutKey other)
        {
            if (other == null) return false;
            return KeyCode == other.KeyCode && Name == other.Name;
        }

        public override bool Equals(object obj)
        {
            return Equals(obj as ShortcutKey);
        }

        public override int GetHashCode()
        {
            return ((int)KeyCode * 397) ^ (Name != null ? Name.GetHashCode() : 0);
        }
    }

    /// <summary>
    /// Persistent configuration model for user-defined global trigger.
    /// </summary>
    public sealed class ShortcutConfiguration : IEquatable<ShortcutConfiguration>
    {
        public bool IsEnabled { get; set; }
        public TriggerMode Mode { get; set; }
        public ShortcutModifiers Modifiers { get; set; }
        public ShortcutKey Key { get; set; }
        public ShortcutKey FunctionKey { get; set; }
        public DoubleTapKey DoubleTapKey { get; set; }
        public string Keyword { get; set; }

        public ShortcutConfiguration()
        {
            IsEnabled = true;
            Mode = TriggerMode.Hotkey;
            Modifiers = ShortcutModifiers.None;
            Key = ShortcutKey.KeySpace;
            FunctionKey = ShortcutKey.KeyF8;
            DoubleTapKey = DoubleTapKey.Control;
            Keyword = "bf";
        }

        public ShortcutConfiguration(
            bool isEnabled,
            TriggerMode mode,
            ShortcutModifiers modifiers,
            ShortcutKey key,
            ShortcutKey functionKey,
            DoubleTapKey doubleTapKey,
            string keyword)
        {
            IsEnabled = isEnabled;
            Mode = mode;
            Modifiers = modifiers;
            Key = key ?? ShortcutKey.KeyC;
            FunctionKey = functionKey ?? ShortcutKey.KeyF8;
            DoubleTapKey = doubleTapKey;
            Keyword = string.IsNullOrWhiteSpace(keyword) ? "bf" : keyword;
        }

        public static ShortcutConfiguration Default()
        {
            return new ShortcutConfiguration();
        }

        public static ShortcutConfiguration DefaultRegion()
        {
            return new ShortcutConfiguration(
                true,
                TriggerMode.Hotkey,
                ShortcutModifiers.Control | ShortcutModifiers.Shift,
                ShortcutKey.KeyX,
                ShortcutKey.KeyF9,
                DoubleTapKey.Shift,
                "bfa"
            );
        }

        public string DisplayString
        {
            get
            {
                switch (Mode)
                {
                    case TriggerMode.Hotkey:
                        return ShortcutModifiersExtensions.ToDisplayString(Modifiers) + (Key != null ? Key.Name : "C");
                    case TriggerMode.FunctionKey:
                        return FunctionKey != null ? FunctionKey.Name : "F8";
                    case TriggerMode.DoubleTap:
                        return DoubleTapKeyExtensions.ToDisplayName(DoubleTapKey);
                    case TriggerMode.Keyword:
                        return string.Format("\"{0}\"", Keyword ?? "bf");
                    default:
                        return "Ctrl+Shift+C";
                }
            }
        }

        public ShortcutConfiguration Clone()
        {
            return new ShortcutConfiguration(
                IsEnabled,
                Mode,
                Modifiers,
                Key != null ? new ShortcutKey(Key.KeyCode, Key.Name) : ShortcutKey.KeyC,
                FunctionKey != null ? new ShortcutKey(FunctionKey.KeyCode, FunctionKey.Name) : ShortcutKey.KeyF8,
                DoubleTapKey,
                Keyword
            );
        }

        public bool Equals(ShortcutConfiguration other)
        {
            if (other == null) return false;
            return IsEnabled == other.IsEnabled &&
                   Mode == other.Mode &&
                   Modifiers == other.Modifiers &&
                   Equals(Key, other.Key) &&
                   Equals(FunctionKey, other.FunctionKey) &&
                   DoubleTapKey == other.DoubleTapKey &&
                   Keyword == other.Keyword;
        }

        public override bool Equals(object obj)
        {
            return Equals(obj as ShortcutConfiguration);
        }

        public override int GetHashCode()
        {
            return DisplayString.GetHashCode();
        }
    }
}
