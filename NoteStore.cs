using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

namespace rNotes
{
    internal sealed class NoteItem
    {
        public readonly string Path;
        public readonly string Title;

        public NoteItem(string path)
        {
            Path = path;
            Title = NoteStore.Title(path);
        }

        public override string ToString()
        {
            return Title;
        }
    }

    /// <summary>The notes folder: plain .md files next to the exe.</summary>
    internal sealed class NoteStore
    {
        private static readonly UTF8Encoding Utf8NoBom = new UTF8Encoding(false);
        private static readonly char[] LineBreaks = { '\r', '\n' };

        /// <summary>
        /// Names Windows keeps for devices: a file called CON.md opens the console
        /// whatever extension follows, so these can never be note names.
        /// </summary>
        private static readonly string[] ReservedDeviceNames =
        {
            "CON", "PRN", "AUX", "NUL",
            "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9",
            "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9"
        };

        /// <summary>Windows allows 255 characters in one file name; the notes stop short of it.</summary>
        public const int MaxFileNameLength = 250;
        private const int MaxTitleLength = MaxFileNameLength - 3; // ".md"

        /// <summary>The guide's first line, which is also the name of its file.</summary>
        public const string WelcomeTitle = "Welcome to rNotes";

        public string Folder { get; private set; }

        public NoteStore(string folder)
        {
            Folder = folder;
            Directory.CreateDirectory(folder);
        }

        /// <summary>
        /// The notes folder can vanish under a running app - deleted in Explorer, moved
        /// by a sync tool - and every later call would throw. Recreating it on demand
        /// keeps the app usable and the notes beside the exe, where they belong.
        /// </summary>
        private void EnsureFolder()
        {
            if (!Directory.Exists(Folder))
            {
                Directory.CreateDirectory(Folder);
            }
        }

        public IList<string> Paths()
        {
            EnsureFolder();
            var files = new List<string>(Directory.GetFiles(Folder, "*.md"));
            files.Sort(delegate(string a, string b)
            {
                return string.Compare(Title(a), Title(b), StringComparison.OrdinalIgnoreCase);
            });
            return files;
        }

        public static string Title(string path)
        {
            return Path.GetFileNameWithoutExtension(path);
        }

        /// <summary>
        /// The startup pass over the notes folder: whitespace before each first line
        /// is trimmed, then every file is moved to the name its first line asks for.
        /// The returned map takes the path a note had to the path it now has, so the
        /// last note recorded in the settings still reopens after its file is renamed.
        /// A note that cannot be read or rewritten is skipped and left as it was.
        /// </summary>
        public IDictionary<string, string> NormalizeOnStartup()
        {
            var renames = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            IList<string> paths;
            try
            {
                paths = Paths();
            }
            catch (IOException)
            {
                return renames;
            }
            catch (UnauthorizedAccessException)
            {
                return renames;
            }

            var pending = new List<StartupNote>();
            foreach (string path in paths)
            {
                try
                {
                    string text = Read(path);
                    string trimmed = text.TrimStart();
                    if (!string.Equals(text, trimmed, StringComparison.Ordinal))
                    {
                        Write(path, trimmed);
                        text = trimmed;
                    }

                    string title = TitleFor(text);
                    if (title.Length == 0)
                    {
                        continue;
                    }
                    if (string.Equals(Path.GetFileNameWithoutExtension(path), title, StringComparison.Ordinal))
                    {
                        continue;
                    }
                    pending.Add(new StartupNote(path, text, title));
                }
                catch (IOException)
                {
                }
                catch (UnauthorizedAccessException)
                {
                }
            }

            // Rename the notes whose target name is free first: a note can then take
            // the name another note is leaving, instead of being numbered against a
            // file that is about to move away.
            bool moved = true;
            while (moved && pending.Count > 0)
            {
                moved = false;
                var blocked = new List<StartupNote>();
                foreach (StartupNote note in pending)
                {
                    string target = Path.Combine(Folder, note.Title + ".md");
                    if (File.Exists(target) && !string.Equals(target, note.Path, StringComparison.OrdinalIgnoreCase))
                    {
                        blocked.Add(note);
                        continue;
                    }
                    if (TryRename(note, target, renames))
                    {
                        moved = true;
                    }
                    else
                    {
                        blocked.Add(note);
                    }
                }
                pending = blocked;
            }

            // What is left is a duplicate or a rename cycle. Give each note the first
            // free numbered name, and let its first line carry that number too.
            foreach (StartupNote note in pending)
            {
                try
                {
                    string target = FreePath(note.Title, note.Path);
                    TryRename(note, target, renames);
                }
                catch (IOException)
                {
                }
                catch (UnauthorizedAccessException)
                {
                }
            }

            return renames;
        }

