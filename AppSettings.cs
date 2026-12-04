using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;

namespace rNotes
{
    /// <summary>Small key=value settings file kept in rNotes\lib\cfg.</summary>
    internal sealed class AppSettings
    {
        public int WindowWidth = 940;
        public int WindowHeight = 720;
        public int Left = int.MinValue;
        public int Top = int.MinValue;
        public bool Maximized;
        public int SidebarWidth = 190;
        public bool MonacoLineNumbers = true;
        public bool SpellCheck = true;
        public string FontName = "Segoe UI";
        public float FontSize = 11.5f;
        public string LastNote = "";

        /// <summary>
        /// Where the caret sat in each note, keyed by the note's full path. The map
        /// survives restarts and follows a note when its first line renames the file.
        /// </summary>
        public readonly Dictionary<string, int> Carets =
            new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);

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
                        case "linenumbers": s.MonacoLineNumbers = value == "1" || string.Equals(value, "true", StringComparison.OrdinalIgnoreCase); break;
                        case "spell": s.SpellCheck = value == "1" || string.Equals(value, "true", StringComparison.OrdinalIgnoreCase); break;
                        case "font": if (value.Length > 0) s.FontName = value; break;
                        case "size": s.FontSize = ParseFloat(value, s.FontSize); break;
                        case "last": s.LastNote = value; break;
                        case "caret": s.LoadCaret(value); break;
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
                    "linenumbers=" + (MonacoLineNumbers ? "1" : "0"),
                    "spell=" + (SpellCheck ? "1" : "0"),
                    "font=" + FontName,
                    "size=" + FontSize.ToString("0.##", CultureInfo.InvariantCulture),
                    "last=" + LastNote
                };
                var sorted = new List<string>(Carets.Keys);
                sorted.Sort(StringComparer.OrdinalIgnoreCase);
                foreach (string note in sorted)
                {
                    lines.Add("caret=" + Carets[note].ToString(CultureInfo.InvariantCulture) + "|" + note);
                }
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

        /// <summary>The recorded caret for a note, or 0 when the note is new.</summary>
        public int CaretFor(string path)
        {
            int caret;
            return !string.IsNullOrEmpty(path) && Carets.TryGetValue(path, out caret) ? caret : 0;
        }

        public void RememberCaret(string path, int caret)
        {
            if (string.IsNullOrEmpty(path))
            {
                return;
            }
            Carets[path] = caret < 0 ? 0 : caret;
        }

        public void ForgetCaret(string path)
        {
            if (!string.IsNullOrEmpty(path))
            {
                Carets.Remove(path);
            }
        }

        /// <summary>A save can rename the note under the caret; keep the entry with it.</summary>
        public void MoveCaret(string oldPath, string newPath)
        {
            if (string.IsNullOrEmpty(oldPath) || string.IsNullOrEmpty(newPath) ||
                string.Equals(oldPath, newPath, StringComparison.OrdinalIgnoreCase))
            {
                return;
            }
            int caret;
            if (Carets.TryGetValue(oldPath, out caret))
            {
                Carets.Remove(oldPath);
                Carets[newPath] = caret;
            }
        }

        /// <summary>
        /// The startup scan can rename notes; follow those moves and drop entries
        /// whose note is gone, so the settings file does not grow for every deletion.
        /// </summary>
        public void RemapCarets(IDictionary<string, string> renames)
        {
            foreach (KeyValuePair<string, string> rename in renames)
            {
                MoveCaret(rename.Key, rename.Value);
            }
        }

        public void PruneCarets(IEnumerable<string> paths)
        {
            var existing = new HashSet<string>(paths ?? new string[0], StringComparer.OrdinalIgnoreCase);
            var stale = new List<string>();
            foreach (string note in Carets.Keys)
            {
                if (!existing.Contains(note))
                {
                    stale.Add(note);
                }
            }
            foreach (string note in stale)
            {
                Carets.Remove(note);
            }
        }

        private void LoadCaret(string value)
        {
            int bar = value.IndexOf('|');
            if (bar <= 0 || bar + 1 >= value.Length)
            {
                return;
            }
            int caret;
            if (!int.TryParse(value.Substring(0, bar), NumberStyles.Integer, CultureInfo.InvariantCulture, out caret))
            {
                return;
            }
            string note = value.Substring(bar + 1).Trim();
            if (note.Length > 0)
            {
                Carets[note] = caret < 0 ? 0 : caret;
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
