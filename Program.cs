using System;
using System.IO;
using System.Reflection;
using System.Runtime.CompilerServices;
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
            try
            {
                // Must run before the first WebView2 is created. A build without
                // the WebView2 files must still start in the built-in editor, so
                // a missing assembly fails here and is ignored.
                ConfigureWebView2Loader();
            }
            catch (Exception)
            {
            }

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new MainForm());
        }

        /// <summary>
        /// The WebView2 assemblies live in rNotes\dlls with the rest of the data,
        /// so they are resolved from there instead of beside the exe.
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

        [MethodImpl(MethodImplOptions.NoInlining)]
        private static void ConfigureWebView2Loader()
        {
            string folder = AppPaths.DllsFolder;
            if (Directory.Exists(folder))
            {
                Microsoft.Web.WebView2.Core.CoreWebView2Environment.SetLoaderDllFolderPath(folder);
            }
        }
    }
}
