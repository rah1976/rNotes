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

        public string Folder { get; private set; }

        public NoteStore(string folder)
        {
            Folder = folder;
            Directory.CreateDirectory(folder);
        }

        public IList<string> Paths()
        {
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

        public string CreateUnique(string name, string contents)
        {
            string title = Sanitize(name);
            if (title.Length == 0)
            {
                title = "Untitled";
            }

            string path = Path.Combine(Folder, title + ".md");
            int n = 2;
            while (File.Exists(path))
            {
                path = Path.Combine(Folder, title + " " + n + ".md");
                n++;
            }

            File.WriteAllText(path, contents ?? "", Utf8NoBom);
            return path;
        }

        public string Read(string path)
        {
            return File.ReadAllText(path, Encoding.UTF8);
        }

        public void Write(string path, string text)
        {
            File.WriteAllText(path, text ?? "", Utf8NoBom);
        }

        public void Delete(string path)
        {
            File.Delete(path);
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
            if (cleaned.Length > 70)
            {
                cleaned = cleaned.Substring(0, 70).Trim();
            }
            return cleaned;
        }

        public static string TitleTemplate(string title)
        {
            string t = title ?? "Untitled";
            return t + "\r\n" + new string('=', Math.Max(3, t.Length)) + "\r\n\r\n";
        }
    }
}
