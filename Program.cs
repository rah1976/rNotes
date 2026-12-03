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
