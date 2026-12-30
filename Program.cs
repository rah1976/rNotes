using System;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

namespace rNotes
{
    internal static class Program
    {
        /// <summary>
        /// Why the last WebView2 file in libs\dlls failed to load, if one did:
        /// a damaged file, a blocked download or the wrong architecture.
        /// </summary>
        private static string _loadError;

        [STAThread]
        private static void Main()
        {
            // Older builds kept notes\ (and the WebView2 DLLs) beside the exe or in
            // rNotes\; bring them into the current layout before anything reads a path.
            AppPaths.MigrateLegacyLayout();
            AppDomain.CurrentDomain.AssemblyResolve += ResolveFromDlls;

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            // Monaco is the only editor. Its page and zip are embedded in the exe,
            // but the WebView2 assemblies and native loader are plain files in
            // libs\dlls beside it. Check they are there, and that the runtime
            // is installed, before the window is built, so a folder that lost them
            // is reported once, up front, rather than after the user has typed into
            // a note.
            string assetError;
            if (!WebView2Assets.EnsureInstalled(out assetError))
            {
                MessageBox.Show(
                    "rNotes could not find its WebView2 files." + Environment.NewLine + Environment.NewLine
                    + assetError + Environment.NewLine + Environment.NewLine
                    + "Keep the libs folder (its dlls folder holds the WebView2 files) beside rNotes.exe, then start rNotes again.",
                    "rNotes", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return;
            }

            try
            {
                WebView2Assets.ConfigureLoader();
                string runtimeError;
                if (!WebView2Assets.EnsureRuntime(out runtimeError))
                {
                    if (ShowLoadFailure())
                    {
                        return;
                    }
                    MessageBox.Show(
                        "rNotes needs the Microsoft Edge WebView2 Runtime." + Environment.NewLine + Environment.NewLine
                        + runtimeError + Environment.NewLine + Environment.NewLine
                        + "Install the Evergreen WebView2 Runtime from Microsoft, then start rNotes again.",
                        "rNotes", MessageBoxButtons.OK, MessageBoxIcon.Error);
                    return;
                }
            }
            catch (Exception)
            {
                // A file in libs\dlls that exists but cannot be loaded fails here:
                // report the recorded reason instead of a bare missing assembly.
                if (ShowLoadFailure())
                {
                    return;
                }
                throw;
            }

            // The Monaco page and its files ship in libs\editor as plain files,
            // laid out by the build. A folder that lost them is reported once, up
            // front, like the WebView2 files.
            string editorError;
            if (!MonacoAssets.EnsureInstalled(out editorError))
            {
                MessageBox.Show(
                    "rNotes could not find its editor files." + Environment.NewLine + Environment.NewLine
                    + editorError + Environment.NewLine + Environment.NewLine
                    + "Keep the libs folder (its editor folder holds the editor) beside rNotes.exe, then start rNotes again.",
                    "rNotes", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return;
            }

            MainForm form;
            try
            {
                form = new MainForm();
            }
            catch (Exception)
            {
                if (ShowLoadFailure())
                {
                    return;
                }
                throw;
            }
            Application.Run(form);
        }

        /// <summary>
        /// The WebView2 assemblies live in libs\dlls beside the exe, so they
        /// are resolved from there instead of from the exe's own folder.
        /// </summary>
        private static Assembly ResolveFromDlls(object sender, ResolveEventArgs args)
        {
            string path = null;
            try
            {
                string name = args != null ? new AssemblyName(args.Name).Name : "";
                path = Path.Combine(AppPaths.DllsFolder, name + ".dll");
                if (File.Exists(path))
                {
                    return Assembly.LoadFrom(path);
                }
            }
            catch (Exception ex)
            {
                // Remember the failing file and why, so the startup check can name
                // it instead of letting .NET throw a generic missing assembly later.
                _loadError = (path ?? (args != null ? args.Name : "")) + ": " + ex.Message;
            }
            return null;
        }

        /// <summary>
        /// Reports a WebView2 file that exists in libs\dlls but could not be loaded.
        /// Returns false when no such failure was recorded.
        /// </summary>
        private static bool ShowLoadFailure()
        {
            if (_loadError == null)
            {
                return false;
            }
            MessageBox.Show(
                "rNotes could not load a WebView2 file from libs\\dlls." + Environment.NewLine + Environment.NewLine
                + _loadError + Environment.NewLine + Environment.NewLine
                + "The file may be damaged or blocked by Windows. Replace the libs folder with the one in the rNotes release zip, then start rNotes again.",
                "rNotes", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return true;
        }
    }
}
