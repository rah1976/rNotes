using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

namespace rNotes
{
    /// <summary>
    /// The words the user added to the spelling dictionary from the editor's
    /// right-click menu. They live beside the settings file in rNotes\lib\cfg,
    /// so the dictionary travels with the portable folder.
    /// </summary>
    internal static class UserDictionary
    {
        public const int MaxWordLength = 64;

        private static readonly object Gate = new object();
        private static readonly UTF8Encoding Utf8NoBom = new UTF8Encoding(false);

        public static string FilePath
        {
            get { return AppPaths.UserDictionaryFile; }
        }

        public static IList<string> Load()
        {
            var words = new List<string>();
            var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            try
            {
                if (!File.Exists(FilePath))
                {
                    return words;
                }
                foreach (string raw in File.ReadAllLines(FilePath))
                {
                    string word = raw.Trim();
                    if (word.Length == 0 || word[0] == '#' || !IsUsable(word) || !seen.Add(word))
                    {
                        continue;
                    }
                    words.Add(word);
                }
            }
            catch (IOException)
            {
            }
            catch (UnauthorizedAccessException)
            {
            }
            return words;
        }

        /// <summary>Adds one word; false when the file cannot be written.</summary>
        public static bool Add(string word)
        {
            word = (word ?? "").Trim().ToLowerInvariant();
            if (!IsUsable(word))
            {
                return false;
            }

            lock (Gate)
            {
                try
                {
                    foreach (string existing in Load())
                    {
                        if (string.Equals(existing, word, StringComparison.OrdinalIgnoreCase))
                        {
                            return true;
                        }
                    }
                    Directory.CreateDirectory(Path.GetDirectoryName(FilePath));
                    File.AppendAllText(FilePath, word + Environment.NewLine, Utf8NoBom);
                    return true;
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
        }

        private static bool IsUsable(string word)
        {
            if (word.Length == 0 || word.Length > MaxWordLength)
            {
                return false;
            }
            foreach (char c in word)
            {
                if (char.IsWhiteSpace(c) || char.IsControl(c) ||
                    c == '/' || c == '\\' || c == '=' || c == '#')
                {
                    return false;
                }
            }
            return true;
        }
    }
}
