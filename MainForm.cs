using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace rNotes
{
    internal sealed class MainForm : Form
    {
        [DllImport("dwmapi.dll")]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);

        private readonly AppSettings _cfg;
        private readonly NoteStore _store;

        private readonly SplitContainer _split;
        private readonly Panel _side;
        private readonly Panel _toolbar;
        private readonly NoteSearchBox _search;
        private readonly NoteListBox _list;
        private readonly IconButton _btnNew;
        private readonly IconButton _btnSearch;
        private readonly IconButton _btnDelete;
        private readonly IconButton _btnWelcome;
        private readonly IconButton _btnSettings;
        private readonly ToolTip _tips;

        private readonly Panel _editorHost;
        private readonly Panel _emptyPanel;
        private readonly Panel _editorToolbar;
        private readonly IconButton _btnExportHtml;
        private readonly IconButton _btnExportPdf;
        private readonly NoteSearchBox _find;
        private readonly TogglePill _btnCase;
        private readonly Panel _replaceBar;
        private readonly NoteSearchBox _replace;
        private readonly PillButton _btnReplace;
        private readonly PillButton _btnReplaceAll;
        private int _findIndex = -1;
        private bool _matchCase;

        private readonly StatusBarControl _status;
        private readonly Timer _autosave;
        private readonly Timer _fontSave;

        private SettingsForm _settingsForm;

        private Control _monacoControl;
        private string _monacoText = "";
        private int _monacoLine = 1;
        private int _monacoColumn = 1;
        private int _monacoSelectionStart;
        private int _monacoSelectionLength;
        private bool _monacoStarted;
        private bool _monacoFailed;
        private bool _closing;

        private string _currentPath;
        private bool _loading;
        private bool _dirty;
        private int _wordCount;
        private string _message = "";
        private string _renameWarning;

        // A note switch, save or close that is waiting for the page's text reply.
        private string _pendingOpenPath;
        private int _openTextRequest;
        private bool _saveAfterText;
        private bool _saveReport;
        private bool _closeAfterText;
        private bool _closeFlushed;

        // What the next completed note switch should do at its end: a new or
        // reloaded welcome note puts the caret at the end/start and leaves its own
        // status message, which the asynchronous switch would otherwise wipe.
        private bool _openAtEnd;
        private bool _openAtStart;
        private string _openMessage;

        public MainForm()
        {
            _cfg = AppSettings.Load();
            _store = new NoteStore(AppPaths.NotesFolder);

            SuspendLayout();

            Text = "rNotes";
            Icon appIcon = LoadAppIcon();
            if (appIcon != null)
            {
                Icon = appIcon;
            }
            BackColor = Theme.Window;
            ForeColor = Theme.Text;
            Font = new Font("Segoe UI", 9f);
            AutoScaleMode = AutoScaleMode.None;
            MinimumSize = new Size(680, 460);
            ShowIcon = true;
            KeyPreview = true;
            DoubleBuffered = true;
            ClientSize = new Size(Math.Max(680, _cfg.WindowWidth), Math.Max(460, _cfg.WindowHeight));

            bool placed = false;
            if (_cfg.Left != int.MinValue && _cfg.Top != int.MinValue)
            {
                var wanted = new Rectangle(_cfg.Left, _cfg.Top, Width, Height);
                foreach (Screen s in Screen.AllScreens)
                {
                    Rectangle vis = Rectangle.Intersect(s.WorkingArea, wanted);
                    if (vis.Width >= 220 && vis.Height >= 120)
                    {
                        placed = true;
                        break;
                    }
                }
                if (placed)
                {
                    StartPosition = FormStartPosition.Manual;
                    Location = new Point(_cfg.Left, _cfg.Top);
                }
            }
            if (!placed)
            {
                StartPosition = FormStartPosition.CenterScreen;
            }

            // ---- sidebar -------------------------------------------------
            _list = new NoteListBox();
            _list.Dock = DockStyle.Fill;
            _list.SelectedIndexChanged += OnListSelectionChanged;
            _list.KeyDown += OnListKeyDown;
            _list.DoubleClick += delegate { FocusEditor(); };
            _list.MouseClick += delegate(object sender, MouseEventArgs e)
            {
                // A click on a row is a file switch even when the row was already
                // selected; the editor always takes the focus. Clicks on the
                // scrollbar or the empty strip below the rows leave it alone.
                if (e.Button == MouseButtons.Left && _currentPath != null &&
                    _list.IndexFromPoint(e.Location) >= 0)
                {
                    FocusEditor();
                }
            };

            _search = new NoteSearchBox();
            _search.AccessibleName = "Search notes";
            _search.AccessibleRole = AccessibleRole.Text;
            _search.Dock = DockStyle.Top;
            _search.QueryChanged += delegate { RefreshList(_search.Query, _currentPath); };
            _search.Submit += OnSearchSubmit;

            var searchHost = new Panel();
            searchHost.Dock = DockStyle.Top;
            searchHost.Height = 40;
            searchHost.Padding = new Padding(8, 6, 8, 6);
            searchHost.BackColor = Theme.Window;
            searchHost.Controls.Add(_search);

            _toolbar = new Panel();
            _toolbar.Dock = DockStyle.Top;
            _toolbar.Height = 40;
            _toolbar.BackColor = Theme.Window;

            _btnNew = new IconButton(IconKind.NewNote);
            _btnNew.AccessibleName = "New note";
            _btnNew.AccessibleRole = AccessibleRole.PushButton;
            _btnNew.Location = new Point(8, 6);
            _btnNew.Click += delegate { NewNote(); };

            _btnSearch = new IconButton(IconKind.Search);
            _btnSearch.AccessibleName = "Search notes";
            _btnSearch.AccessibleRole = AccessibleRole.PushButton;
            _btnSearch.Location = new Point(38, 6);
            _btnSearch.Click += delegate { _search.FocusInput(); };

            _btnDelete = new IconButton(IconKind.Delete);
            _btnDelete.AccessibleName = "Delete note";
            _btnDelete.AccessibleRole = AccessibleRole.PushButton;
            _btnDelete.Location = new Point(68, 6);
            _btnDelete.Click += delegate { DeleteNote(); };

            _btnWelcome = new IconButton(IconKind.Welcome);
            _btnWelcome.AccessibleName = "Welcome note";
            _btnWelcome.AccessibleRole = AccessibleRole.PushButton;
            _btnWelcome.Location = new Point(98, 6);
            _btnWelcome.Click += delegate { ShowWelcomeNote(); };

            _btnSettings = new IconButton(IconKind.Settings);
            _btnSettings.AccessibleName = "Settings";
            _btnSettings.AccessibleRole = AccessibleRole.PushButton;
            _btnSettings.Location = new Point(128, 6);
            _btnSettings.Click += delegate { ShowSettings(); };

            _tips = new ToolTip();
            _tips.SetToolTip(_btnNew, "New note (Ctrl+N)");
            _tips.SetToolTip(_btnSearch, "Search notes (Ctrl+F)");
            _tips.SetToolTip(_btnDelete, "Delete note");
            _tips.SetToolTip(_btnWelcome, "Open the welcome note (asks before replacing it)");
            _tips.SetToolTip(_btnSettings, "Settings (font, size, line numbers)");

            _toolbar.Controls.Add(_btnNew);
            _toolbar.Controls.Add(_btnSearch);
            _toolbar.Controls.Add(_btnDelete);
            _toolbar.Controls.Add(_btnWelcome);
            _toolbar.Controls.Add(_btnSettings);

            _side = new Panel();
            _side.Dock = DockStyle.Fill;
            _side.BackColor = Theme.Window;
            _side.Controls.Add(_list);
            _side.Controls.Add(searchHost);
            _side.Controls.Add(_toolbar);

            // ---- editor --------------------------------------------------
            // Monaco is the editor. The WebView2 and editor files were checked
            // by Program before this form was built.
            _monacoControl = new MonacoEditorHost();
            _monacoControl.AccessibleName = "Note editor";
            _monacoControl.AccessibleRole = AccessibleRole.Text;
            _monacoControl.Dock = DockStyle.Fill;
            _monacoControl.Visible = false;
            WireMonacoHost(_monacoControl);

            _editorHost = new Panel();
            _editorHost.Dock = DockStyle.Fill;
            _editorHost.BackColor = Theme.Window;
            _editorHost.Padding = new Padding(1);
            _editorHost.Controls.Add(_monacoControl);

            // An opaque overlay rather than hiding the editor: a WebView2 HWND can be
            // re-shown by the dock layout, which made the editor swallow the message.
            _emptyPanel = new Panel();
            _emptyPanel.BackColor = Theme.Window;
            _emptyPanel.Visible = false;
            _emptyPanel.Paint += DrawEmptyState;
            _editorHost.Controls.Add(_emptyPanel);
            _editorHost.Resize += delegate
            {
                if (_emptyPanel.Visible)
                {
                    _emptyPanel.Bounds = _editorHost.ClientRectangle;
                }
            };

            _editorToolbar = new Panel();
            _editorToolbar.Dock = DockStyle.Top;
            _editorToolbar.Height = 40;
            _editorToolbar.BackColor = Theme.Window;
            _editorToolbar.Paint += delegate(object sender, PaintEventArgs e)
            {
                using (var pen = new Pen(Theme.Border))
                {
                    e.Graphics.DrawLine(pen, 0, _editorToolbar.Height - 1, _editorToolbar.Width, _editorToolbar.Height - 1);
                }
            };

            _btnExportHtml = new IconButton(IconKind.ExportHtml);
            _btnExportHtml.AccessibleName = "Export note to HTML";
            _btnExportHtml.AccessibleRole = AccessibleRole.PushButton;
            _btnExportHtml.Location = new Point(8, 6);
            _btnExportHtml.Click += delegate { ExportNote(true); };

            _btnExportPdf = new IconButton(IconKind.ExportPdf);
            _btnExportPdf.AccessibleName = "Export note to PDF";
            _btnExportPdf.AccessibleRole = AccessibleRole.PushButton;
            _btnExportPdf.Location = new Point(38, 6);
            _btnExportPdf.Click += delegate { ExportNote(false); };

            _find = new NoteSearchBox("Find in note");
            _find.AccessibleName = "Find in note";
            _find.AccessibleRole = AccessibleRole.Text;
            _find.Dock = DockStyle.Fill;
            _find.TabIndex = 0;
            _find.QueryChanged += OnFindQueryChanged;
            _find.Submit += OnFindSubmit;
            _find.CancelPressed += OnFindCancel;

            _btnCase = new TogglePill();
            _btnCase.Text = "Aa";
            _btnCase.AccessibleName = "Match case";
            _btnCase.AccessibleRole = AccessibleRole.CheckButton;
            _btnCase.Dock = DockStyle.Right;
            _btnCase.Width = 34;
            _btnCase.TabIndex = 1;
            _btnCase.Click += delegate { OnMatchCaseChanged(); };

            var findHost = new Panel();
            findHost.Dock = DockStyle.Right;
            findHost.Width = 290;
            findHost.Padding = new Padding(8, 6, 8, 6);
            findHost.BackColor = Theme.Window;
            findHost.TabIndex = 0;
            findHost.Controls.Add(_find);
            findHost.Controls.Add(_btnCase);

            _editorToolbar.Controls.Add(_btnExportHtml);
            _editorToolbar.Controls.Add(_btnExportPdf);
            _editorToolbar.Controls.Add(findHost);

            _tips.SetToolTip(_btnExportHtml, "Export note to HTML (exports folder)");
            _tips.SetToolTip(_btnExportPdf, "Export note to PDF (exports folder)");
            _tips.SetToolTip(_btnCase, "Match case");

            // The replace row opens under the editor toolbar with Ctrl+R. The find
            // and replace text stays in its boxes when the note switches, so the
            // same string can be found or replaced in the next note without retyping.
            _replaceBar = new Panel();
            _replaceBar.Dock = DockStyle.Top;
            _replaceBar.Height = 40;
            _replaceBar.BackColor = Theme.Window;
            _replaceBar.Visible = false;
            _replaceBar.Padding = new Padding(8, 6, 8, 6);
            _replaceBar.Paint += delegate(object sender, PaintEventArgs e)
            {
                using (var pen = new Pen(Theme.Border))
                {
                    e.Graphics.DrawLine(pen, 0, _replaceBar.Height - 1, _replaceBar.Width, _replaceBar.Height - 1);
                }
            };

            _replace = new NoteSearchBox("Replace with");
            _replace.AccessibleName = "Replace with";
            _replace.AccessibleRole = AccessibleRole.Text;
            _replace.Dock = DockStyle.Fill;
            _replace.TabIndex = 0;
            _replace.Submit += OnReplaceSubmit;
            _replace.CancelPressed += OnFindCancel;

            _btnReplace = new PillButton();
            _btnReplace.ShowGlyph = false;
            _btnReplace.Text = "Replace";
            _btnReplace.AccessibleName = "Replace the current match";
            _btnReplace.AccessibleRole = AccessibleRole.PushButton;
            _btnReplace.Dock = DockStyle.Right;
            _btnReplace.Width = 76;
            _btnReplace.TabStop = true;
            _btnReplace.TabIndex = 1;
            _btnReplace.Click += delegate { ReplaceOne(); };

            _btnReplaceAll = new PillButton();
            _btnReplaceAll.ShowGlyph = false;
            _btnReplaceAll.Text = "Replace all";
            _btnReplaceAll.AccessibleName = "Replace every match";
            _btnReplaceAll.AccessibleRole = AccessibleRole.PushButton;
            _btnReplaceAll.Dock = DockStyle.Right;
            _btnReplaceAll.Width = 86;
            _btnReplaceAll.TabStop = true;
            _btnReplaceAll.TabIndex = 2;
            _btnReplaceAll.Click += delegate { ReplaceAll(); };

            var replaceGap = new Panel();
            replaceGap.Dock = DockStyle.Right;
            replaceGap.Width = 8;
            replaceGap.BackColor = Theme.Window;

            _replaceBar.Controls.Add(_replace);
            _replaceBar.Controls.Add(_btnReplace);
            _replaceBar.Controls.Add(replaceGap);
            _replaceBar.Controls.Add(_btnReplaceAll);

            _tips.SetToolTip(_btnReplace, "Replace the current match, then find the next (Enter)");
            _tips.SetToolTip(_btnReplaceAll, "Replace every match in this note");

            var editorPane = new Panel();
            editorPane.Dock = DockStyle.Fill;
            editorPane.BackColor = Theme.Window;
            editorPane.Controls.Add(_editorHost);
            editorPane.Controls.Add(_replaceBar);
            editorPane.Controls.Add(_editorToolbar);
            // Tab walks the toolbar's find box and Match case, then the replace
            // row, then the editor itself.
            _editorToolbar.TabIndex = 0;
            _replaceBar.TabIndex = 1;
            _editorHost.TabIndex = 2;

            _split = new SplitContainer();
            _split.Dock = DockStyle.Fill;
            _split.BackColor = Theme.Border;
            _split.SplitterWidth = 3;
            _split.FixedPanel = FixedPanel.Panel1;
            _split.Panel1.BackColor = Theme.Window;
            _split.Panel2.BackColor = Theme.Window;
            _split.Panel1.Controls.Add(_side);
            _split.Panel2.Controls.Add(editorPane);

            _status = new StatusBarControl();
            _status.Dock = DockStyle.Bottom;

            Controls.Add(_split);
            Controls.Add(_status);

            _autosave = new Timer();
            // Five seconds of silence by default; the settings window changes it.
            _autosave.Interval = _cfg.AutosaveSeconds * 1000;
            _autosave.Tick += delegate { SaveCurrent(true); };

            // Ctrl+wheel can step several sizes in one gesture; write the settings
            // once the wheel has stopped instead of once per notch.
            _fontSave = new Timer();
            _fontSave.Interval = 700;
            _fontSave.Tick += delegate { _fontSave.Stop(); _cfg.Save(); };

            KeyDown += OnFormKeyDown;

            ResumeLayout(false);
            PerformLayout();

            MonacoEditorHost editor = MonacoHost();
            if (editor != null)
            {
                editor.SetFont(_cfg.FontName, _cfg.FontSize);
                editor.SetLineNumbers(_cfg.MonacoLineNumbers);
            }
            UpdateCaretReadout();
            UpdateEditorTools();
        }

        // --------------------------------------------------------- editor modes

        private bool MonacoActive
        {
            get { return _monacoControl != null && !_monacoFailed; }
        }

        private MonacoEditorHost MonacoHost()
        {
            return _monacoControl as MonacoEditorHost;
        }

        private string CurrentText()
        {
            return _monacoText;
        }

        private int CurrentTextLength()
        {
            return CurrentText().Length;
        }

        private int CurrentSelectionStart()
        {
            return MonacoActive ? _monacoSelectionStart : 0;
        }

        private int CurrentSelectionLength()
        {
            return MonacoActive ? _monacoSelectionLength : 0;
        }

        /// <summary>Stores where the caret is in the open note before leaving it.</summary>
        private void RememberCaret()
        {
            if (_currentPath != null && MonacoActive)
            {
                _cfg.RememberCaret(_currentPath, CurrentSelectionStart());
            }
        }

        private void FocusEditor()
        {
            MonacoEditorHost host = MonacoHost();
            if (host != null)
            {
                host.FocusEditor(false);
            }
        }

        private void FocusEditorEnd()
        {
            MonacoEditorHost host = MonacoHost();
            if (host != null)
            {
                host.FocusEditor(true);
                host.Select(CurrentTextLength(), 0);
                _monacoSelectionStart = CurrentTextLength();
                _monacoSelectionLength = 0;
            }
        }

        private void FocusEditorStart()
        {
            MonacoEditorHost host = MonacoHost();
            if (host != null)
            {
                host.FocusEditor(false);
                host.Select(0, 0);
                _monacoSelectionStart = 0;
                _monacoSelectionLength = 0;
                _monacoLine = 1;
                _monacoColumn = 1;
            }
        }

        private void FocusFindBox()
        {
            if (_currentPath == null)
            {
                SetMessage("No note to search");
                return;
            }
            _find.FocusInput();
        }

        /// <summary>
        /// Ctrl+R opens the replace row. With the find box still empty the caret
        /// goes there first, so a term can be typed before the replacement; with a
        /// term already there (kept from the last note, or just searched) the
        /// caret goes to the replacement box.
        /// </summary>
        private void FocusReplaceBox()
        {
            if (_currentPath == null)
            {
                SetMessage("No note to replace in");
                return;
            }
            _replaceBar.Visible = true;
            if (_find.Query.Length == 0)
            {
                _find.FocusInput();
            }
            else
            {
                _replace.FocusInput();
            }
        }

        private void OnMatchCaseChanged()
        {
            _matchCase = _btnCase.Checked;
            string term = _find.Query;
            if (term.Length > 0 && _currentPath != null)
            {
                ShowFindResult(term, FindInNote(term, 0, true));
            }
        }

        /// <summary>
        /// Escape pressed in the editor clears the find and replace text, the
        /// highlights and the replace row, like Escape in the boxes themselves.
        /// A note switch leaves the caret in the editor with the search still
        /// active, so this is the shortcut that clears it from there.
        /// </summary>
        private void OnEscapeFromEditor()
        {
            if (_find.Query.Length == 0 && _replace.Query.Length == 0 && _findIndex < 0)
            {
                return;
            }
            ClearFindAndReplace();
        }

        private void FindNextShortcut()
        {
            if (_currentPath == null)
            {
                return;
            }
            if (_find.Query.Length == 0)
            {
                _find.FocusInput();
            }
            else
            {
                OnFindSubmit(this, EventArgs.Empty);
            }
        }

        private void WireMonacoHost(Control control)
        {
            MonacoEditorHost host = (MonacoEditorHost)control;
            host.TextChangedByUser += delegate { OnMonacoTextChanged(); };
            host.CaretMoved += OnMonacoCaretMoved;
            host.SaveRequested += delegate { OnMonacoSave(); };
            host.NewNoteRequested += delegate { NewNote(); };
            host.SearchNotesRequested += delegate { _search.FocusInput(); };
            host.FindInNoteRequested += delegate { FocusFindBox(); };
            host.ReplaceInNoteRequested += delegate { FocusReplaceBox(); };
            host.FindNextRequested += delegate { FindNextShortcut(); };
            host.ClearFindRequested += delegate { OnEscapeFromEditor(); };
            host.Replaced += OnMonacoReplaced;
            host.FontZoomRequested += OnEditorFontZoom;
            host.Failed += OnMonacoFailed;
            host.TextReplied += OnMonacoTextReplied;
            // No reply in time (the page stopped answering): carry on with the cached
            // text, exactly as if the reply had arrived with it.
            host.TextReplyTimedOut += delegate { OnMonacoTextReplied(null); };
        }

        /// <summary>
        /// Starts the one editor once. Program has already checked the WebView2
        /// and editor files, so the page loads without touching the build folder.
        /// </summary>
        private void StartEditor()
        {
            MonacoEditorHost host = MonacoHost();
            if (host == null || _monacoStarted)
            {
                return;
            }
            _monacoStarted = true;
            host.SetFont(_cfg.FontName, _cfg.FontSize);
            host.SetLineNumbers(_cfg.MonacoLineNumbers);
            host.Start();
        }

        private void OnMonacoTextChanged()
        {
            MonacoEditorHost host = MonacoHost();
            string text = host != null ? host.DocumentText : _monacoText;
            bool same = string.Equals(text, _monacoText, StringComparison.Ordinal);
            _monacoText = text;
            if (_loading || _currentPath == null)
            {
                return;
            }
            // A coalesced change can arrive after the text was already saved from
            // a text reply; identical text with nothing pending is not a new edit.
            if (same && !_dirty)
            {
                return;
            }
            _dirty = true;
            _autosave.Stop();
            _autosave.Start();
            RefreshWordCount();
            SetMessage("Unsaved changes");
        }

        private void OnMonacoCaretMoved(int line, int column, int start, int length)
        {
            _monacoLine = line > 0 ? line : 1;
            _monacoColumn = column > 0 ? column : 1;
            _monacoSelectionStart = start;
            _monacoSelectionLength = length;
            UpdateCaretReadout();
            _editorHost.Invalidate();
        }

        private void OnMonacoSave()
        {
            if (_currentPath == null)
            {
                return;
            }
            RequestSave(true);
        }

        /// <summary>
        /// Takes the page's own text before saving. The cached copy can be a
        /// coalesced change behind, and a note switch or close can arrive before the
        /// page's last change message, so save points ask the page (messages are
        /// ordered, so the reply is the editor's current text).
        /// </summary>
        private void RequestSave(bool report)
        {
            MonacoEditorHost host = MonacoHost();
            if (host != null && host.IsReady)
            {
                _saveAfterText = true;
                _saveReport = report;
                int request = host.RequestText();
                if (request != 0)
                {
                    return;
                }
                _saveAfterText = false;
            }
            SaveFromCache(report);
        }

        private void SaveFromCache(bool report)
        {
            if (!_dirty)
            {
                if (report)
                {
                    SetMessage("No changes to save");
                }
                SaveCurrent(false);
                return;
            }
            SaveCurrent(report);
        }

        /// <summary>The page's reply to <see cref="MonacoEditorHost.RequestText"/>.</summary>
        private void OnMonacoTextReplied(string text)
        {
            string openPath = _pendingOpenPath;
            bool save = _saveAfterText;
            bool report = _saveReport;
            bool close = _closeAfterText;
            _pendingOpenPath = null;
            _openTextRequest = 0;
            _saveAfterText = false;
            _saveReport = false;
            _closeAfterText = false;

            ApplyFreshText(text);

            if (openPath != null)
            {
                if (!OpenNoteNow(openPath))
                {
                    // The editor still holds the previous note; point the list back at it.
                    int previous = IndexOfPath(_currentPath);
                    if (previous >= 0)
                    {
                        _loading = true;
                        try
                        {
                            _list.SelectedIndex = previous;
                        }
                        finally
                        {
                            _loading = false;
                        }
                    }
                }
                return;
            }
            if (close)
            {
                _closeFlushed = true;
                Close();
                return;
            }
            if (save)
            {
                SaveFromCache(report);
            }
        }

        /// <summary>Accepts the page's text as the open note's current text.</summary>
        private void ApplyFreshText(string text)
        {
            if (text == null || string.Equals(text, _monacoText, StringComparison.Ordinal))
            {
                return;
            }
            _monacoText = text;
            if (!_loading && _currentPath != null)
            {
                _dirty = true;
            }
        }

        /// <summary>
        /// Monaco is the only editor now: a browser that cannot start leaves the
        /// user with nothing to type into, so say why and close instead of
        /// silently dropping into an editor that cannot keep up with large notes.
        /// </summary>
        private void OnMonacoFailed(string message)
        {
            _monacoFailed = true;
            if (_closing)
            {
                return;
            }
            MessageBox.Show(this,
                "The Monaco editor could not start." + Environment.NewLine + Environment.NewLine
                + message + Environment.NewLine + Environment.NewLine
                + "rNotes needs the Microsoft Edge WebView2 Runtime. Install it from Microsoft, then start rNotes again.",
                "rNotes", MessageBoxButtons.OK, MessageBoxIcon.Error);
            Close();
        }

        private static Icon LoadAppIcon()
        {
            try
            {
                using (Stream stream = typeof(MainForm).Assembly.GetManifestResourceStream("rNotes.app.ico"))
                {
                    return stream == null ? null : new Icon(stream, 32, 32);
                }
            }
            catch (ArgumentException)
            {
                return null;
            }
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                if (_settingsForm != null)
                {
                    _settingsForm.Dispose();
                    _settingsForm = null;
                }
                if (_tips != null)
                {
                    _tips.Dispose();
                }
                if (_autosave != null)
                {
                    _autosave.Stop();
                    _autosave.Dispose();
                }
                if (_fontSave != null)
                {
                    _fontSave.Stop();
                    _fontSave.Dispose();
                }
            }
            base.Dispose(disposing);
        }

        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            ApplyDarkTitleBar();
        }

        private void ApplyDarkTitleBar()
        {
            if (!IsHandleCreated)
            {
                return;
            }

            int on = 1;
            if (DwmSetWindowAttribute(Handle, 20, ref on, sizeof(int)) != 0)
            {
                DwmSetWindowAttribute(Handle, 19, ref on, sizeof(int));
            }

            // Windows 11 ignores the immersive flag when the system itself is in light
            // mode, so pin the caption colours as well (DWMWA_BORDER/CAPTION/TEXT = 34/35/36).
            int caption = ColorRef(Theme.Window);
            DwmSetWindowAttribute(Handle, 35, ref caption, sizeof(int));
            int border = ColorRef(Theme.Border);
            DwmSetWindowAttribute(Handle, 34, ref border, sizeof(int));
            int text = ColorRef(Color.FromArgb(224, 224, 224));
            DwmSetWindowAttribute(Handle, 36, ref text, sizeof(int));
        }

        private static int ColorRef(Color color)
        {
            return color.R | (color.G << 8) | (color.B << 16);
        }

        private void DrawEmptyState(object sender, PaintEventArgs e)
        {
            Rectangle area = ((Control)sender).ClientRectangle;
            string title = "No note selected";
            string hint = "Press + for a new note, or type in the search box";

            using (var titleFont = new Font("Segoe UI", 11.5f))
            using (var hintFont = new Font("Segoe UI", 9f))
            {
                Size titleSize = TextRenderer.MeasureText(title, titleFont);
                Size hintSize = TextRenderer.MeasureText(hint, hintFont);
                int total = titleSize.Height + 10 + hintSize.Height;
                int top = area.Top + (area.Height - total) / 2;

                TextRenderer.DrawText(e.Graphics, title, titleFont,
                    new Rectangle(area.Left, top, area.Width, titleSize.Height),
                    Theme.Muted, TextFormatFlags.HorizontalCenter | TextFormatFlags.Top | TextFormatFlags.NoPrefix);
                TextRenderer.DrawText(e.Graphics, hint, hintFont,
                    new Rectangle(area.Left, top + titleSize.Height + 10, area.Width, hintSize.Height),
                    Color.FromArgb(96, 95, 94), TextFormatFlags.HorizontalCenter | TextFormatFlags.Top | TextFormatFlags.NoPrefix);
            }
        }

        private void ShowEmptyState(bool show)
        {
            _emptyPanel.Visible = show;
            if (_monacoControl != null)
            {
                _monacoControl.Visible = !show && MonacoActive;
                if (_monacoControl.Visible)
                {
                    _monacoControl.BringToFront();
                }
            }
            if (show)
            {
                _emptyPanel.Bounds = _editorHost.ClientRectangle;
                _emptyPanel.BringToFront();
                _emptyPanel.Invalidate();
            }
        }

        protected override void OnShown(EventArgs e)
        {
            base.OnShown(e);

            ApplyDarkTitleBar();
            StartEditor();

            _split.Panel1MinSize = 140;
            _split.Panel2MinSize = 320;
            int max = ClientSize.Width - _split.SplitterWidth - _split.Panel2MinSize;
            int want = Math.Max(140, Math.Min(_cfg.SidebarWidth, Math.Max(140, max)));
            try
            {
                _split.SplitterDistance = want;
            }
            catch (ArgumentOutOfRangeException)
            {
                _split.SplitterDistance = 190;
            }

            if (_cfg.Maximized)
            {
                WindowState = FormWindowState.Maximized;
            }

            MigrateOldReadOnlyGuide();
            SeedFirstRun();
            // Trim whitespace before every first line, then move each note to the
            // file name its first line asks for. The map lets a renamed last note
            // still reopen below.
            IDictionary<string, string> renames = _store.NormalizeOnStartup();
            _cfg.RemapCarets(renames);
            try
            {
                _cfg.PruneCarets(_store.Paths());
            }
            catch (IOException)
            {
            }
            catch (UnauthorizedAccessException)
            {
            }
            SetMessage("");
            // Reopen the note that was open when the app last closed. ResolveLast
            // refuses anything outside this notes folder, so a copied portable
            // folder whose settings still point at the old location opens normally.
            string last = _cfg.LastNote;
            string renamedLast;
            if (!string.IsNullOrEmpty(last) && renames.TryGetValue(last, out renamedLast))
            {
                last = renamedLast;
            }
            RefreshList(null, _store.ResolveLast(last));
            if (_list.Items.Count > 0 && _list.SelectedIndex < 0)
            {
                _list.SelectedIndex = 0;
            }
            UpdateCaretReadout();
            UpdateEditorTools();
            SaveSettings();
            // Clicking a note moves focus into the editor; starting the app does the same.
            FocusEditor();
        }

        // ---------------------------------------------------------------- notes

        /// <summary>
        /// The guide used to be written read-only. Clearing that flag on an existing copy
        /// keeps it editable now that the feature is gone; the note itself is left as is.
        /// </summary>
        private void MigrateOldReadOnlyGuide()
        {
            string welcome = Path.Combine(_store.Folder, "Welcome.md");
            try
            {
                if (File.Exists(welcome) &&
                    (File.GetAttributes(welcome) & FileAttributes.ReadOnly) == FileAttributes.ReadOnly)
                {
                    NoteStore.SetReadOnly(welcome, false);
                }
            }
            catch (IOException)
            {
            }
            catch (UnauthorizedAccessException)
            {
            }
        }

        private void SeedFirstRun()
        {
            try
            {
                if (_store.Paths().Count > 0)
                {
                    return;
                }

                _store.CreateUnique(NoteStore.TitleFor(NoteStore.WelcomeText()), NoteStore.WelcomeText());
            }
            catch (IOException ex)
            {
                SetMessage("Could not create the welcome note: " + ex.Message);
            }
            catch (UnauthorizedAccessException ex)
            {
                SetMessage("Could not create the welcome note: " + ex.Message);
            }
        }

        private void RefreshList(string filter, string selectPath)
        {
            IList<string> paths;
            try
            {
                paths = _store.Paths();
            }
            catch (IOException ex)
            {
                SetMessage("Could not read the notes folder: " + ex.Message);
                return;
            }
            catch (UnauthorizedAccessException ex)
            {
                SetMessage("Could not read the notes folder: " + ex.Message);
                return;
            }

            string keepPath = selectPath ?? _currentPath;
            bool wasLoading = _loading;
            _loading = true;
            _list.BeginUpdate();
            try
            {
                _list.Items.Clear();
                bool hasFilter = !string.IsNullOrEmpty(filter);
                foreach (string path in paths)
                {
                    string title = NoteStore.Title(path);
                    if (hasFilter && title.IndexOf(filter, StringComparison.OrdinalIgnoreCase) < 0)
                    {
                        continue;
                    }
                    _list.Items.Add(new NoteItem(path));
                }
            }
            finally
            {
                _list.EndUpdate();
                _loading = wasLoading;
            }

            if (_list.Items.Count == 0)
            {
                _list.SelectedIndex = -1;
                UpdateCountReadout();
                return;
            }

            int index = IndexOfPath(keepPath);
            if (index < 0 && _currentPath == null)
            {
                index = 0;
            }
            if (index >= 0)
            {
                _list.SelectedIndex = index;
            }
            else
            {
                _list.ClearSelected();
            }
            UpdateCountReadout();
        }

        private int IndexOfPath(string path)
        {
            if (string.IsNullOrEmpty(path))
            {
                return -1;
            }
            for (int i = 0; i < _list.Items.Count; i++)
            {
                var item = _list.Items[i] as NoteItem;
                if (item != null && string.Equals(item.Path, path, StringComparison.OrdinalIgnoreCase))
                {
                    return i;
                }
            }
            return -1;
        }

        private void OnListSelectionChanged(object sender, EventArgs e)
        {
            if (_loading)
            {
                return;
            }
            var item = _list.SelectedItem as NoteItem;
            if (item == null)
            {
                return;
            }
            if (!OpenNote(item.Path))
            {
                // The editor still holds the previous note; point the list back at it.
                int previous = IndexOfPath(_currentPath);
                if (previous >= 0)
                {
                    _loading = true;
                    try
                    {
                        _list.SelectedIndex = previous;
                    }
                    finally
                    {
                        _loading = false;
                    }
                }
            }
        }

        private void OnListKeyDown(object sender, KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Enter)
            {
                FocusEditor();
                e.SuppressKeyPress = true;
            }
            else if (e.KeyCode == Keys.Delete && _list.SelectedItem != null)
            {
                DeleteNote();
                e.SuppressKeyPress = true;
            }
        }

        private bool OpenNote(string path)
        {
            if (path == null || string.Equals(path, _currentPath, StringComparison.OrdinalIgnoreCase))
            {
                return true;
            }

            // The page's own text is the truth for the outgoing note: ask for it
            // before switching so nothing typed just before the click is left out
            // of the save, and no older change message can land in the note that
            // opens next (the switch continues in OnMonacoTextReplied).
            MonacoEditorHost host = MonacoHost();
            if (host != null && host.IsReady)
            {
                _pendingOpenPath = path;
                _openTextRequest = host.RequestText();
                if (_openTextRequest != 0)
                {
                    return true;
                }
                _pendingOpenPath = null;
            }
            return OpenNoteNow(path);
        }

        private bool OpenNoteNow(string path)
        {
            bool atEnd = _openAtEnd;
            bool atStart = _openAtStart;
            string message = _openMessage;
            _openAtEnd = false;
            _openAtStart = false;
            _openMessage = null;

            if (path == null || string.Equals(path, _currentPath, StringComparison.OrdinalIgnoreCase))
            {
                return true;
            }

            RememberCaret();
            string outgoing = _currentPath;
            _renameWarning = null;
            if (!SaveCurrent(false, false))
            {
                SetMessage("Could not save " + NoteStore.Title(_currentPath) + ", so the note stays open");
                return false;
            }
            // Saving may have renamed the outgoing note, so the list has to be rebuilt
            // once the new note is open; otherwise its row would keep the old name.
            bool outgoingRenamed = !string.Equals(outgoing, _currentPath, StringComparison.Ordinal);

            // Read before moving _currentPath: binding the path first left the previous
            // note's text owned by the new file, so the next save overwrote it.
            string text;
            try
            {
                text = _store.Read(path);
            }
            catch (IOException ex)
            {
                SetMessage("Could not open note: " + ex.Message);
                return false;
            }
            catch (UnauthorizedAccessException ex)
            {
                SetMessage("Could not open note: " + ex.Message);
                return false;
            }

            _currentPath = path;
            UpdateEditorTools();

            int caret = Math.Max(0, Math.Min(_cfg.CaretFor(path), text.Length));
            _monacoText = text;
            _monacoSelectionStart = caret;
            _monacoSelectionLength = 0;
            int line;
            int column;
            LineAndColumn(text, caret, out line, out column);
            _monacoLine = line;
            _monacoColumn = column;

            _loading = true;
            try
            {
                MonacoEditorHost host = MonacoHost();
                if (host != null)
                {
                    host.SetText(text);
                    host.Select(caret, 0);
                }
            }
            finally
            {
                _loading = false;
            }

            _dirty = false;
            _autosave.Stop();
            _cfg.LastNote = path;
            _cfg.Save();

            ShowEmptyState(false);
            RefreshWordCount();
            UpdateTitle();
            if (outgoingRenamed)
            {
                RefreshList(_search.Query, _currentPath);
            }
            if (atEnd)
            {
                FocusEditorEnd();
            }
            else if (atStart)
            {
                FocusEditorStart();
            }
            UpdateCountReadout();
            ApplyFindOnOpen(message ?? _renameWarning ?? "");
            return true;
        }

        /// <summary>
        /// The find and replace text stays in its boxes when the note switches, so
        /// the same string can be searched for (or replaced) in the next note
        /// without retyping it. The new note is searched again from the top and its
        /// first match selected; the match count joins whatever message the switch
        /// already has (a created or reloaded note, for example).
        /// </summary>
        private void ApplyFindOnOpen(string baseMessage)
        {
            string term = _find.Query;
            if (term.Length == 0)
            {
                ClearFind();
                SetMessage(baseMessage);
                return;
            }

            int index = FindInNote(term, 0, true);
            _findIndex = index;
            MonacoEditorHost host = MonacoHost();
            if (host != null)
            {
                host.SetSearch(term, index, _matchCase);
            }
            string summary = MatchSummary(term, index);
            SetMessage(baseMessage.Length > 0 ? baseMessage + " · " + summary : summary);
        }

        /// <summary>The line and column the status bar shows for a caret offset.</summary>
        private static void LineAndColumn(string text, int caret, out int line, out int column)
        {
            line = 1;
            column = 1;
            if (text == null)
            {
                return;
            }
            int limit = Math.Max(0, Math.Min(caret, text.Length));
            for (int i = 0; i < limit; i++)
            {
                if (text[i] == '\n')
                {
                    line++;
                    column = 1;
                }
                else
                {
                    column++;
                }
            }
        }

        private void NewNote()
        {
            string path;
            try
            {
                // A new note is named after a fresh identity until its first line
                // gives it a name of its own.
                path = _store.CreateUnique("New Note - " + Guid.NewGuid().ToString(), null);
                _store.Write(path, NoteStore.TitleTemplate(NoteStore.Title(path)));
            }
            catch (IOException ex)
            {
                SetMessage("Could not create note: " + ex.Message);
                return;
            }
            catch (UnauthorizedAccessException ex)
            {
                SetMessage("Could not create note: " + ex.Message);
                return;
            }

            _search.Clear();
            _openAtEnd = true;
            _openMessage = "Created " + NoteStore.Title(path);
            RefreshList(null, path);
            _list.SelectedIndex = IndexOfPath(path);
            _list.Focus();
            OpenNote(path);
        }

        private void DeleteNote()
        {
            var item = _list.SelectedItem as NoteItem;
            if (item == null)
            {
                SetMessage("Nothing to delete");
                return;
            }

            DialogResult answer = MessageBox.Show(this,
                "Delete \"" + item.Title + "\"?\r\n\r\nThe file is removed from the notes folder.",
                "Delete note", MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2);
            if (answer != DialogResult.Yes)
            {
                return;
            }

            int index = _list.SelectedIndex;
            try
            {
                _store.Delete(item.Path);
            }
            catch (IOException ex)
            {
                SetMessage("Could not delete note: " + ex.Message);
                return;
            }
            catch (UnauthorizedAccessException ex)
            {
                SetMessage("Could not delete note: " + ex.Message);
                return;
            }

            if (string.Equals(item.Path, _currentPath, StringComparison.OrdinalIgnoreCase))
            {
                _cfg.ForgetCaret(item.Path);
                _currentPath = null;
                _dirty = false;
                _autosave.Stop();
                // The find text stays in its box: the next note that opens is
                // searched for the same string straight away.
                _findIndex = -1;
                UpdateEditorTools();
                _loading = true;
                try
                {
                    _monacoText = "";
                    _monacoLine = 1;
                    _monacoColumn = 1;
                    _monacoSelectionStart = 0;
                    _monacoSelectionLength = 0;
                    MonacoEditorHost host = MonacoHost();
                    if (host != null)
                    {
                        host.SetText("");
                    }
                }
                finally
                {
                    _loading = false;
                }
                _cfg.LastNote = "";
                _cfg.Save();
                Text = "rNotes";
                ShowEmptyState(true);
                RefreshWordCount();
                _openMessage = "Deleted " + item.Title;
            }

            RefreshList(_search.Query, _currentPath);
            if (_list.Items.Count > 0)
            {
                int next = Math.Min(index, _list.Items.Count - 1);
                _list.SelectedIndex = next;
                _list.Focus();
            }
            SetMessage("Deleted " + item.Title);
        }

        /// <summary>
        /// The guide is the note named after the welcome text ("Welcome to rNotes.md");
        /// a copy written by an older build is called "Welcome.md".
        /// </summary>
        private string FindWelcomeNote()
        {
            IList<string> paths;
            try
            {
                paths = _store.Paths();
            }
            catch (IOException)
            {
                return null;
            }
            catch (UnauthorizedAccessException)
            {
                return null;
            }

            foreach (string path in paths)
            {
                string title = NoteStore.Title(path);
                if (string.Equals(title, NoteStore.WelcomeTitle, StringComparison.OrdinalIgnoreCase) ||
                    string.Equals(title, "Welcome", StringComparison.OrdinalIgnoreCase))
                {
                    return path;
                }
            }
            return null;
        }

        private void ShowWelcomeNote()
        {
            string path = FindWelcomeNote();
            bool exists = path != null;

            if (exists)
            {
                DialogResult answer = MessageBox.Show(this,
                    "The welcome note already exists. Reloading it puts a fresh copy in its place, "
                    + "so any changes you made to that note are lost." + Environment.NewLine + Environment.NewLine
                    + "Reload it now?",
                    "Reload welcome note", MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2);
                if (answer != DialogResult.Yes)
                {
                    return;
                }
            }

            bool reloaded = exists;
            string text = NoteStore.WelcomeText();

            if (exists && string.Equals(path, _currentPath, StringComparison.OrdinalIgnoreCase))
            {
                // The guide is being replaced in place, so the pending edit must not be
                // written back over the fresh copy by the autosave or the note switch.
                _dirty = false;
                _autosave.Stop();
            }

            try
            {
                if (exists)
                {
                    // A copy written by an earlier build may carry the read-only flag.
                    if ((File.GetAttributes(path) & FileAttributes.ReadOnly) == FileAttributes.ReadOnly)
                    {
                        NoteStore.SetReadOnly(path, false);
                    }
                    _store.Write(path, text);
                    // An older guide is called Welcome.md; the first line names the file now.
                    path = _store.RenameToTitle(path, text, out _);
                }
                else
                {
                    path = _store.CreateUnique(NoteStore.TitleFor(text), text);
                }

                // If the welcome name is already taken, the file gets a number; the
                // first line has to carry that number too.
                string finalTitle = NoteStore.Title(path);
                if (!string.Equals(finalTitle, NoteStore.TitleFor(text), StringComparison.Ordinal))
                {
                    text = NoteStore.ReplaceFirstLine(text, NoteStore.FirstLineWithTitle(text, finalTitle));
                    _store.Write(path, text);
                }
            }
            catch (IOException ex)
            {
                SetMessage("Could not write the welcome note: " + ex.Message);
                return;
            }
            catch (UnauthorizedAccessException ex)
            {
                SetMessage("Could not write the welcome note: " + ex.Message);
                return;
            }

            _search.Clear();
            RefreshList(null, path);
            int index = IndexOfPath(path);
            if (index >= 0)
            {
                _list.SelectedIndex = index;
            }

            if (string.Equals(path, _currentPath, StringComparison.OrdinalIgnoreCase))
            {
                // The file changed underneath the open note; reload the editor from disk.
                string fresh = _store.Read(path);
                _loading = true;
                try
                {
                    _monacoText = fresh;
                    _monacoLine = 1;
                    _monacoColumn = 1;
                    _monacoSelectionStart = 0;
                    _monacoSelectionLength = 0;
                    MonacoEditorHost host = MonacoHost();
                    if (host != null)
                    {
                        host.SetText(fresh);
                        host.Select(0, 0);
                    }
                }
                finally
                {
                    _loading = false;
                }
                _cfg.RememberCaret(path, 0);
                _cfg.Save();
                _dirty = false;
                _autosave.Stop();
                ShowEmptyState(false);
                RefreshWordCount();
                UpdateTitle();
            }
            else
            {
                _openAtStart = true;
                _openMessage = reloaded ? "Welcome note reloaded" : "Welcome note created";
                OpenNote(path);
                return;
            }

            FocusEditorStart();
            ApplyFindOnOpen(reloaded ? "Welcome note reloaded" : "Welcome note created");
        }

        private void OnSearchSubmit(object sender, EventArgs e)
        {
            string query = _search.Query.Trim();
            if (query.Length == 0)
            {
                return;
            }

            if (_list.Items.Count > 0)
            {
                if (_list.SelectedIndex < 0)
                {
                    _list.SelectedIndex = 0;
                }
                _list.Focus();
                return;
            }

            string path;
            try
            {
                path = _store.CreateUnique(query, null);
                _store.Write(path, NoteStore.TitleTemplate(NoteStore.Title(path)));
            }
            catch (IOException ex)
            {
                SetMessage("Could not create note: " + ex.Message);
                return;
            }
            catch (UnauthorizedAccessException ex)
            {
                SetMessage("Could not create note: " + ex.Message);
                return;
            }
            _search.Clear();
            _openAtEnd = true;
            _openMessage = "Created " + NoteStore.Title(path);
            RefreshList(null, path);
            _list.SelectedIndex = IndexOfPath(path);
            OpenNote(path);
        }

        // ------------------------------------------------------------- saving

        /// <summary>
        /// Writes the open note and moves it to the file its first line names. A rename
        /// that fails is reported but does not fail the save: the text is already on
        /// disk under the old name.
        /// </summary>
        private bool SaveCurrent(bool report, bool refreshList = true)
        {
            if (_currentPath == null || !_dirty)
            {
                return true;
            }

            string text = CurrentText();
            try
            {
                _store.Write(_currentPath, text);
            }
            catch (IOException ex)
            {
                SetMessage("Save failed: " + ex.Message);
                return false;
            }
            catch (UnauthorizedAccessException ex)
            {
                SetMessage("Save failed: " + ex.Message);
                return false;
            }

            _dirty = false;
            _autosave.Stop();
            _cfg.RememberCaret(_currentPath, CurrentSelectionStart());

            _renameWarning = null;
            string renamedFrom = _currentPath;
            string renamedTo = null;
            bool numbered = false;
            try
            {
                renamedTo = _store.RenameToTitle(_currentPath, text, out numbered);
            }
            catch (IOException ex)
            {
                _renameWarning = "Saved, but the note could not be renamed: " + ex.Message;
            }
            catch (UnauthorizedAccessException ex)
            {
                _renameWarning = "Saved, but the note could not be renamed: " + ex.Message;
            }

            bool renamed = renamedTo != null && !string.Equals(renamedTo, _currentPath, StringComparison.Ordinal);
            if (renamed)
            {
                _cfg.MoveCaret(renamedFrom, renamedTo);
                _currentPath = renamedTo;
                _cfg.LastNote = renamedTo;
                if (numbered)
                {
                    text = ApplyNumberedFirstLine(renamedTo, text);
                }
                UpdateTitle();
                if (refreshList)
                {
                    // Rows are sorted by file name, so the note also moves in the list.
                    RefreshList(_search.Query, _currentPath);
                }
            }

            _cfg.RememberCaret(_currentPath, CurrentSelectionStart());
            _cfg.Save();

            if (_renameWarning != null)
            {
                SetMessage(_renameWarning);
            }
            else if (report)
            {
                SetMessage(renamed ? "Saved as " + NoteStore.Title(renamedTo) : "Saved " + DateTime.Now.ToString("HH:mm:ss"));
            }
            return true;
        }

        /// <summary>
        /// A note that had to take a numbered file name gets a matching first line,
        /// so the document and its file keep naming each other. The editor is updated
        /// in place, with the caret and selection shifted by the length the first
        /// line gained.
        /// </summary>
        private string ApplyNumberedFirstLine(string path, string text)
        {
            string finalTitle = NoteStore.Title(path);
            string updated = NoteStore.ReplaceFirstLine(text, NoteStore.FirstLineWithTitle(text, finalTitle));
            if (string.Equals(updated, text, StringComparison.Ordinal))
            {
                return text;
            }

            try
            {
                _store.Write(path, updated);
            }
            catch (IOException ex)
            {
                _renameWarning = "Saved, but the first line could not be updated: " + ex.Message;
                return text;
            }
            catch (UnauthorizedAccessException ex)
            {
                _renameWarning = "Saved, but the first line could not be updated: " + ex.Message;
                return text;
            }

            int end = text.IndexOfAny(new[] { '\r', '\n' });
            int length = end < 0 ? text.Length : end;
            int newEnd = updated.IndexOfAny(new[] { '\r', '\n' });
            string newFirst = newEnd < 0 ? updated : updated.Substring(0, newEnd);

            int selectionStart = CurrentSelectionStart();
            int selectionEnd = selectionStart + CurrentSelectionLength();

            int delta = newFirst.Length - length;
            int newStart = selectionStart >= length ? selectionStart + delta : Math.Min(selectionStart, newFirst.Length);
            int newEndSelection = selectionEnd >= length ? selectionEnd + delta : Math.Min(selectionEnd, newFirst.Length);
            newStart = Math.Max(0, Math.Min(updated.Length, newStart));
            newEndSelection = Math.Max(newStart, Math.Min(updated.Length, newEndSelection));

            _monacoText = updated;
            _monacoSelectionStart = newStart;
            _monacoSelectionLength = newEndSelection - newStart;
            MonacoEditorHost host = MonacoHost();
            if (host != null)
            {
                host.SetText(updated);
                host.Select(newStart, newEndSelection - newStart);
            }
            return updated;
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            // Take the editor's own text before the final save: a keystroke may
            // still be sitting in the page, or in a coalesced change on its way.
            bool flushed = _closeFlushed;
            _closeFlushed = false;
            if (!flushed && !_closing &&
                e.CloseReason != CloseReason.WindowsShutDown &&
                e.CloseReason != CloseReason.ApplicationExitCall)
            {
                MonacoEditorHost host = MonacoHost();
                if (host != null && host.IsReady)
                {
                    _closeAfterText = true;
                    if (host.RequestText() != 0)
                    {
                        e.Cancel = true;
                        return;
                    }
                    _closeAfterText = false;
                }
            }

            if (!SaveCurrent(false, false))
            {
                DialogResult answer = MessageBox.Show(this,
                    "This note could not be saved, so its changes would be lost:" + Environment.NewLine
                    + Environment.NewLine + _message + Environment.NewLine + Environment.NewLine
                    + "Close anyway?",
                    "Unsaved change", MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2);
                if (answer != DialogResult.Yes)
                {
                    e.Cancel = true;
                    return;
                }
            }

            _closing = true;
            SaveSettings();

            base.OnFormClosing(e);
        }

        private void SaveSettings()
        {
            RememberCaret();
            Rectangle bounds = WindowState == FormWindowState.Normal ? Bounds : RestoreBounds;
            _cfg.WindowWidth = ClientSize.Width;
            _cfg.WindowHeight = ClientSize.Height;
            _cfg.Left = bounds.Left;
            _cfg.Top = bounds.Top;
            _cfg.Maximized = WindowState == FormWindowState.Maximized;
            _cfg.SidebarWidth = _split.SplitterDistance;
            _cfg.LastNote = _currentPath ?? "";
            _cfg.Save();
        }

        // --------------------------------------------------------------- chrome

        private void ShowSettings()
        {
            MonacoEditorHost host = MonacoHost();
            if (host != null)
            {
                // A page that finishes loading while the settings window is open
                // must not pull the keyboard back into the editor.
                host.CancelPendingFocus();
            }

            if (_settingsForm == null)
            {
                _settingsForm = new SettingsForm(
                    _cfg.FontName, _cfg.FontSize, _cfg.MonacoLineNumbers, _cfg.AutosaveSeconds);
                _settingsForm.FontChosen = SetEditorFont;
                _settingsForm.LineNumbersChosen = SetMonacoLineNumbers;
                _settingsForm.AutosaveChosen = SetAutosaveSeconds;
            }
            else
            {
                _settingsForm.SetValues(
                    _cfg.FontName, _cfg.FontSize, _cfg.MonacoLineNumbers, _cfg.AutosaveSeconds);
            }

            if (_settingsForm.Visible)
            {
                _settingsForm.Activate();
                return;
            }

            // The window is reused and hidden, so WinForms' CenterParent only ran on
            // its first show. Center it on the main window's current bounds each time.
            CenterOnMain(_settingsForm);
            _settingsForm.Show(this);
        }

        private void SetEditorFont(string name, float size)
        {
            ApplyEditorFont(name, size, true);
        }

        /// <summary>
        /// Shows or hides Monaco's line numbers and records the pick. The setting
        /// is applied to the live editor when one exists and sent to the page at
        /// the next start otherwise.
        /// </summary>
        private void SetMonacoLineNumbers(bool show)
        {
            _cfg.MonacoLineNumbers = show;
            _cfg.Save();
            MonacoEditorHost host = MonacoHost();
            if (host != null)
            {
                host.SetLineNumbers(show);
            }
        }

        /// <summary>
        /// Records the autosave delay picked in the settings window and applies it
        /// at once. A pending autosave keeps its edit and starts its count again
        /// with the new delay, so the next write waits the time just chosen.
        /// </summary>
        private void SetAutosaveSeconds(int seconds)
        {
            if (seconds < 1)
            {
                return;
            }
            _cfg.AutosaveSeconds = seconds;
            _cfg.Save();
            bool pending = _autosave.Enabled;
            _autosave.Stop();
            _autosave.Interval = _cfg.AutosaveSeconds * 1000;
            if (pending)
            {
                _autosave.Start();
            }
        }

        /// <summary>
        /// Ctrl+wheel steps through the same sizes the settings window offers and
        /// leaves the choice in the settings file once the wheel stops.
        /// </summary>
        private void OnEditorFontZoom(int direction)
        {
            float size = SettingsForm.StepSize(_cfg.FontSize, direction);
            if (Math.Abs(size - _cfg.FontSize) < 0.001f)
            {
                return;
            }

            ApplyEditorFont(_cfg.FontName, size, false);
            SetMessage("Font size " + size.ToString("0.#", CultureInfo.InvariantCulture));
        }

        private void ApplyEditorFont(string name, float size, bool save)
        {
            _cfg.FontSize = size;

            // An unknown or uninstalled family falls back inside GDI+; record the
            // family that is really on screen so the settings file never names a
            // font the document is not using.
            _cfg.FontName = ResolveFontName(name, size);
            MonacoEditorHost host = MonacoHost();
            if (host != null)
            {
                host.SetFont(_cfg.FontName, size);
            }

            _fontSave.Stop();
            if (save)
            {
                _cfg.Save();
            }
            else
            {
                _fontSave.Start();
            }
            if (_settingsForm != null)
            {
                _settingsForm.SetValues(
                    _cfg.FontName, size, _cfg.MonacoLineNumbers, _cfg.AutosaveSeconds);
            }
        }

        private static string ResolveFontName(string name, float size)
        {
            try
            {
                using (var font = new Font(name, size))
                {
                    return font.FontFamily.Name;
                }
            }
            catch (ArgumentException)
            {
                using (var font = new Font(FontFamily.GenericSansSerif, size))
                {
                    return font.FontFamily.Name;
                }
            }
        }

        private void UpdateTitle()
        {
            if (_currentPath == null)
            {
                Text = "rNotes";
                return;
            }
            Text = "rNotes - " + NoteStore.Title(_currentPath);
        }

        private void UpdateCaretReadout()
        {
            if (_currentPath == null)
            {
                _status.RightText = "v" + AppInfo.ShortVersion;
                return;
            }

            int line = _monacoLine > 0 ? _monacoLine : 1;
            int column = _monacoColumn > 0 ? _monacoColumn : 1;
            string words = _wordCount == 1 ? "1 word" : _wordCount + " words";
            _status.RightText = line + ":" + column + "   ·   " + words + "      v" + AppInfo.ShortVersion;
        }

        private void RefreshWordCount()
        {
            _wordCount = _currentPath == null ? 0 : CountWords(CurrentText());
            UpdateCaretReadout();
        }

        /// <summary>Words are runs of non-space text that contain at least one letter or digit,
        /// so markdown furniture such as "===" or "---" is not counted.</summary>
        private static int CountWords(string text)
        {
            int words = 0;
            bool inWord = false;
            bool hasLetter = false;
            for (int i = 0; i < text.Length; i++)
            {
                char c = text[i];
                if (char.IsWhiteSpace(c))
                {
                    if (inWord && hasLetter)
                    {
                        words++;
                    }
                    inWord = false;
                    hasLetter = false;
                }
                else
                {
                    inWord = true;
                    if (char.IsLetterOrDigit(c))
                    {
                        hasLetter = true;
                    }
                }
            }
            if (inWord && hasLetter)
            {
                words++;
            }
            return words;
        }

        private void UpdateCountReadout()
        {
            UpdateStatusLeft();
        }

        private void SetMessage(string message)
        {
            _message = message ?? "";
            UpdateStatusLeft();
        }

        private void UpdateStatusLeft()
        {
            int count = _list != null ? _list.Items.Count : 0;
            string text = Theme.NoteCount(count);
            if (_message.Length > 0)
            {
                text += "   \u00B7   " + _message;
            }
            _status.LeftText = text;
        }

        // ------------------------------------------------------------- exports

        private void ExportNote(bool html)
        {
            if (_currentPath == null)
            {
                SetMessage("No note to export");
                return;
            }

            string title = NoteStore.Title(_currentPath);
            string extension = html ? ".html" : ".pdf";
            string path;
            bool overwrite = true;

            try
            {
                path = NoteExporter.SuggestPath(title, extension);
            }
            catch (Exception ex)
            {
                SetMessage("Could not export note: " + ex.Message);
                return;
            }

            if (File.Exists(path))
            {
                string alternative = NoteExporter.FreePath(path);
                using (var conflict = new ExportConflictForm(Path.GetFileName(path), Path.GetFileName(alternative)))
                {
                    CenterOnMain(conflict);
                    conflict.ShowDialog(this);
                    if (conflict.Choice == ExportOverwriteChoice.Cancel)
                    {
                        SetMessage("Export cancelled");
                        return;
                    }
                    if (conflict.Choice == ExportOverwriteChoice.KeepBoth)
                    {
                        path = alternative;
                        overwrite = false;
                    }
                }
            }

            using (var dialog = new ExportThemeForm())
            {
                CenterOnMain(dialog);
                if (dialog.ShowDialog(this) != DialogResult.OK)
                {
                    return;
                }

                bool dark = dialog.Dark;
                try
                {
                    string noteText = CurrentText();
                    string written = html
                        ? NoteExporter.ExportHtml(path, title, noteText, dark, overwrite)
                        : NoteExporter.ExportPdf(path, noteText, dark, overwrite);
                    SetMessage("Exported " + Path.GetFileName(written) + " to the exports folder (" +
                        (dark ? "dark" : "light") + ")");
                }
                catch (Exception ex)
                {
                    SetMessage("Could not export note: " + ex.Message);
                }
            }
        }

        /// <summary>Centres a dialog on the main window's current bounds.</summary>
        private void CenterOnMain(Form dialog)
        {
            Rectangle owner = Bounds;
            dialog.StartPosition = FormStartPosition.Manual;
            dialog.Location = new Point(
                owner.Left + (owner.Width - dialog.Width) / 2,
                owner.Top + (owner.Height - dialog.Height) / 2);
        }

        private void UpdateEditorTools()
        {
            bool hasNote = _currentPath != null;
            _btnExportHtml.Enabled = hasNote;
            _btnExportPdf.Enabled = hasNote;
            _find.Enabled = hasNote;
        }

        // ---------------------------------------------------------------- find

        private void OnFindQueryChanged(object sender, EventArgs e)
        {
            string term = _find.Query;
            if (term.Length == 0)
            {
                ClearFind();
                return;
            }
            if (_currentPath == null)
            {
                return;
            }
            ShowFindResult(term, FindInNote(term, 0, true));
        }

        private void OnFindSubmit(object sender, EventArgs e)
        {
            string term = _find.Query;
            if (term.Length == 0 || _currentPath == null)
            {
                return;
            }

            bool reverse = (Control.ModifierKeys & Keys.Shift) == Keys.Shift;
            int start;
            if (_findIndex < 0)
            {
                start = reverse ? CurrentTextLength() : 0;
            }
            else
            {
                start = reverse ? _findIndex - 1 : _findIndex + term.Length;
            }
            ShowFindResult(term, FindInNote(term, start, !reverse));
        }

        private void OnFindCancel(object sender, EventArgs e)
        {
            ClearFindAndReplace();
        }

        /// <summary>
        /// Clears the find and replace text (the X in each box clears only its own),
        /// the highlights and the replace row, and hands the keyboard back to the
        /// editor.
        /// </summary>
        private void ClearFindAndReplace()
        {
            _find.Clear();
            _replace.Clear();
            _replaceBar.Visible = false;
            ClearFind();
            FocusEditor();
        }

        /// <summary>Enter in the replace box: replace the current match, then find the next.</summary>
        private void OnReplaceSubmit(object sender, EventArgs e)
        {
            ReplaceOne();
        }

        private void ReplaceOne()
        {
            string term = _find.Query;
            if (term.Length == 0)
            {
                _find.FocusInput();
                return;
            }
            if (_currentPath == null)
            {
                return;
            }
            MonacoEditorHost host = MonacoHost();
            if (host == null || !host.IsReady)
            {
                return;
            }
            // The page edits its own model (so undo and the scroll position
            // survive), checks that the match is still at the offset, and answers
            // with the next match's offset and the count it replaced.
            host.Replace(term, _replace.Query, _findIndex, _matchCase);
        }

        private void ReplaceAll()
        {
            string term = _find.Query;
            if (term.Length == 0)
            {
                _find.FocusInput();
                return;
            }
            if (_currentPath == null)
            {
                return;
            }
            MonacoEditorHost host = MonacoHost();
            if (host == null || !host.IsReady)
            {
                return;
            }
            host.ReplaceAll(term, _replace.Query, _matchCase);
        }

        /// <summary>
        /// The page's reply to a replace: how many matches it replaced and the
        /// offset of the match now selected (-1 when none is left).
        /// </summary>
        private void OnMonacoReplaced(int count, int index, bool all)
        {
            string term = _find.Query;
            _findIndex = index;
            if (count == 0)
            {
                SetMessage(term.Length > 0 ? MatchSummary(term, index) : "");
                return;
            }
            if (all)
            {
                SetMessage(count == 1 ? "Replaced 1 match" : "Replaced " + count + " matches");
                return;
            }
            int remaining = term.Length > 0 ? CountMatches(term) : 0;
            string left = remaining == 0
                ? "no matches left"
                : (remaining == 1 ? "1 match left" : remaining + " matches left");
            SetMessage("Replaced 1 match · " + left);
        }

        /// <summary>
        /// Finds the next occurrence after <paramref name="start"/>, wrapping at the
        /// end of the note. The Match case button decides whether the comparison
        /// ignores case.
        /// </summary>
        private int FindInNote(string term, int start, bool forward)
        {
            string text = CurrentText();
            if (term.Length == 0 || text.Length == 0)
            {
                return -1;
            }
            StringComparison comparison = _matchCase
                ? StringComparison.Ordinal
                : StringComparison.OrdinalIgnoreCase;

            if (forward)
            {
                if (start < 0)
                {
                    start = 0;
                }
                if (start > text.Length)
                {
                    start = text.Length;
                }
                int index = text.IndexOf(term, start, comparison);
                if (index < 0 && start > 0)
                {
                    index = text.IndexOf(term, 0, comparison);
                }
                return index;
            }

            if (start >= text.Length)
            {
                start = text.Length - 1;
            }
            int reverseIndex = start < 0
                ? -1
                : text.LastIndexOf(term, start, comparison);
            if (reverseIndex < 0 && start < text.Length - 1)
            {
                reverseIndex = text.LastIndexOf(term, text.Length - 1, comparison);
            }
            return reverseIndex;
        }

        private void ShowFindResult(string term, int index)
        {
            _findIndex = index;
            MonacoEditorHost host = MonacoHost();
            if (host != null)
            {
                host.SetSearch(term, index, _matchCase);
            }
            SetMessage(MatchSummary(term, index));
        }

        /// <summary>The status line for a search: the count, or the no-match report.</summary>
        private string MatchSummary(string term, int index)
        {
            if (index < 0)
            {
                return "No matches for \"" + term + "\"";
            }
            int count = CountMatches(term);
            return count == 1 ? "1 match" : count + " matches";
        }

        private int CountMatches(string term)
        {
            string text = CurrentText();
            StringComparison comparison = _matchCase
                ? StringComparison.Ordinal
                : StringComparison.OrdinalIgnoreCase;
            int count = 0;
            int start = 0;
            while (term.Length > 0 && start <= text.Length - term.Length)
            {
                int index = text.IndexOf(term, start, comparison);
                if (index < 0)
                {
                    break;
                }
                count++;
                start = index + Math.Max(1, term.Length);
            }
            return count;
        }

        private void ClearFind()
        {
            _findIndex = -1;
            MonacoEditorHost host = MonacoHost();
            if (host != null)
            {
                host.ClearSearch();
            }
            if (_find.Query.Length == 0)
            {
                SetMessage("");
            }
        }

        private void OnFormKeyDown(object sender, KeyEventArgs e)
        {
            if (e.Control && e.KeyCode == Keys.N)
            {
                NewNote();
                e.SuppressKeyPress = true;
                e.Handled = true;
            }
            else if (e.Control && e.Shift && e.KeyCode == Keys.F)
            {
                _search.FocusInput();
                e.SuppressKeyPress = true;
                e.Handled = true;
            }
            else if (e.Control && e.KeyCode == Keys.F)
            {
                FocusFindBox();
                e.SuppressKeyPress = true;
                e.Handled = true;
            }
            else if (e.Control && e.KeyCode == Keys.R)
            {
                FocusReplaceBox();
                e.SuppressKeyPress = true;
                e.Handled = true;
            }
            else if (e.KeyCode == Keys.F3)
            {
                FindNextShortcut();
                e.SuppressKeyPress = true;
                e.Handled = true;
            }
            else if (e.Control && e.KeyCode == Keys.S)
            {
                RequestSave(true);
                e.SuppressKeyPress = true;
                e.Handled = true;
            }
        }
    }
}
