using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;

namespace rNotes
{
    /// <summary>Which surface edits the open note.</summary>
    internal enum EditorMode
    {
        BuiltIn,
        Monaco
    }

    /// <summary>Small key=value settings file kept in rNotes\lib\cfg.</summary>
    internal sealed class AppSettings
    {
        public int WindowWidth = 940;
        public int WindowHeight = 720;
        public int Left = int.MinValue;
        public int Top = int.MinValue;
        public bool Maximized;
        public int SidebarWidth = 190;
        public EditorMode Editor = EditorMode.BuiltIn;
        public bool MonacoLineNumbers = true;
        public string FontName = "Segoe UI";
        public float FontSize = 11.5f;
        public string LastNote = "";

        public static AppSettings Load()
        {
            var s = new AppSettings();
            string path = AppPaths.ConfigFile;
            if (!File.Exists(path))
            {
                return s;
            }

            try
            {
                foreach (string raw in File.ReadAllLines(path))
                {
                    string line = raw.Trim();
                    if (line.Length == 0 || line[0] == '#' || line[0] == ';')
                    {
                        continue;
                    }
                    int eq = line.IndexOf('=');
                    if (eq <= 0)
                    {
                        continue;
                    }
                    string key = line.Substring(0, eq).Trim().ToLowerInvariant();
                    string value = line.Substring(eq + 1).Trim();
                    switch (key)
                    {
                        case "width": s.WindowWidth = ParseInt(value, s.WindowWidth); break;
                        case "height": s.WindowHeight = ParseInt(value, s.WindowHeight); break;
                        case "left": s.Left = ParseInt(value, s.Left); break;
                        case "top": s.Top = ParseInt(value, s.Top); break;
                        case "maximized": s.Maximized = value == "1" || string.Equals(value, "true", StringComparison.OrdinalIgnoreCase); break;
                        case "sidebar": s.SidebarWidth = ParseInt(value, s.SidebarWidth); break;
                        case "editor": s.Editor = string.Equals(value, "monaco", StringComparison.OrdinalIgnoreCase) ? EditorMode.Monaco : EditorMode.BuiltIn; break;
                        case "linenumbers": s.MonacoLineNumbers = value == "1" || string.Equals(value, "true", StringComparison.OrdinalIgnoreCase); break;
                        case "font": if (value.Length > 0) s.FontName = value; break;
                        case "size": s.FontSize = ParseFloat(value, s.FontSize); break;
                        case "last": s.LastNote = value; break;
                    }
                }
            }
            catch (IOException)
            {
                // A broken or locked settings file must never stop the app from starting.
            }
            catch (UnauthorizedAccessException)
            {
            }

            if (s.WindowWidth < 680) s.WindowWidth = 680;
            if (s.WindowHeight < 440) s.WindowHeight = 440;
            if (s.SidebarWidth < 140) s.SidebarWidth = 140;
            if (s.FontSize < 6f || s.FontSize > 72f) s.FontSize = 11.5f;
            return s;
        }

        public void Save()
        {
            string path = AppPaths.ConfigFile;
            try
            {
                // The settings file lives in rNotes\lib\cfg, which may not exist
                // yet on a fresh or repaired portable folder.
                Directory.CreateDirectory(Path.GetDirectoryName(path));
                var lines = new List<string>
                {
                    "# rNotes settings - safe to delete, the app recreates it",
                    "width=" + WindowWidth.ToString(CultureInfo.InvariantCulture),
                    "height=" + WindowHeight.ToString(CultureInfo.InvariantCulture),
                    "left=" + Left.ToString(CultureInfo.InvariantCulture),
                    "top=" + Top.ToString(CultureInfo.InvariantCulture),
                    "maximized=" + (Maximized ? "1" : "0"),
                    "sidebar=" + SidebarWidth.ToString(CultureInfo.InvariantCulture),
                    "editor=" + (Editor == EditorMode.Monaco ? "monaco" : "builtin"),
                    "linenumbers=" + (MonacoLineNumbers ? "1" : "0"),
                    "font=" + FontName,
                    "size=" + FontSize.ToString("0.##", CultureInfo.InvariantCulture),
                    "last=" + LastNote
                };
                string tmp = path + ".tmp";
                File.WriteAllLines(tmp, lines, new UTF8Encoding(false));
                if (File.Exists(path))
                {
                    try
                    {
                        // Replacing keeps the old settings if anything fails here.
                        File.Replace(tmp, path, null);
                        return;
                    }
                    catch (IOException)
                    {
                        // FAT/exFAT and some network shares cannot replace in place.
                    }
                    catch (PlatformNotSupportedException)
                    {
                    }
                    File.Delete(path);
                }
                File.Move(tmp, path);
            }
            catch (IOException)
            {
            }
            catch (UnauthorizedAccessException)
            {
            }
        }

        private static int ParseInt(string value, int fallback)
        {
            int n;
            return int.TryParse(value, NumberStyles.Integer, CultureInfo.InvariantCulture, out n) ? n : fallback;
        }

        private static float ParseFloat(string value, float fallback)
        {
            float f;
            return float.TryParse(value, NumberStyles.Float, CultureInfo.InvariantCulture, out f) ? f : fallback;
        }
    }
}
