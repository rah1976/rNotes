using System;
using System.IO;
using System.Runtime.CompilerServices;

namespace rNotes
{
    /// <summary>
    /// The WebView2 managed assemblies and the native loader ship beside the exe in
    /// rNotes\lib\dlls, as plain files: nothing is packed into the exe or unpacked
    /// at startup. Program resolves the managed assemblies from that folder and
    /// points the loader at it before the first WebView2 environment is created.
    /// </summary>
    internal static class WebView2Assets
    {
        private const string CoreName = "Microsoft.Web.WebView2.Core.dll";
        private const string WinFormsName = "Microsoft.Web.WebView2.WinForms.dll";
        private const string LoaderName = "WebView2Loader.dll";

        /// <summary>
        /// The files rNotes loads at startup. A portable folder that lost them
        /// cannot show the editor, so Program reports the missing file before the
        /// window is built.
        /// </summary>
        public static bool EnsureInstalled(out string error)
        {
            error = null;
            string folder = AppPaths.DllsFolder;
            string[] names = { CoreName, WinFormsName, LoaderName };
            foreach (string name in names)
            {
                string path = Path.Combine(folder, name);
                if (!File.Exists(path))
                {
                    error = "the WebView2 file " + name + " is missing from " + folder + ".";
                    return false;
                }
            }
            return true;
        }

        /// <summary>
        /// Points WebView2 at the loader in rNotes\lib\dlls. Must run before the first
        /// WebView2 environment is created. Kept out of line so a build without the
        /// files fails here, inside the caller's try, and not while its caller
        /// is being compiled.
        /// </summary>
        [MethodImpl(MethodImplOptions.NoInlining)]
        public static void ConfigureLoader()
        {
            Microsoft.Web.WebView2.Core.CoreWebView2Environment.SetLoaderDllFolderPath(AppPaths.DllsFolder);
        }

        /// <summary>
        /// The browser runtime is separate from the assemblies in rNotes\lib\dlls.
        /// Called at startup, after <see cref="ConfigureLoader"/>, so a machine
        /// without the Evergreen runtime is told before any note is opened.
        /// </summary>
        [MethodImpl(MethodImplOptions.NoInlining)]
        public static bool EnsureRuntime(out string error)
        {
            error = null;
            try
            {
                string version = Microsoft.Web.WebView2.Core.CoreWebView2Environment.GetAvailableBrowserVersionString();
                if (string.IsNullOrEmpty(version))
                {
                    error = "no browser runtime was found on this machine.";
                    return false;
                }
                return true;
            }
            catch (Exception ex)
            {
                error = ex.Message;
                return false;
            }
        }
    }
}
