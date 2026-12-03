using System;
using System.IO;

namespace rNotes
{
    internal static class AppInfo
    {
        public static string ShortVersion
        {
            get
            {
                Version v = typeof(AppInfo).Assembly.GetName().Version;
                if (v == null || v.Build < 0)
                {
                    return "0.1.0";
                }
                return v.Major + "." + v.Minor + "." + v.Build;
            }
        }
    }

    /// <summary>Everything the app touches lives beside the exe, so the app stays portable.</summary>
    internal static class AppPaths
    {
        public static string Root
        {
            get { return AppDomain.CurrentDomain.BaseDirectory.TrimEnd(Path.DirectorySeparatorChar); }
        }

        public static string NotesFolder
        {
            get { return Path.Combine(Root, "notes"); }
        }

        public static string ConfigFile
        {
            get { return Path.Combine(Root, "rnotes.cfg"); }
        }

        public static string ExportsFolder
        {
            get { return Path.Combine(Root, "exports"); }
        }
    }
}
