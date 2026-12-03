using System;
using System.IO;
using System.Text;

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

    /// <summary>
    /// Everything the app touches lives beside the exe: the exe, rnotes.cfg, and a
    /// single rNotes folder holding the notes, exports, WebView2 assemblies and the
    /// editor caches. A folder written by an older build is moved into it once.
    /// </summary>
    internal static class AppPaths
    {
        public static string Root
        {
            get { return AppDomain.CurrentDomain.BaseDirectory.TrimEnd(Path.DirectorySeparatorChar); }
        }

        public static string DataFolder
        {
            get { return Path.Combine(Root, "rNotes"); }
        }

        public static string NotesFolder
        {
            get { return Path.Combine(DataFolder, "notes"); }
        }

        public static string ConfigFile
        {
            get { return Path.Combine(Root, "rnotes.cfg"); }
        }

        public static string ExportsFolder
        {
            get { return Path.Combine(DataFolder, "exports"); }
        }

        public static string DllsFolder
        {
            get { return Path.Combine(DataFolder, "dlls"); }
        }

        public static string EditorFolder
        {
            get { return Path.Combine(DataFolder, "editor"); }
        }

        public static string WebView2Folder
        {
            get { return Path.Combine(DataFolder, "webview2"); }
        }

        /// <summary>
        /// Moves the folders older builds kept beside the exe (notes\, exports\,
        /// editor\, webview2\ and the WebView2 DLLs) into rNotes\, so an upgraded
        /// portable folder shows one folder and keeps its notes. The editor caches
        /// are disposable and are not carried over; a half-moved browser profile
        /// costs more than the re-unpack it avoids.
        /// </summary>
        public static void MigrateLegacyLayout()
        {
            string legacyNotes = Path.Combine(Root, "notes");
            bool hadLegacyNotes = Directory.Exists(legacyNotes);

            try
            {
                Directory.CreateDirectory(DataFolder);
            }
            catch (IOException)
            {
            }
            catch (UnauthorizedAccessException)
            {
            }

            MoveLegacyFolder("notes", true);
            MoveLegacyFolder("exports", true);
            MoveLegacyFolder("editor", false);
            MoveLegacyFolder("webview2", false);
            MoveLegacyDlls();

            if (hadLegacyNotes)
            {
                RetargetLastNote(legacyNotes, NotesFolder);
            }
        }

        private static void MoveLegacyFolder(string name, bool keepContents)
        {
            string source = Path.Combine(Root, name);
            if (!Directory.Exists(source))
            {
                return;
            }

            string target = Path.Combine(DataFolder, name);
            try
            {
                if (!keepContents)
                {
                    // editor\ and webview2\ are rebuilt on demand.
                    Directory.Delete(source, true);
                    return;
                }

                if (!Directory.Exists(target))
                {
                    Directory.Move(source, target);
                    return;
                }

                // Both folders exist: take the files the new folder does not have,
                // and leave anything that collides in place.
                foreach (string file in Directory.GetFiles(source))
                {
                    string destination = Path.Combine(target, Path.GetFileName(file));
                    if (!File.Exists(destination))
                    {
                        File.Move(file, destination);
                    }
                }
                if (Directory.GetFiles(source).Length == 0 && Directory.GetDirectories(source).Length == 0)
                {
                    Directory.Delete(source, false);
                }
            }
            catch (IOException)
            {
            }
            catch (UnauthorizedAccessException)
            {
            }
        }

        private static void MoveLegacyDlls()
        {
            if (!Directory.Exists(DllsFolder))
            {
                return;
            }

            string[] files =
            {
                "Microsoft.Web.WebView2.Core.dll",
                "Microsoft.Web.WebView2.WinForms.dll",
                "WebView2Loader.dll"
            };
            try
            {
                foreach (string name in files)
                {
                    string source = Path.Combine(Root, name);
                    string target = Path.Combine(DllsFolder, name);
                    if (File.Exists(source) && !File.Exists(target))
                    {
                        File.Move(source, target);
                    }
                }
            }
            catch (IOException)
            {
            }
            catch (UnauthorizedAccessException)
            {
            }
        }

        /// <summary>
        /// An old settings file records the open note by its old absolute path.
        /// Point it at the same note in rNotes\notes, so the upgrade keeps
        /// reopening where the user left off.
        /// </summary>
        private static void RetargetLastNote(string oldNotesFolder, string newNotesFolder)
        {
            string path = ConfigFile;
            if (!File.Exists(path))
            {
                return;
            }

            try
            {
                string oldFolder = oldNotesFolder.TrimEnd(Path.DirectorySeparatorChar);
                string[] lines = File.ReadAllLines(path);
                bool changed = false;
                for (int i = 0; i < lines.Length; i++)
                {
                    string line = lines[i].Trim();
                    if (!line.StartsWith("last=", StringComparison.OrdinalIgnoreCase))
                    {
                        continue;
                    }

                    string value = line.Substring(5).Trim();
                    string parent;
                    string name;
                    try
                    {
                        parent = Path.GetDirectoryName(Path.GetFullPath(value));
                        name = Path.GetFileName(value);
                    }
                    catch (ArgumentException)
                    {
                        continue;
                    }

                    if (parent == null || !string.Equals(
                            parent.TrimEnd(Path.DirectorySeparatorChar), oldFolder, StringComparison.OrdinalIgnoreCase))
                    {
                        continue;
                    }

                    string candidate = Path.Combine(newNotesFolder, name);
                    if (!File.Exists(candidate))
                    {
                        continue;
                    }

                    lines[i] = "last=" + candidate;
                    changed = true;
                }

                if (!changed)
                {
                    return;
                }

                string tmp = path + ".tmp";
                File.WriteAllLines(tmp, lines, new UTF8Encoding(false));
                if (File.Exists(path))
                {
                    try
                    {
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
    }
}