        private sealed class StartupNote
        {
            public readonly string Path;
            public readonly string Text;
            public readonly string Title;

            public StartupNote(string path, string text, string title)
            {
                Path = path;
                Text = text;
                Title = title;
            }
        }

        /// <summary>
        /// Moves one note to the target name. A target that had to take a number gets
        /// a matching first line, so the note keeps naming itself after the move.
        /// </summary>
        private bool TryRename(StartupNote note, string target, IDictionary<string, string> renames)
        {
            string finalTitle = Title(target);
            bool numbered = !string.Equals(finalTitle, note.Title, StringComparison.Ordinal);
            if (!string.Equals(target, note.Path, StringComparison.Ordinal))
            {
                try
                {
                    File.Move(note.Path, target);
                }
                catch (IOException)
                {
                    return false;
                }
                catch (UnauthorizedAccessException)
                {
                    return false;
                }
                renames[note.Path] = target;
            }

            if (numbered)
            {
                try
                {
                    string updated = ReplaceFirstLine(note.Text, FirstLineWithTitle(note.Text, finalTitle));
                    if (!string.Equals(updated, note.Text, StringComparison.Ordinal))
                    {
                        Write(target, updated);
                    }
                }
                catch (IOException)
                {
                }
                catch (UnauthorizedAccessException)
                {
                }
            }
            return true;
        }

        /// <summary>The text before the first line break, trimmed.</summary>
        public static string FirstLine(string text)
        {
            if (text == null)
            {
                return "";
            }
            int end = text.IndexOfAny(LineBreaks);
            return (end < 0 ? text : text.Substring(0, end)).Trim();
        }

        /// <summary>
        /// The first line a note should carry when its file had to take a different
        /// name. A heading mark is kept, so "# Ideas" becomes "# Ideas 2".
        /// </summary>
        public static string FirstLineWithTitle(string text, string title)
        {
            string line = FirstLine(text);
            int hashes = 0;
            while (hashes < line.Length && hashes < 6 && line[hashes] == '#')
            {
                hashes++;
            }
            if (hashes > 0 && hashes < line.Length && (line[hashes] == ' ' || line[hashes] == '\t'))
            {
                return line.Substring(0, hashes + 1) + title;
            }
            return title;
        }

        /// <summary>Replaces the text before the first line break, keeping the break and the body.</summary>
        public static string ReplaceFirstLine(string text, string firstLine)
        {
            if (text == null)
            {
                return firstLine ?? "";
            }
            int end = text.IndexOfAny(LineBreaks);
            if (end < 0)
            {
                return firstLine ?? "";
            }
            return (firstLine ?? "") + text.Substring(end);
        }

        /// <summary>
        /// The file name a note's first line asks for. A leading markdown heading mark
        /// is dropped, so "# Ideas" names the note "Ideas"; characters Windows cannot
        /// use become spaces; and a first line with no letter or digit is ignored
        /// rather than turned into a file called "---.md".
        /// </summary>
        public static string TitleFor(string text)
        {
            string line = FirstLine(text);
            int hashes = 0;
            while (hashes < line.Length && hashes < 6 && line[hashes] == '#')
            {
                hashes++;
            }
            if (hashes > 0 && hashes < line.Length && (line[hashes] == ' ' || line[hashes] == '\t'))
            {
                line = line.Substring(hashes).Trim();
            }

            string title = Sanitize(line);
            foreach (char c in title)
            {
                if (char.IsLetterOrDigit(c))
                {
                    return title;
                }
            }
            return "";
        }

