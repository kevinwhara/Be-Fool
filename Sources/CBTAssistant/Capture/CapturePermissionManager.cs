using System;
using System.Diagnostics;
using CBTAssistant.Core;

namespace CBTAssistant.Capture
{
    public interface ICapturePermissionManaging
    {
        CapturePermissionStatus CheckPermission();
        bool RequestPermission();
        void OpenSystemSettings();
    }

    /// <summary>
    /// Manages screen capture authorization checks on Windows.
    /// Desktop apps on Windows have Graphics/GDI+ access within an interactive user session.
    /// </summary>
    public sealed class CapturePermissionManager : ICapturePermissionManaging
    {
        public static readonly CapturePermissionManager Shared = new CapturePermissionManager();

        public CapturePermissionManager()
        {
        }

        public CapturePermissionStatus CheckPermission()
        {
            return Environment.UserInteractive
                ? CapturePermissionStatus.Authorized
                : CapturePermissionStatus.Denied;
        }

        public bool RequestPermission()
        {
            return CheckPermission() == CapturePermissionStatus.Authorized;
        }

        public void OpenSystemSettings()
        {
            try
            {
                Process.Start(new ProcessStartInfo("ms-settings:privacy-GraphicsCaptureProgrammatic")
                {
                    UseShellExecute = true
                });
            }
            catch
            {
            }
        }
    }
}
