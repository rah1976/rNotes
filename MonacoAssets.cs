using System;
using System.IO;

namespace rNotes
{
    /// <summary>
    /// The Monaco editor ships beside the exe as plain files in rNotes\lib\editor;
    /// the build unpacks them there from assets\monaco.zip and the page, so the app
    /// only has to check they are present before it starts. Nothing is embedded in
    /// the exe and nothing is unpacked at runtime.
    /// </summary>
    internal static class MonacoAssets
    {
        public static string Folder
        {
            get { return AppPaths.EditorFolder; }
        }

        /// <summary>
        /// The files the page needs before the editor can load. A portable folder
        /// that lost them cannot show the editor, so Program reports the missing
        /// file before the window is built.
        /// </summary>
        private static readonly string[] Required =
        {
            "index.html",
            Path.Combine("vs", "loader.js"),
            Path.Combine("vs", "editor", "editor.main.js"),
            Path.Combine("vs", "editor", "editor.main.css"),
            Path.Combine("vs", "base", "worker", "workerMain.js")
        };

        public static bool EnsureInstalled(out string error)
        {
            error = null;
            string folder = Folder;
            foreach (string relative in Required)
            {
                string path = Path.Combine(folder, relative);
                if (!File.Exists(path))
                {
                    error = "the editor file " + relative + " is missing from " + folder + ".";
                    return false;
                }
            }
            return true;
        }
    }
}