        /// <summary>
        /// Moves the note to the file its first line names and returns the path to use
        /// from then on. The file stays where it is when the first line has no usable
        /// name, when the name already matches, or when the name belongs to another
        /// note and this one already carries the numbered variant.
        /// </summary>
        public string RenameToTitle(string path, string text, out bool numbered)
        {
            numbered = false;
            string title = TitleFor(text);
            if (title.Length == 0)
            {
                return path;
            }
            if (string.Equals(Path.GetFileNameWithoutExtension(path), title, StringComparison.Ordinal))
            {
                return path;
            }

            EnsureFolder();
            string target = FreePath(title, path);
            numbered = !string.Equals(Title(target), title, StringComparison.Ordinal);
            if (string.Equals(target, path, StringComparison.Ordinal))
            {
                // The name another note owns, and this one already carries the number.
                return path;
            }
            // A case-only change ("ideas" -> "Ideas") still counts as a rename.
            File.Move(path, target);
            return target;
        }

        /// <summary>
        /// The first of title.md, title 2.md, ... that no other note uses. The current
        /// file wins, so a note titled "Ideas" that already lives in "Ideas 2.md" keeps
        /// that name instead of chasing an "Ideas.md" that belongs to someone else.
        /// </summary>
        private string FreePath(string title, string currentPath)
        {
            string candidate = title;
            for (int n = 2; n < 1000; n++)
            {
                string path = Path.Combine(Folder, candidate + ".md");
                if (string.Equals(path, currentPath, StringComparison.OrdinalIgnoreCase) || !File.Exists(path))
                {
                    return path;
                }
                candidate = WithSuffix(title, " " + n);
            }
            // Every numbered name is taken as well: fall back to a random suffix,
            // drawing again until that name is free too.
            while (true)
            {
                string path = Path.Combine(Folder, WithSuffix(title, " " + Guid.NewGuid().ToString("N").Substring(0, 8)) + ".md");
                if (string.Equals(path, currentPath, StringComparison.OrdinalIgnoreCase) || !File.Exists(path))
                {
                    return path;
                }
            }
        }

        /// <summary>
        /// Adds a numbered suffix while keeping the whole file name within the
        /// 250-character limit, trimming the title rather than the number.
        /// </summary>
        private static string WithSuffix(string title, string suffix)
        {
            int max = MaxFileNameLength - 3 - suffix.Length;
            if (max < 1)
            {
                max = 1;
            }
            string trimmed = title.Length > max
                ? title.Substring(0, max).TrimEnd(' ', '.')
                : title;
            if (trimmed.Length == 0)
            {
                trimmed = "Untitled";
            }
            return trimmed + suffix;
        }

        public string CreateUnique(string name, string contents)
        {
            EnsureFolder();
            string title = Sanitize(name);
            if (title.Length == 0)
            {
                title = "Untitled";
            }

            string path = Path.Combine(Folder, title + ".md");
            int n = 2;
            while (File.Exists(path))
            {
                path = Path.Combine(Folder, WithSuffix(title, " " + n) + ".md");
                n++;
            }

            // Same temporary-file swap as any other save, so a failure never leaves
            // a half-written new note behind.
            Write(path, contents ?? "");
            return path;
        }

        public string Read(string path)
        {
            return File.ReadAllText(path, Encoding.UTF8);
        }

        /// <summary>
        /// The note named by the settings file, if it is still a note in this folder.
        /// A copied portable folder can carry a <c>last=</c> path that points into the
        /// old folder; opening that would edit a note outside the notes folder, so a
        /// path of any other folder, or a file that is gone, is ignored.
        /// </summary>
        public string ResolveLast(string last)
        {
            if (string.IsNullOrEmpty(last))
            {
                return null;
            }
            try
            {
                string full = Path.IsPathRooted(last)
                    ? Path.GetFullPath(last)
                    : Path.GetFullPath(Path.Combine(Folder, last));
                string folder = Path.GetFullPath(Folder).TrimEnd(Path.DirectorySeparatorChar);
                string parent = Path.GetDirectoryName(full);
                if (parent == null || !string.Equals(parent.TrimEnd(Path.DirectorySeparatorChar), folder, StringComparison.OrdinalIgnoreCase))
                {
                    return null;
                }
                if (!string.Equals(Path.GetExtension(full), ".md", StringComparison.OrdinalIgnoreCase) || !File.Exists(full))
                {
                    return null;
                }
                return full;
            }
            catch (ArgumentException)
            {
                return null;
            }
            catch (IOException)
            {
                return null;
            }
            catch (UnauthorizedAccessException)
            {
                return null;
            }
        }

