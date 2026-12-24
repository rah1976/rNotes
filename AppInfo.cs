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
    /// Everything the app touches lives beside the exe: notes\ holds the user's
    /// notes, and the rNotes folder holds everything else - exports\, and under
    /// lib\ the settings file, the WebView2 assemblies, the editor files and the
    /// browser profile. A layout written by an older build is brought into place
    /// once.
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
            get { return Path.Combine(Root, "notes"); }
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
        /// Brings what older builds wrote into the current layout: notes\ beside
        /// the exe (moved back out of rNotes\notes where a build kept them there),
        /// exports\ into rNotes\, the settings file into rNotes\lib\cfg\, the
        /// WebView2 DLLs into rNotes\lib\dlls\ and the browser profile into
        /// rNotes\lib\webview2\. An editor folder from an older build was a cache
        /// unpacked at startup; the editor is shipped as files now, so that folder
        /// is dropped. A moved notes folder also has the settings file's note paths
        /// (the last note and the caret positions) pointed at its new place.
        /// </summary>
        public static void MigrateLegacyLayout()
        {
            EnsureFolder(Root);
            EnsureFolder(DataFolder);

            // Notes live next to the exe. A build that kept them under rNotes\notes
            // is brought out; notes already beside the exe stay where they are.
            string previousNotes = Path.Combine(DataFolder, "notes");
            bool hadPreviousNotes = Directory.Exists(previousNotes);
            MoveFolder(previousNotes, NotesFolder, true);

            // Exports keep their home under rNotes\; older builds left them beside the exe.
            MoveFolder(Path.Combine(Root, "exports"), ExportsFolder, true);

            // The editor ships in rNotes\lib\editor now, not as a startup cache. An
            // older build's marker file in the shipped folder is the one leftover
            // of that cache; the editor files themselves stay, since they are part
            // of the app now.
            RemoveFolder(Path.Combine(Root, "editor"));
            RemoveFolder(Path.Combine(DataFolder, "editor"));
            RemoveFile(Path.Combine(EditorFolder, ".version"));

            // The WebView2 profile is still created at runtime and keeps its place.
            MoveFolder(Path.Combine(Root, "webview2"), WebView2Folder, false);
            MoveFolder(Path.Combine(DataFolder, "webview2"), WebView2Folder, false);

            MoveDlls(Path.Combine(Root), false);
            MoveDlls(Path.Combine(DataFolder, "dlls"), true);

            MoveConfigFile();

            // The two data folders always exist.
            EnsureFolder(NotesFolder);
            EnsureFolder(ExportsFolder);
            EnsureFolder(LibFolder);

            if (hadPreviousNotes)
            {
                RetargetNotePaths(previousNotes, NotesFolder);
            }
        }

        private static void RemoveFolder(string folder)
        {
            try
            {
                if (Directory.Exists(folder))
                {
                    Directory.Delete(folder, true);
                }
            }
            catch (IOException)
            {
            }
            catch (UnauthorizedAccessException)
            {
            }
        }

        private static void RemoveFile(string path)
        {
            try
            {
                if (File.Exists(path))
                {
                    File.Delete(path);
                }
            }
            catch (IOException)
            {
            }
            catch (UnauthorizedAccessException)
            {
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
        /// An old settings file records notes by an absolute path in the folder they
        /// used to live in. Points both the last note and the caret positions at the
        /// same notes in the new folder, so the upgrade keeps reopening where the
        /// user left off with their carets.
        /// </summary>
        private static void RetargetNotePaths(string oldNotesFolder, string newNotesFolder)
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
                    string prefix = null;
                    string value = null;
                    if (line.StartsWith("last=", StringComparison.OrdinalIgnoreCase))
                    {
                        prefix = "last=";
                        value = line.Substring(5).Trim();
                    }
                    else if (line.StartsWith("caret=", StringComparison.OrdinalIgnoreCase))
                    {
                        // caret=<offset>|<note path>
                        int bar = line.IndexOf('|');
                        if (bar > 0 && bar + 1 < line.Length)
                        {
                            prefix = line.Substring(0, bar + 1);
                            value = line.Substring(bar + 1).Trim();
                        }
                    }
                    if (value == null)
                    {
                        continue;
                    }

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

                    string updated = prefix + candidate;
                    if (!string.Equals(lines[i], updated, StringComparison.Ordinal))
                    {
                        lines[i] = updated;
                        changed = true;
                    }
                }

                if (!changed)
                {
                    return;
                }

                string tmp = path + ".tmp";
                File.WriteAllLines(tmp, lines, new UTF8Encoding(false));
                NoteStore.SwapIntoPlace(tmp, path);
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
