using System;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

namespace rNotes
{
    internal static class Program
    {
        [STAThread]
        private static void Main()
        {
            // Older builds kept notes\ (and the WebView2 DLLs) beside the exe;
            // bring them into rNotes\ before anything reads a path.
            AppPaths.MigrateLegacyLayout();
            AppDomain.CurrentDomain.AssemblyResolve += ResolveFromDlls;

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            // Monaco is the only editor. Unpack the bundled WebView2 files and
            // prove the runtime is installed before the window is built, so a
            // missing runtime is reported once, up front, rather than after the
            // user has typed into a note.
            string assetError;
            if (!WebView2Assets.EnsureExtracted(out assetError))
            {
                MessageBox.Show(
                    "rNotes could not prepare its WebView2 files." + Environment.NewLine + Environment.NewLine
                    + assetError + Environment.NewLine + Environment.NewLine
                    + "Check that the folder beside rNotes.exe is writable, then start rNotes again.",
                    "rNotes", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return;
            }

            WebView2Assets.ConfigureLoader();
            string runtimeError;
            if (!WebView2Assets.EnsureRuntime(out runtimeError))
            {
                MessageBox.Show(
                    "rNotes needs the Microsoft Edge WebView2 Runtime." + Environment.NewLine + Environment.NewLine
                    + runtimeError + Environment.NewLine + Environment.NewLine
                    + "Install the Evergreen WebView2 Runtime from Microsoft, then start rNotes again.",
                    "rNotes", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return;
            }

            Application.Run(new MainForm());
        }

        /// <summary>
        /// The WebView2 assemblies are unpacked into rNotes\lib\dlls by the exe
        /// itself, so they are resolved from there instead of beside the exe.
        /// </summary>
        private static Assembly ResolveFromDlls(object sender, ResolveEventArgs args)
        {
            try
            {
                string name = new AssemblyName(args.Name).Name;
                string path = Path.Combine(AppPaths.DllsFolder, name + ".dll");
                if (File.Exists(path))
                {
                    return Assembly.LoadFrom(path);
                }
            }
            catch (Exception)
            {
            }
            return null;
        }
    }
}