        /// <summary>
        /// Writes through a temporary file and swaps it in, so a crash or power cut
        /// during a save leaves the old note intact instead of a half-written one.
        /// </summary>
        public void Write(string path, string text)
        {
            EnsureFolder();
            string tmp = path + ".tmp";
            try
            {
                File.WriteAllText(tmp, text ?? "", Utf8NoBom);
                SwapIntoPlace(tmp, path);
            }
            catch
            {
                TryDelete(tmp);
                throw;
            }
        }

        /// <summary>
        /// Moves a fully written temporary file onto its target. File.Replace keeps
        /// the old file if anything fails; where replace is unavailable (FAT/exFAT,
        /// some network shares) the old file is renamed to .bak until the new one is
        /// in place, so a failure leaves the previous content recoverable instead of
        /// deleting both copies.
        /// </summary>
        public static void SwapIntoPlace(string tmp, string path)
        {
            if (File.Exists(path))
            {
                try
                {
                    // Replacing keeps the old file if anything fails here.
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

                string backup = path + ".bak";
                File.Move(path, backup);
                try
                {
                    File.Move(tmp, path);
                }
                catch
                {
                    if (!File.Exists(path))
                    {
                        try
                        {
                            File.Move(backup, path);
                        }
                        catch (IOException)
                        {
                        }
                        catch (UnauthorizedAccessException)
                        {
                        }
                    }
                    throw;
                }
                TryDelete(backup);
                return;
            }
            File.Move(tmp, path);
        }

        private static void TryDelete(string path)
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

        public void Delete(string path)
        {
            if (!Directory.Exists(Folder))
            {
                return;
            }
            // A read-only note would make File.Delete throw; clearing the flag is part of deleting it.
            if (IsReadOnly(path))
            {
                SetReadOnly(path, false);
            }
            File.Delete(path);
        }

        public static bool IsReadOnly(string path)
        {
            try
            {
                return (File.GetAttributes(path) & FileAttributes.ReadOnly) == FileAttributes.ReadOnly;
            }
            catch (IOException)
            {
                return false;
            }
            catch (UnauthorizedAccessException)
            {
                return false;
            }
        }

        public static void SetReadOnly(string path, bool readOnly)
        {
            FileAttributes attributes = File.GetAttributes(path);
            attributes = readOnly
                ? attributes | FileAttributes.ReadOnly
                : attributes & ~FileAttributes.ReadOnly;
            File.SetAttributes(path, attributes);
        }

        public static string Sanitize(string name)
        {
            if (name == null)
            {
                return "";
            }

            var sb = new StringBuilder(name.Length);
            var invalid = Path.GetInvalidFileNameChars();
            foreach (char c in name.Trim())
            {
                bool bad = c == '\r' || c == '\n' || c == '\t' || Array.IndexOf(invalid, c) >= 0;
                sb.Append(bad ? ' ' : c);
            }

            string cleaned = sb.ToString().Trim().TrimEnd('.');
            while (cleaned.IndexOf("  ", StringComparison.Ordinal) >= 0)
            {
                cleaned = cleaned.Replace("  ", " ");
            }
            if (cleaned.Length > MaxTitleLength)
            {
                cleaned = cleaned.Substring(0, MaxTitleLength).TrimEnd(' ', '.');
            }
            // A title naming a Windows device gets an underscore in its stem, so
            // CON becomes CON_.md and NUL.txt becomes NUL_.txt.md instead of a
            // write to the console or no file at all.
            if (IsReservedDeviceName(cleaned))
            {
                int dot = cleaned.IndexOf('.');
                cleaned = dot < 0
                    ? cleaned + "_"
                    : cleaned.Substring(0, dot) + "_" + cleaned.Substring(dot);
                if (cleaned.Length > MaxTitleLength)
                {
                    cleaned = cleaned.Substring(0, MaxTitleLength).TrimEnd(' ', '.');
                }
            }
            return cleaned;
        }

        /// <summary>
        /// True when the part of the name before its first dot is a Windows reserved
        /// device name. Windows opens the device for such a file whatever extension
        /// follows, so the name cannot be used for a note.
        /// </summary>
        private static bool IsReservedDeviceName(string name)
        {
            int dot = name.IndexOf('.');
            string stem = (dot < 0 ? name : name.Substring(0, dot)).TrimEnd(' ');
            foreach (string reserved in ReservedDeviceNames)
            {
                if (string.Equals(stem, reserved, StringComparison.OrdinalIgnoreCase))
                {
                    return true;
                }
            }
            return false;
        }

        public static string TitleTemplate(string title)
        {
            string t = title ?? "Untitled";
            return t + "\r\n" + new string('=', Math.Max(3, t.Length)) + "\r\n\r\n";
        }

        /// <summary>
        /// The sample note: every markdown feature the editor colours, each with the
        /// characters needed to write it. Also served by the toolbar's book button.
        /// </summary>
        public static string WelcomeText()
        {
            return
                WelcomeTitle + Environment.NewLine +
                new string('=', WelcomeTitle.Length) + Environment.NewLine +
                "\r\n" +
                "rNotes keeps every note as a plain **Markdown** file in the `notes` folder next to\r\n" +
                "the program. Formatting is just characters, and the editor colours them as you\r\n" +
                "type - the file on disk stays plain text.\r\n" +
                "\r\n" +
                "How to format\r\n" +
                "-------------\r\n" +
                "\r\n" +
                "- **Bold** - put two asterisks around the words\r\n" +
                "- *Italic* - put one asterisk around the word\r\n" +
                "- `Inline code` - wrap it in backticks\r\n" +
                "- [A link](https://daringfireball.net/projects/markdown/) - square brackets for the text, then the address\r\n" +
                "- A bullet - start the line with a dash and a space\r\n" +
                "1. A numbered step - start the line with a number and a dot\r\n" +
                "> A quote - start the line with a greater-than sign\r\n" +
                "\r\n" +
                "Headings\r\n" +
                "--------\r\n" +
                "\r\n" +
                "A row of equals signs under a line makes the note title, and a row of dashes\r\n" +
                "makes a section heading. Hash marks work too - one to six, then a space:\r\n" +
                "\r\n" +
                "# Heading one\r\n" +
                "## Heading two\r\n" +
                "### Heading three\r\n" +
                "\r\n" +
                "Code blocks\r\n" +
                "-----------\r\n" +
                "\r\n" +
                "Fence a block with three backticks and the editor tints it:\r\n" +
                "\r\n" +
                "```\r\n" +
                "dotnet build rNotes.sln -c Release\r\n" +
                "```\r\n" +
                "\r\n" +
                "Getting around\r\n" +
                "--------------\r\n" +
                "\r\n" +
                "- The box above the list filters notes as you type - Enter opens the match, or\r\n" +
                "  creates a new note when nothing matches\r\n" +
                "- The + button starts a note, the bin deletes one, and the book button brings\r\n" +
                "  this guide back if you remove it\r\n" +
                "- The gear button opens the settings window, where you pick the font, size\r\n" +
                "  and autosave delay\r\n" +
                "- Changes save five seconds after you stop typing, and immediately on Ctrl+S\r\n" +
                "- Ctrl+N new note, Ctrl+F find in this note, Ctrl+S save now\r\n" +
                "- Ctrl+wheel over the editor makes the font bigger or smaller\r\n" +
                "- The icons above the editor export this note as HTML or PDF into the exports folder\r\n" +
                "- Exporting asks whether you want light or dark colors\r\n" +
                "- Ctrl+F finds in this note: Enter or F3 next, Shift+Enter previous, Esc clears\r\n" +
                "- Ctrl+R finds and replaces, with an Aa button for Match case; the text stays\r\n" +
                "  when you switch notes, and Esc or the X clears it\r\n" +
                "- Ctrl+Shift+F searches the note list; Enter opens the match or creates a note\r\n" +
                "- The X in a search box clears it; the sidebar X shows every note again\r\n";
        }
    }
}
