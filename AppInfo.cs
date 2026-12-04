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
                    return "1.1.0";
                }
                return v.Major + "." + v.Minor + "." + v.Build;
            }
        }
    }

    /// <summary>
    /// Everything the app touches lives beside the exe: the exe and a single rNotes
    /// folder. Inside it, notes\ and exports\ hold the user's files and lib\ holds
    /// everything else (the settings file, the WebView2 assemblies and the editor
    /// caches). A folder written by an older build is moved into place once.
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

        public static string ExportsFolder
        {
            get { return Path.Combine(DataFolder, "exports"); }
        }

        public static string LibFolder
        {
            get { return Path.Combine(DataFolder, "lib"); }
        }

        public static string ConfigFile
        {
            get { return Path.Combine(LibFolder, "cfg", "rnotes.cfg"); }
        }

        /// <summary>Words added from the editor's spelling menu.</summary>
        public static string UserDictionaryFile
        {
            get { return Path.Combine(LibFolder, "cfg", "userdict.txt"); }
        }

        public static string DllsFolder
        {
            get { return Path.Combine(LibFolder, "dlls"); }
        }

        public static string EditorFolder
        {
            get { return Path.Combine(LibFolder, "editor"); }
        }

        public static string WebView2Folder
        {
            get { return Path.Combine(LibFolder, "webview2"); }
        }

        /// <summary>
        /// Moves what older builds wrote beside the exe into the current layout:
        /// notes\ and exports\ into rNotes\, the settings file into rNotes\lib\cfg\,
        /// the WebView2 DLLs into rNotes\lib\dlls\ and the editor caches into
        /// rNotes\lib\. A cache from an older layout is replaced rather than merged;
        /// it is rebuilt on demand.
        /// </summary>
        public static void MigrateLegacyLayout()
        {
            string legacyNotes = Path.Combine(Root, "notes");
            bool hadLegacyNotes = Directory.Exists(legacyNotes);

            EnsureFolder(DataFolder);

            // Notes and exports from an older layout join the two data folders.
            MoveFolder(Path.Combine(Root, "notes"), NotesFolder, true);
            MoveFolder(Path.Combine(Root, "exports"), ExportsFolder, true);

            // The editor caches kept their own folders in the old layouts.
            MoveFolder(Path.Combine(Root, "editor"), EditorFolder, false);
            MoveFolder(Path.Combine(Root, "webview2"), WebView2Folder, false);
            MoveFolder(Path.Combine(DataFolder, "editor"), EditorFolder, false);
            MoveFolder(Path.Combine(DataFolder, "webview2"), WebView2Folder, false);

            MoveDlls(Path.Combine(Root), false);
            MoveDlls(Path.Combine(DataFolder, "dlls"), true);

            MoveConfigFile();

            // The rNotes folder always shows the same three folders.
            EnsureFolder(NotesFolder);
            EnsureFolder(ExportsFolder);
            EnsureFolder(LibFolder);

            if (hadLegacyNotes)
            {
                RetargetLastNote(legacyNotes, NotesFolder);
            }
        }

        private static void EnsureFolder(string folder)
        {
            try
            {
                Directory.CreateDirectory(folder);
            }
            catch (IOException)
            {
            }
            catch (UnauthorizedAccessException)
            {
            }
        }

        private static void MoveFolder(string source, string target, bool merge)
        {
            if (!Directory.Exists(source))
            {
                return;
            }

            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(target));
                if (!Directory.Exists(target))
                {
                    Directory.Move(source, target);
                    return;
                }

                if (!merge)
                {
                    // A cache: the current folder wins and this one is rebuilt.
                    Directory.Delete(source, true);
                    return;
                }

                // Both folders exist: take the files the target does not have,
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

        private static void MoveDlls(string sourceFolder, bool removeWhenEmpty)
        {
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
                    string source = Path.Combine(sourceFolder, name);
                    if (!File.Exists(source))
                    {
                        continue;
                    }

                    Directory.CreateDirectory(DllsFolder);
                    string target = Path.Combine(DllsFolder, name);
                    if (File.Exists(target))
                    {
                        File.Delete(source);
                    }
                    else
                    {
                        File.Move(source, target);
                    }
                }

                if (removeWhenEmpty && Directory.Exists(sourceFolder) &&
                    Directory.GetFileSystemEntries(sourceFolder).Length == 0)
                {
                    Directory.Delete(sourceFolder, false);
                }
            }
            catch (IOException)
            {
            }
            catch (UnauthorizedAccessException)
            {
            }
        }

        private static void MoveConfigFile()
        {
            string source = Path.Combine(Root, "rnotes.cfg");
            if (!File.Exists(source))
            {
                return;
            }

            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(ConfigFile));
                if (File.Exists(ConfigFile))
                {
                    // The new location already holds this build's settings.
                    File.Delete(source);
                }
                else
                {
                    File.Move(source, ConfigFile);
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
