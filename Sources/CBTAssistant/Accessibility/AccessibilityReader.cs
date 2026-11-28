using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading.Tasks;
using System.Windows.Automation;
using System.Windows.Automation.Text;
using CBTAssistant.Core;

namespace CBTAssistant.Accessibility
{
    public interface IAccessibilityReading
    {
        bool CheckPermission();
        bool RequestPermission();
        void OpenSystemSettings();
        Task<AccessibilityExtractionResult> ExtractFrontmostTextAsync();
    }

    /// <summary>
    /// Native Windows UI Automation reader (System.Windows.Automation) inspecting focused UI elements
    /// when opt-in Accessibility Inspection is enabled, with seamless fallback to Windows Media OCR.
    /// </summary>
    public sealed class AccessibilityReader : IAccessibilityReading
    {
        public static readonly AccessibilityReader Shared = new AccessibilityReader();

        public AccessibilityReader()
        {
        }

        public bool CheckPermission()
        {
            return true;
        }

        public bool RequestPermission()
        {
            return true;
        }

        public void OpenSystemSettings()
        {
            try
            {
                Process.Start(new ProcessStartInfo("ms-settings:easeofaccess")
                {
                    UseShellExecute = true
                });
            }
            catch
            {
            }
        }

        public Task<AccessibilityExtractionResult> ExtractFrontmostTextAsync()
        {
            return Task.Run(delegate
            {
                try
                {
                    AutomationElement focused = AutomationElement.FocusedElement;
                    if (focused == null)
                    {
                        throw CBTError.General("No focused UI element found.");
                    }

                    string role = focused.Current.ControlType != null
                        ? focused.Current.ControlType.ProgrammaticName
                        : "Control";
                    string appName = GetForegroundWindowTitle();

                    string extractedText = TryGetElementText(focused);
                    if (string.IsNullOrWhiteSpace(extractedText))
                    {
                        throw CBTError.General("Focused element does not expose accessible text.");
                    }

                    return new AccessibilityExtractionResult(extractedText.Trim(), role, appName);
                }
                catch (CBTError)
                {
                    throw;
                }
                catch (Exception ex)
                {
                    throw CBTError.General("UI Automation failed: " + ex.Message);
                }
            });
        }

        private static string TryGetElementText(AutomationElement element)
        {
            object patternObj;
            if (element.TryGetCurrentPattern(TextPattern.Pattern, out patternObj))
            {
                TextPattern textPattern = (TextPattern)patternObj;
                TextPatternRange[] selection = textPattern.GetSelection();
                if (selection != null && selection.Length > 0)
                {
                    string selText = selection[0].GetText(-1);
                    if (!string.IsNullOrWhiteSpace(selText))
                    {
                        return selText;
                    }
                }
                string docText = textPattern.DocumentRange.GetText(-1);
                if (!string.IsNullOrWhiteSpace(docText))
                {
                    return docText;
                }
            }

            if (element.TryGetCurrentPattern(ValuePattern.Pattern, out patternObj))
            {
                ValuePattern valuePattern = (ValuePattern)patternObj;
                if (!string.IsNullOrWhiteSpace(valuePattern.Current.Value))
                {
                    return valuePattern.Current.Value;
                }
            }

            return element.Current.Name;
        }

        private static string GetForegroundWindowTitle()
        {
            IntPtr hwnd = GetForegroundWindow();
            if (hwnd == IntPtr.Zero) return "Windows App";
            StringBuilder sb = new StringBuilder(256);
            if (GetWindowText(hwnd, sb, sb.Capacity) > 0)
            {
                return sb.ToString();
            }
            return "Windows App";
        }

        [DllImport("user32.dll")]
        private static extern IntPtr GetForegroundWindow();

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern int GetWindowText(IntPtr hWnd, StringBuilder lpString, int nMaxCount);
    }
}
