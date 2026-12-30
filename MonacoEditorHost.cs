using System;
using System.Collections.Generic;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace rNotes
{
    /// <summary>
    /// The editor surface: a WebView2 hosting the bundled Monaco editor. The
    /// control owns the browser and the text handshake; the form only sees cached
    /// text, caret/selection reports and command events, so the rest of the app
    /// does not depend on WebView2 details.
    /// </summary>
    internal sealed class MonacoEditorHost : UserControl
    {
        private const int TextReplyTimeoutMs = 5000;
        private const string EditorUrlPrefix = "https://rnotes.local/";

        private readonly WebView2 _web;
        private readonly JavaScriptSerializer _json = new JavaScriptSerializer();
        private readonly System.Windows.Forms.Timer _textReplyTimer;

        private bool _started;
        private bool _ready;
        private bool _failed;
        private string _text = "";
        private string _family = "Segoe UI";
        private float _size = 11.5f;
        private bool _readOnly;
        private bool _lineNumbers = true;

        // Every text handed to the page carries this number and the page echoes it
        // in its change messages, so a change posted for the note that was open
        // before a switch is dropped instead of landing in the note open now.
        private int _docGeneration;

        // A text request asks the page for model.getValue(). Messages run in order
        // both ways, so when the reply arrives every change posted before it has
        // already been handled and the reply is the page's current text.
        private int _textRequestSeq;
        private int _pendingTextRequest;

        // The document text of a change or a text reply travels as its own plain
        // string message right after the small message that announced it, so a
        // multi-megabyte note never passes through the JSON serializer. These
        // remember what the next string message belongs to.
        private string _bulkKind;
        private int _bulkGen;
        private int _bulkRequestId;

        private int _pendingSelectStart = -1;
        private int _pendingSelectLength;
        private string _pendingSearch;
        private int _pendingSearchStart;
        private bool _pendingSearchCase;
        private bool _pendingSearchSet;
        private bool _pendingFocus;
        private bool _pendingFocusToEnd;

        public event EventHandler TextChangedByUser;
        public event EventHandler SaveRequested;
        public event EventHandler NewNoteRequested;
        public event EventHandler SearchNotesRequested;
        public event EventHandler FindInNoteRequested;
        public event EventHandler ReplaceInNoteRequested;
        public event EventHandler FindNextRequested;
        public event EventHandler ClearFindRequested;
        public event Action<int> FontZoomRequested;
        public event Action<int, int, int, int> CaretMoved;
        public event Action<string> Failed;

        /// <summary>The page's text, answering <see cref="RequestText"/>.</summary>
        public event Action<string> TextReplied;

        /// <summary>The page did not answer <see cref="RequestText"/> in time.</summary>
        public event EventHandler TextReplyTimedOut;

        /// <summary>A replace finished: matches replaced, next match offset, replace-all.</summary>
        public event Action<int, int, bool> Replaced;

        public MonacoEditorHost()
        {
            BackColor = Theme.Editor;
            AccessibleName = "Note editor (Monaco)";
            AccessibleRole = AccessibleRole.Text;
            _json.MaxJsonLength = int.MaxValue;
            _textReplyTimer = new System.Windows.Forms.Timer();
            _textReplyTimer.Interval = TextReplyTimeoutMs;
            _textReplyTimer.Tick += OnTextReplyTimeout;

            _web = new WebView2();
            _web.Dock = DockStyle.Fill;
            _web.DefaultBackgroundColor = Theme.Editor;
            try
            {
                _web.CreationProperties = new CoreWebView2CreationProperties
                {
                    UserDataFolder = AppPaths.WebView2Folder
                };
            }
            catch (Exception)
            {
                // A blocked profile folder is reported by the first navigation.
            }
            Controls.Add(_web);
        }

        public string DocumentText
        {
            get { return _text; }
        }

        /// <summary>True once the page has loaded and the handshake is done.</summary>
        public bool IsReady
        {
            get { return _ready; }
        }

        public int Line { get; private set; }

        public int Column { get; private set; }

        public int SelectionStart { get; private set; }

        public int SelectionLength { get; private set; }

        /// <summary>Starts the browser and loads the local Monaco page. Safe to call twice.</summary>
        public async void Start()
        {
            if (_started)
            {
                return;
            }
            _started = true;
            Line = 1;
            Column = 1;

            try
            {
                await _web.EnsureCoreWebView2Async();
                if (IsDisposed || _web.IsDisposed)
                {
                    return;
                }

                CoreWebView2 core = _web.CoreWebView2;
                if (core == null)
                {
                    ReportFailure("the WebView2 browser did not start");
                    return;
                }

                core.Settings.AreBrowserAcceleratorKeysEnabled = false;
                core.Settings.IsZoomControlEnabled = false;
                core.Settings.IsStatusBarEnabled = false;
                core.Settings.AreDevToolsEnabled = false;
                core.Settings.AreDefaultContextMenusEnabled = false;
                core.SetVirtualHostNameToFolderMapping(
                    "rnotes.local", MonacoAssets.Folder, CoreWebView2HostResourceAccessKind.Allow);
                core.WebMessageReceived += OnWebMessage;
                core.NavigationStarting += OnNavigationStarting;
                core.NavigationCompleted += OnNavigationCompleted;
                core.ProcessFailed += OnProcessFailed;
                core.Navigate("https://rnotes.local/index.html");
            }
            catch (Exception ex)
            {
                ReportFailure(ex.Message);
            }
        }

        public void SetText(string text)
        {
            _text = text ?? "";
            _pendingSelectStart = -1;
            _docGeneration++;
            if (_ready)
            {
                PostDocument(new Dictionary<string, object> { { "cmd", "setText" }, { "gen", _docGeneration } }, _text);
            }
        }

        /// <summary>
        /// Asks the page for its current text. The reply arrives as
        /// <see cref="TextReplied"/>; 0 means the page is not ready yet.
        /// </summary>
        public int RequestText()
        {
            if (!_ready || _web.IsDisposed)
            {
                return 0;
            }
            _textRequestSeq++;
            _pendingTextRequest = _textRequestSeq;
            Post(new Dictionary<string, object> { { "cmd", "getText" }, { "id", _textRequestSeq } });
            _textReplyTimer.Stop();
            _textReplyTimer.Start();
            return _textRequestSeq;
        }

        public void SetFont(string family, float size)
        {
            _family = string.IsNullOrEmpty(family) ? "Segoe UI" : family;
            _size = size;
            if (_ready)
            {
                Post(new Dictionary<string, object> { { "cmd", "setFont" }, { "family", _family }, { "size", _size } });
            }
        }

        public void SetReadOnly(bool value)
        {
            _readOnly = value;
            if (_ready)
            {
                Post(new Dictionary<string, object> { { "cmd", "setReadOnly" }, { "value", value } });
            }
        }

        /// <summary>Shows or hides Monaco's line-number gutter.</summary>
        public void SetLineNumbers(bool value)
        {
            _lineNumbers = value;
            if (_ready)
            {
                Post(new Dictionary<string, object> { { "cmd", "lineNumbers" }, { "value", value } });
            }
        }

        /// <summary>
        /// Cancels a focus request made before the page finished loading, so a
        /// window opened during startup (settings, for example) keeps the keyboard.
        /// </summary>
        public void CancelPendingFocus()
        {
            _pendingFocus = false;
        }

        public void Select(int start, int length)
        {
            if (start < 0)
            {
                start = 0;
            }
            if (start > _text.Length)
            {
                start = _text.Length;
            }
            if (length < 0 || start + length > _text.Length)
            {
                length = _text.Length - start;
            }

            SelectionStart = start;
            SelectionLength = length;
            _pendingSelectStart = start;
            _pendingSelectLength = length;
            if (_ready)
            {
                Post(new Dictionary<string, object>
                {
                    { "cmd", "select" }, { "start", start }, { "length", length }
                });
                _pendingSelectStart = -1;
            }
        }

        public void SetSearch(string term, int start, bool matchCase)
        {
            _pendingSearch = term ?? "";
            _pendingSearchStart = start;
            _pendingSearchCase = matchCase;
            _pendingSearchSet = true;
            if (!_ready)
            {
                return;
            }
            if (_pendingSearch.Length == 0)
            {
                Post(new Dictionary<string, object> { { "cmd", "clearSearch" } });
                _pendingSearchSet = false;
                return;
            }
            Post(new Dictionary<string, object>
            {
                { "cmd", "search" },
                { "term", _pendingSearch },
                { "start", _pendingSearchStart },
                { "matchCase", _pendingSearchCase }
            });
            _pendingSearchSet = false;
        }

        public void ClearSearch()
        {
            _pendingSearchSet = false;
            if (_ready)
            {
                Post(new Dictionary<string, object> { { "cmd", "clearSearch" } });
            }
        }

        /// <summary>
        /// Asks the page to replace the match at <paramref name="start"/> when it is
        /// still there, then to find the next one. The answer arrives as
        /// <see cref="Replaced"/>.
        /// </summary>
        public void Replace(string term, string replacement, int start, bool matchCase)
        {
            if (!_ready)
            {
                return;
            }
            Post(new Dictionary<string, object>
            {
                { "cmd", "replace" },
                { "term", term ?? "" },
                { "replacement", replacement ?? "" },
                { "start", start },
                { "matchCase", matchCase }
            });
        }

        /// <summary>Asks the page to replace every match in the open note.</summary>
        public void ReplaceAll(string term, string replacement, bool matchCase)
        {
            if (!_ready)
            {
                return;
            }
            Post(new Dictionary<string, object>
            {
                { "cmd", "replaceAll" },
                { "term", term ?? "" },
                { "replacement", replacement ?? "" },
                { "matchCase", matchCase }
            });
        }

        public void FocusEditor(bool toEnd)
        {
            _pendingFocus = true;
            _pendingFocusToEnd = toEnd;
            if (!_ready)
            {
                return;
            }
            SetNativeFocus();
            Post(new Dictionary<string, object> { { "cmd", "focus" }, { "toEnd", toEnd } });
            _pendingFocus = false;
        }

        /// <summary>
        /// The WebView2 is a separate HWND: giving the WinForms control focus is not
        /// enough, the browser child has to take the keyboard focus for the page's
        /// editor to receive what is typed next.
        /// </summary>
        private void SetNativeFocus()
        {
            if (!IsDisposed && Visible)
            {
                Focus();
                if (_web != null && !_web.IsDisposed)
                {
                    _web.Focus();
                }
            }
        }

        /// <summary>
        /// Only the bundled editor page may be shown: a dropped link or file must
        /// not navigate the WebView2 away from rnotes.local.
        /// </summary>
        private void OnNavigationStarting(object sender, CoreWebView2NavigationStartingEventArgs e)
        {
            if (e != null && (e.Uri == null || !e.Uri.StartsWith(EditorUrlPrefix, StringComparison.OrdinalIgnoreCase)))
            {
                e.Cancel = true;
            }
        }

        private void OnNavigationCompleted(object sender, CoreWebView2NavigationCompletedEventArgs e)
        {
            // A navigation this control cancelled reports OperationCanceled; the
            // page that is already open is left alone, so that is not a failure.
            if (e != null && !e.IsSuccess && e.WebErrorStatus != CoreWebView2WebErrorStatus.OperationCanceled)
            {
                StopAccepting();
                ReportFailure("the editor page could not be loaded (" + e.WebErrorStatus + ")");
            }
        }

        private void OnProcessFailed(object sender, CoreWebView2ProcessFailedEventArgs e)
        {
            if (e != null)
            {
                StopAccepting();
                ReportFailure("the editor process stopped (" + e.ProcessFailedKind + ")");
            }
        }

        /// <summary>
        /// After a failed page or a dead browser nothing can be posted any more:
        /// stop sending commands and stop waiting for a text reply that cannot come.
        /// </summary>
        private void StopAccepting()
        {
            _ready = false;
            _pendingTextRequest = 0;
            _bulkKind = null;
            _textReplyTimer.Stop();
        }

        private void OnWebMessage(object sender, CoreWebView2WebMessageReceivedEventArgs e)
        {
            // A message the page posted as a plain string arrives as a JSON string;
            // the document text of a change or a text reply travels this way and is
            // read without the JSON serializer.
            string json = e.WebMessageAsJson;
            if (json != null && json.Length > 0 && json[0] == '"')
            {
                OnBulkText(e.TryGetWebMessageAsString());
                return;
            }

            Dictionary<string, object> message;
            try
            {
                message = _json.Deserialize<Dictionary<string, object>>(json);
            }
            catch (Exception)
            {
                return;
            }

            if (message == null)
            {
                return;
            }

            switch (TextOf(message, "type"))
            {
                case "ready":
                    OnReady();
                    break;

                case "change":
                    // The document itself is the next message, a plain string.
                    _bulkKind = "change";
                    _bulkGen = NumberOf(message, "gen", -1);
                    break;

                case "text":
                    // The document itself is the next message, a plain string.
                    _bulkKind = "text";
                    _bulkRequestId = NumberOf(message, "id", 0);
                    break;

                case "cursor":
                    Line = NumberOf(message, "line", 1);
                    Column = NumberOf(message, "column", 1);
                    SelectionStart = NumberOf(message, "start", 0);
                    SelectionLength = NumberOf(message, "length", 0);
                    Action<int, int, int, int> caret = CaretMoved;
                    if (caret != null)
                    {
                        caret(Line, Column, SelectionStart, SelectionLength);
                    }
                    break;

                case "save":
                    Raise(SaveRequested);
                    break;

                case "new":
                    Raise(NewNoteRequested);
                    break;

                case "searchNotes":
                    Raise(SearchNotesRequested);
                    break;

                case "findInNote":
                    Raise(FindInNoteRequested);
                    break;

                case "replaceInNote":
                    Raise(ReplaceInNoteRequested);
                    break;

                case "findNext":
                    Raise(FindNextRequested);
                    break;

                case "clearFind":
                    Raise(ClearFindRequested);
                    break;

                case "replaced":
                    {
                        Action<int, int, bool> replaced = Replaced;
                        if (replaced != null)
                        {
                            replaced(
                                NumberOf(message, "count", 0),
                                NumberOf(message, "index", -1),
                                BoolOf(message, "all"));
                        }
                    }
                    break;

                case "zoom":
                    Action<int> zoom = FontZoomRequested;
                    if (zoom != null)
                    {
                        zoom(NumberOf(message, "direction", 0) < 0 ? -1 : 1);
                    }
                    break;
            }
        }

        /// <summary>
        /// The document text of a change or a text reply, posted as a plain string
        /// right after the small message that announced it.
        /// </summary>
        private void OnBulkText(string text)
        {
            string kind = _bulkKind;
            _bulkKind = null;
            if (kind == "change")
            {
                // A change posted for the note that was open before a note switch
                // carries the old generation and is dropped: the host only accepts
                // text the page wrote for the note open now.
                if (_bulkGen != _docGeneration)
                {
                    return;
                }
                _text = text ?? "";
                EventHandler changed = TextChangedByUser;
                if (changed != null)
                {
                    changed(this, EventArgs.Empty);
                }
            }
            else if (kind == "text" && _bulkRequestId != 0 && _bulkRequestId == _pendingTextRequest)
            {
                _pendingTextRequest = 0;
                _textReplyTimer.Stop();
                Action<string> replied = TextReplied;
                if (replied != null)
                {
                    replied(text ?? "");
                }
            }
        }

        private void OnReady()
        {
            _ready = true;
            PostDocument(new Dictionary<string, object>
            {
                { "cmd", "init" },
                { "gen", _docGeneration },
                { "family", _family },
                { "size", _size },
                { "readOnly", _readOnly },
                { "lineNumbers", _lineNumbers }
            }, _text);

            if (_pendingSelectStart >= 0)
            {
                Post(new Dictionary<string, object>
                {
                    { "cmd", "select" },
                    { "start", _pendingSelectStart },
                    { "length", _pendingSelectLength }
                });
                _pendingSelectStart = -1;
            }

            if (_pendingSearchSet)
            {
                string term = _pendingSearch ?? "";
                Post(new Dictionary<string, object>
                {
                    { "cmd", "search" },
                    { "term", term },
                    { "start", _pendingSearchStart },
                    { "matchCase", _pendingSearchCase }
                });
                _pendingSearchSet = false;
            }

            if (_pendingFocus)
            {
                SetNativeFocus();
                Post(new Dictionary<string, object> { { "cmd", "focus" }, { "toEnd", _pendingFocusToEnd } });
                _pendingFocus = false;
            }
        }

        private void Post(Dictionary<string, object> message)
        {
            if (!_ready || _web.IsDisposed)
            {
                return;
            }
            try
            {
                CoreWebView2 core = _web.CoreWebView2;
                if (core == null)
                {
                    return;
                }
                core.PostWebMessageAsJson(_json.Serialize(message));
            }
            catch (Exception)
            {
                // The browser is going away; the note itself is still on disk and
                // in the form's cache.
            }
        }

        /// <summary>
        /// Posts a small command and then the document text as a plain string
        /// message, which the page applies to the command just before it. The text
        /// never passes through the JSON serializer.
        /// </summary>
        private void PostDocument(Dictionary<string, object> message, string text)
        {
            if (!_ready)
            {
                return;
            }
            Post(message);
            PostString(text);
        }

        private void PostString(string text)
        {
            if (!_ready || _web.IsDisposed)
            {
                return;
            }
            try
            {
                CoreWebView2 core = _web.CoreWebView2;
                if (core == null)
                {
                    return;
                }
                core.PostWebMessageAsString(text ?? "");
            }
            catch (Exception)
            {
                // The browser is going away; the note itself is still on disk and
                // in the form's cache.
            }
        }

        /// <summary>
        /// A text request with no answer in time is treated as lost: the pending id
        /// is cleared so the waiting side can fall back to its cached text instead
        /// of waiting forever (closing the window waits on the reply).
        /// </summary>
        private void OnTextReplyTimeout(object sender, EventArgs e)
        {
            _textReplyTimer.Stop();
            if (_pendingTextRequest == 0)
            {
                return;
            }
            _pendingTextRequest = 0;
            Raise(TextReplyTimedOut);
        }

        private void ReportFailure(string message)
        {
            if (_failed)
            {
                return;
            }
            _failed = true;
            Action<string> failed = Failed;
            if (failed != null)
            {
                failed(message);
            }
        }

        private void Raise(EventHandler handler)
        {
            if (handler != null)
            {
                handler(this, EventArgs.Empty);
            }
        }

        private static string TextOf(IDictionary<string, object> message, string key)
        {
            object value;
            if (message.TryGetValue(key, out value) && value != null)
            {
                return value.ToString();
            }
            return "";
        }

        private static int NumberOf(IDictionary<string, object> message, string key, int fallback)
        {
            object value;
            if (message.TryGetValue(key, out value) && value != null)
            {
                try
                {
                    return Convert.ToInt32(value, CultureInfo.InvariantCulture);
                }
                catch (FormatException)
                {
                }
                catch (InvalidCastException)
                {
                }
                catch (OverflowException)
                {
                }
            }
            return fallback;
        }

        private static bool BoolOf(IDictionary<string, object> message, string key)
        {
            object value;
            if (message.TryGetValue(key, out value) && value != null)
            {
                if (value is bool)
                {
                    return (bool)value;
                }
                return string.Equals(value.ToString(), "true", StringComparison.OrdinalIgnoreCase);
            }
            return false;
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                _ready = false;
                _pendingTextRequest = 0;
                _bulkKind = null;
                if (_textReplyTimer != null)
                {
                    _textReplyTimer.Stop();
                    _textReplyTimer.Dispose();
                }
                if (_web != null)
                {
                    _web.Dispose();
                }
            }
            base.Dispose(disposing);
        }
    }
}
