using System;
using System.Collections.Generic;

namespace CBTAssistant.Presentation
{
    public enum DashboardTab
    {
        Overview,
        Providers,
        Shortcut,
        CapturePrivacy,
        History,
        Diagnostics
    }

    public static class DashboardTabExtensions
    {
        public static readonly List<DashboardTab> AllCases = new List<DashboardTab>
        {
            DashboardTab.Overview,
            DashboardTab.Providers,
            DashboardTab.Shortcut,
            DashboardTab.CapturePrivacy,
            DashboardTab.History,
            DashboardTab.Diagnostics
        };

        public static string ToDisplayName(DashboardTab tab)
        {
            switch (tab)
            {
                case DashboardTab.Overview:
                    return "Overview";
                case DashboardTab.Providers:
                    return "AI Providers";
                case DashboardTab.Shortcut:
                    return "Shortcut";
                case DashboardTab.CapturePrivacy:
                    return "Capture & Privacy";
                case DashboardTab.History:
                    return "History";
                case DashboardTab.Diagnostics:
                    return "Diagnostics";
                default:
                    return "Overview";
            }
        }
    }
}
