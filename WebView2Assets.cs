using System;
using System.IO;
using System.Runtime.CompilerServices;

namespace rNotes
{
    /// <summary>
    /// The WebView2 managed assemblies and the native loader ship inside the exe as
    /// resources. Startup unpacks them into rNotes\lib\dlls: Windows loads the
    /// native loader from a file path, not from memory. This is the self-extracting
    /// pattern portable apps use (Costura and friends): normal files written to the
    /// app's own folder and loaded with the normal CLR and LoadLibrary paths, with
    /// no manual mapping or in-memory code.
    /// Bump <see cref="Version"/> when the WebView2 package changes.
    /// </summary>
    internal static class WebView2Assets
    {
        public const string Version = "webview2-1.0.4370.26";

        private const string CoreName = "Microsoft.Web.WebView2.Core.dll";
        private const string WinFormsName = "Microsoft.Web.WebView2.WinForms.dll";
        private const string LoaderName = "WebView2Loader.dll";

        private const string CoreResource = "rNotes.webview2." + CoreName;
        private const string WinFormsResource = "rNotes.webview2." + WinFormsName;
        private const string LoaderResource = "rNotes.webview2." + LoaderName;

        /// <summary>
        /// Unpacks the bundled files unless the folder already holds this version.
        /// Returns false with a reason when the folder cannot be written; Program
        /// reports that before the window is built.
        /// </summary>
        public static bool EnsureExtracted(out string error)
        {
            error = null;
            string folder = AppPaths.DllsFolder;
            try
            {
                if (IsCurrent(folder))
                {
                    return true;
                }
            }
            catch (IOException)
            {
            }
            catch (UnauthorizedAccessException)
            {
            }

            try
            {
                Directory.CreateDirectory(folder);
                Extract(CoreResource, Path.Combine(folder, CoreName));
                Extract(WinFormsResource, Path.Combine(folder, WinFormsName));
                Extract(LoaderResource, Path.Combine(folder, LoaderName));
                File.WriteAllText(Path.Combine(folder, ".version"), Version);
                return true;
            }
            catch (IOException ex)
            {
                error = ex.Message;
                return false;
            }
            catch (UnauthorizedAccessException ex)
            {
                error = ex.Message;
                return false;
            }
            catch (InvalidOperationException ex)
            {
                error = ex.Message;
                return false;
            }
        }

        /// <summary>
        /// Points WebView2 at the unpacked loader. Must run before the first
        /// WebView2 environment is created. Kept out of line so a build without
        /// the files fails here, inside the caller's try, and not while its caller
        /// is being compiled.
        /// </summary>
        [MethodImpl(MethodImplOptions.NoInlining)]
        public static void ConfigureLoader()
        {
            Microsoft.Web.WebView2.Core.CoreWebView2Environment.SetLoaderDllFolderPath(AppPaths.DllsFolder);
        }

        /// <summary>
        /// The browser runtime is separate from the assemblies this exe carries.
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

        private static bool IsCurrent(string folder)
        {
            string marker = Path.Combine(folder, ".version");
            if (!File.Exists(marker) ||
                !string.Equals(File.ReadAllText(marker).Trim(), Version, StringComparison.Ordinal))
            {
                return false;
            }

            return File.Exists(Path.Combine(folder, CoreName))
                && File.Exists(Path.Combine(folder, WinFormsName))
                && File.Exists(Path.Combine(folder, LoaderName));
        }

        private static void Extract(string resource, string target)
        {
            string tmp = target + ".tmp";
            try
            {
                using (Stream source = typeof(WebView2Assets).Assembly.GetManifestResourceStream(resource))
                {
                    if (source == null)
                    {
                        throw new InvalidOperationException(
                            "the bundled " + Path.GetFileName(target) + " is missing from the exe");
                    }
                    using (FileStream destination = File.Create(tmp))
                    {
                        source.CopyTo(destination);
                    }
                }

                if (File.Exists(target))
                {
                    try
                    {
                        File.Replace(tmp, target, null);
                        return;
                    }
                    catch (IOException)
                    {
                        // A loaded DLL or a share without in-place replace.
                    }
                    File.Delete(target);
                }
                File.Move(tmp, target);
            }
            catch
            {
                TryDelete(tmp);
                throw;
            }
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
    }
}
