using System;
using System.Net;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows;
using CBTAssistant.Diagnostics;
using CBTAssistant.Presentation;

namespace CBTAssistant.App
{
    /// <summary>
    /// Native Windows WPF Application entry point for Be Fool (CBT Assistant).
    /// Supports running in the background via Windows System Tray when the Dashboard closes.
    /// </summary>
    public sealed class CBTAssistantApp : Application
    {
        private const string ShutdownSignalName = @"Local\BeFool_ShutdownOldInstances_Signal";
        private MenuBarController _menuBarController;
        private DashboardWindow _dashboardWindow;
        private EventWaitHandle _shutdownEvent;
        private RegisteredWaitHandle _shutdownWaitRegistration;

        [STAThread]
        public static int Main(string[] args)
        {
            try
            {
                if (!SetProcessDpiAwarenessContext(new IntPtr(-4)))
                {
                    SetProcessDPIAware();
                }
            }
            catch
            {
                try { SetProcessDPIAware(); } catch { }
            }

            // Optimize .NET HTTP stack for low-latency AI provider calls (TLS 1.2 + TLS 1.3 when available)
            try
            {
                ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
                try { ServicePointManager.SecurityProtocol |= (SecurityProtocolType)12288; } catch { }
                ServicePointManager.DefaultConnectionLimit = 16;
                ServicePointManager.Expect100Continue = false;
                ServicePointManager.UseNagleAlgorithm = false;
            }
            catch
            {
            }

            // Signal any older BeFool instances (even across elevation levels) to gracefully unregister hooks & exit,
            // and also attempt direct process termination for same-privilege stale instances.
            try
            {
                EventWaitHandle existingSignal;
                if (EventWaitHandle.TryOpenExisting(ShutdownSignalName, out existingSignal))
                {
                    existingSignal.Set();
                    existingSignal.Dispose();
                    Thread.Sleep(200);
                }
            }
            catch
            {
            }

            try
            {
                int currentPid = System.Diagnostics.Process.GetCurrentProcess().Id;
                System.Diagnostics.Process[] existing = System.Diagnostics.Process.GetProcessesByName("BeFool");
                foreach (System.Diagnostics.Process proc in existing)
                {
                    using (proc)
                    {
                        if (proc.Id != currentPid)
                        {
                            try { proc.Kill(); } catch { }
                        }
                    }
                }
            }
            catch
            {
            }

            CBTAssistantApp app = new CBTAssistantApp();
            app.ShutdownMode = ShutdownMode.OnExplicitShutdown;
            return app.Run();
        }

        protected override void OnStartup(StartupEventArgs e)
        {
            base.OnStartup(e);

            CBTLogger.Shared.Info(CBTLogger.Shared.Lifecycle, "Starting Be Fool (Windows Native WPF)");

            // Register listener so if a newer BeFool instance starts later, this instance exits cleanly
            try
            {
                bool createdNew;
                _shutdownEvent = new EventWaitHandle(false, EventResetMode.ManualReset, ShutdownSignalName, out createdNew);
                _shutdownEvent.Reset();
                _shutdownWaitRegistration = ThreadPool.RegisterWaitForSingleObject(
                    _shutdownEvent,
                    delegate(object state, bool timedOut)
                    {
                        if (!timedOut && Dispatcher != null)
                        {
                            Dispatcher.BeginInvoke(new Action(delegate
                            {
                                AppCoordinator.Shared.QuitApplication();
                            }));
                        }
                    },
                    null,
                    -1,
                    true
                );
            }
            catch
            {
            }

            AppCoordinator coordinator = AppCoordinator.Shared;

            _menuBarController = new MenuBarController(coordinator);
            _menuBarController.Setup();

            _dashboardWindow = new DashboardWindow(coordinator);
            coordinator.RegisterDashboardWindow(_dashboardWindow);
            coordinator.SetupShortcut();

            _dashboardWindow.Show();
        }

        protected override void OnExit(ExitEventArgs e)
        {
            if (_shutdownWaitRegistration != null)
            {
                try { _shutdownWaitRegistration.Unregister(null); } catch { }
                _shutdownWaitRegistration = null;
            }
            if (_shutdownEvent != null)
            {
                try { _shutdownEvent.Dispose(); } catch { }
                _shutdownEvent = null;
            }
            if (_menuBarController != null)
            {
                _menuBarController.Dispose();
                _menuBarController = null;
            }
            AppCoordinator.Shared.ShortcutManager.Unregister();
            base.OnExit(e);
        }

        [DllImport("user32.dll")]
        private static extern bool SetProcessDPIAware();

        [DllImport("user32.dll")]
        private static extern bool SetProcessDpiAwarenessContext(IntPtr value);
    }
}
