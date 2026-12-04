using System;
using System.IO;
using System.IO.Compression;

namespace rNotes
{
    /// <summary>
    /// The Monaco editor ships embedded in the exe as a zip. It is unpacked beside
    /// the exe on first use, so the app stays portable and no installer or network
    /// access is needed. The version marker forces a fresh unpack when the bundled
    /// editor changes; bump <see cref="Version"/> whenever the zip or index page is
    /// replaced.
    /// </summary>
    internal static class MonacoAssets
    {
        public const string Version = "monaco-0.58.0-5";

        private const string ZipResource = "rNotes.monaco.zip";
        private const string HtmlResource = "rNotes.monaco.html";

        // The spell checker rides along with the editor: the engine, the
        // dictionary and the frequency list it ranks suggestions with.
        private static readonly string[] SpellFiles =
        {
            "nspell.js", "spell.js", "en_US.aff", "en_US.dic", "freq.txt", "LICENSE.txt"
        };

        public static string Folder
        {
            get { return AppPaths.EditorFolder; }
        }

        public static bool EnsureExtracted(out string error)
        {
            error = null;
            string folder = Folder;
            string marker = Path.Combine(folder, ".version");
            try
            {
                if (File.Exists(marker) &&
                    string.Equals(File.ReadAllText(marker).Trim(), Version, StringComparison.Ordinal) &&
                    File.Exists(Path.Combine(folder, "index.html")) &&
                    File.Exists(Path.Combine(folder, "spell", "en_US.dic")))
                {
                    return true;
                }
            }
            catch (IOException)
            {
                // An unreadable marker is treated like a missing one.
            }
            catch (UnauthorizedAccessException)
            {
            }

            string temp = folder + ".tmp";
            try
            {
                if (Directory.Exists(temp))
                {
                    Directory.Delete(temp, true);
                }
                Directory.CreateDirectory(temp);

                using (Stream zipStream = typeof(MonacoAssets).Assembly.GetManifestResourceStream(ZipResource))
                {
                    if (zipStream == null)
                    {
                        error = "the bundled editor assets are missing";
                        return false;
                    }
                    using (var archive = new ZipArchive(zipStream, ZipArchiveMode.Read))
                    {
                        string root = Path.GetFullPath(temp);
                        foreach (ZipArchiveEntry entry in archive.Entries)
                        {
                            string relative = entry.FullName.Replace('/', Path.DirectorySeparatorChar);
                            string target = Path.GetFullPath(Path.Combine(root, relative));
                            if (!target.StartsWith(root + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
                            {
                                continue;
                            }
                            if (string.IsNullOrEmpty(entry.Name))
                            {
                                Directory.CreateDirectory(target);
                                continue;
                            }
                            string parent = Path.GetDirectoryName(target);
                            if (!string.IsNullOrEmpty(parent))
                            {
                                Directory.CreateDirectory(parent);
                            }
                            using (Stream source = entry.Open())
                            using (FileStream destination = File.Create(target))
                            {
                                source.CopyTo(destination);
                            }
                        }
                    }
                }

                using (Stream html = typeof(MonacoAssets).Assembly.GetManifestResourceStream(HtmlResource))
                {
                    if (html == null)
                    {
                        error = "the bundled editor page is missing";
                        return false;
                    }
                    using (FileStream destination = File.Create(Path.Combine(temp, "index.html")))
                    {
                        html.CopyTo(destination);
                    }
                }

                string spellFolder = Path.Combine(temp, "spell");
                Directory.CreateDirectory(spellFolder);
                foreach (string name in SpellFiles)
                {
                    using (Stream resource = typeof(MonacoAssets).Assembly
                        .GetManifestResourceStream("rNotes.spell." + name))
                    {
                        if (resource == null)
                        {
                            error = "the bundled spelling files are missing";
                            return false;
                        }
                        using (FileStream destination = File.Create(Path.Combine(spellFolder, name)))
                        {
                            resource.CopyTo(destination);
                        }
                    }
                }

                File.WriteAllText(Path.Combine(temp, ".version"), Version);

                if (Directory.Exists(folder))
                {
                    Directory.Delete(folder, true);
                }
                Directory.Move(temp, folder);
                return true;
            }
            catch (Exception ex)
            {
                error = ex.Message;
                try
                {
                    if (Directory.Exists(temp))
                    {
                        Directory.Delete(temp, true);
                    }
                }
                catch (IOException)
                {
                }
                catch (UnauthorizedAccessException)
                {
                }
                return false;
            }
        }
    }
}
