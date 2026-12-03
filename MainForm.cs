using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace rNotes
{
    internal sealed class MainForm : Form
    {
        private const int AutosaveMilliseconds = 10000;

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
        private readonly MarkdownEditor _editor;
        private readonly Panel _emptyPanel;
        private readonly Panel _editorToolbar;
        private readonly IconButton _btnExportHtml;
        private readonly IconButton _btnExportPdf;
        private readonly NoteSearchBox _find;
        private int _findIndex = -1;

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
        private bool _monacoFailed;
        private string _monacoFailureMessage;
        private bool _closing;

        private string _currentPath;
        private bool _loading;
        private bool _dirty;
        private int _wordCount;
        private string _message = "";
        private string _renameWarning;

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
            _tips.SetToolTip(_btnSettings, "Settings (font and size)");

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
            _editor = new MarkdownEditor();
            _editor.AccessibleName = "Note editor";
            _editor.AccessibleRole = AccessibleRole.Text;
            _editor.Dock = DockStyle.Fill;
            _editor.TextChanged += OnEditorTextChanged;
            _editor.FontZoomRequested += OnEditorFontZoom;
            _editor.CaretMoved += delegate { UpdateCaretReadout(); _editorHost.Invalidate(); };
            _editor.VScroll += delegate { _editorHost.Invalidate(); };
            _editor.HScroll += delegate { _editorHost.Invalidate(); };

            _editorHost = new Panel();
            _editorHost.Dock = DockStyle.Fill;
            _editorHost.BackColor = Theme.Window;
            _editorHost.Padding = new Padding(28, 16, 20, 10);
            _editorHost.Controls.Add(_editor);
            _editorHost.Paint += PaintEditorArea;

            // An opaque overlay rather than hiding the editor: a RichEdit HWND can be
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

            _find = new NoteSearchBox("Search in note");
            _find.AccessibleName = "Search in note";
            _find.AccessibleRole = AccessibleRole.Text;
            _find.Dock = DockStyle.Fill;
            _find.QueryChanged += OnFindQueryChanged;
            _find.Submit += OnFindSubmit;
            _find.CancelPressed += OnFindCancel;

            var findHost = new Panel();
            findHost.Dock = DockStyle.Right;
            findHost.Width = 250;
            findHost.Padding = new Padding(8, 6, 8, 6);
            findHost.BackColor = Theme.Window;
            findHost.Controls.Add(_find);

            _editorToolbar.Controls.Add(_btnExportHtml);
            _editorToolbar.Controls.Add(_btnExportPdf);
            _editorToolbar.Controls.Add(findHost);

            _tips.SetToolTip(_btnExportHtml, "Export note to HTML (exports folder)");
            _tips.SetToolTip(_btnExportPdf, "Export note to PDF (exports folder)");

            var editorPane = new Panel();
            editorPane.Dock = DockStyle.Fill;
            editorPane.BackColor = Theme.Window;
            editorPane.Controls.Add(_editorHost);
            editorPane.Controls.Add(_editorToolbar);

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
            _autosave.Interval = AutosaveMilliseconds;
            _autosave.Tick += delegate { SaveCurrent(true); };

            // Ctrl+wheel can step several sizes in one gesture; write the settings
            // once the wheel has stopped instead of once per notch.
            _fontSave = new Timer();
            _fontSave.Interval = 700;
            _fontSave.Tick += delegate { _fontSave.Stop(); _cfg.Save(); };

            KeyDown += OnFormKeyDown;

            ResumeLayout(false);
            PerformLayout();

            _editor.SetEditorFont(_cfg.FontName, _cfg.FontSize);
            // An unknown family in the settings file falls back to a default in the
            // editor; keep the family actually in use so the settings file never names
            // a font the document is not using.
            _cfg.FontName = _editor.BaseFont.Name;
            UpdateCaretReadout();
            UpdateEditorTools();
        }

        // --------------------------------------------------------- editor modes

        private bool MonacoActive
        {
            get { return _cfg.Editor == EditorMode.Monaco && _monacoControl != null; }
        }

        private MonacoEditorHost MonacoHost()
        {
            return _monacoControl as MonacoEditorHost;
        }

        private string CurrentText()
        {
            return MonacoActive ? _monacoText : _editor.Text;
        }

        private int CurrentTextLength()
        {
            return CurrentText().Length;
        }

        private int CurrentSelectionStart()
        {
            return MonacoActive ? _monacoSelectionStart : _editor.SelectionStart;
        }

        private int CurrentSelectionLength()
        {
            return MonacoActive ? _monacoSelectionLength : _editor.SelectionLength;
        }

        private void FocusEditor()
        {
            if (MonacoActive)
            {
                MonacoEditorHost host = MonacoHost();
                if (host != null)
                {
                    host.FocusEditor(false);
                }
                return;
            }
            _editor.Focus();
        }

        /// <summary>
        /// A RichEdit HWND is re-shown by the dock layout even after Visible=false,
        /// and while the WebView2 is active it would sit over the browser and take
        /// the clicks. Detach it instead; the text survives with the control.
        /// </summary>
        private void ShowBuiltInEditor(bool show)
        {
            if (show)
            {
                if (!_editorHost.Controls.Contains(_editor))
                {
                    _editorHost.Controls.Add(_editor);
                }
                _editor.Dock = DockStyle.Fill;
                _editor.Bounds = new Rectangle(0, 0, _editorHost.ClientSize.Width, _editorHost.ClientSize.Height);
                // The form-wide wait cursor used while Monaco starts propagates to
                // child controls; because the RichTextBox is detached at that moment
                // it keeps Cursor=WaitCursor when it comes back. Restore its own
                // cursor explicitly.
                _editor.UseWaitCursor = false;
                _editor.Cursor = Cursors.IBeam;
                _editor.Visible = true;
                _editor.BringToFront();
                return;
            }

            _editor.Visible = false;
            _editor.Dock = DockStyle.None;
            _editor.Bounds = Rectangle.Empty;
            if (_editorHost.Controls.Contains(_editor))
            {
                _editorHost.Controls.Remove(_editor);
            }
        }

        private void FocusEditorEnd()
        {
            if (MonacoActive)
            {
                MonacoEditorHost host = MonacoHost();
                if (host != null)
                {
                    host.FocusEditor(true);
                }
                return;
            }
            _editor.Focus();
            _editor.SelectionStart = _editor.TextLength;
            _editor.SelectionLength = 0;
        }

        private void FocusEditorStart()
        {
            if (MonacoActive)
            {
                MonacoEditorHost host = MonacoHost();
                if (host != null)
                {
                    host.FocusEditor(false);
                    host.Select(0, 0);
                }
                return;
            }
            _editor.Focus();
            _editor.SelectionStart = 0;
            _editor.SelectionLength = 0;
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

        /// <summary>
        /// Creates the WebView2 editor on first use. All WebView2-dependent code is
        /// kept in MonacoEditorHost, so a build whose folder lacks the WebView2
        /// assemblies still starts and edits notes with the built-in editor.
        /// </summary>
        private bool EnsureMonaco()
        {
            if (_monacoControl != null)
            {
                return true;
            }
            if (_monacoFailed)
            {
                return false;
            }

            UseWaitCursor = true;
            try
            {
                // The exe carries the WebView2 files; unpack them before any
                // WebView2 type is touched, then point the native loader at the
                // folder. Both steps stay inside this try so a read-only or
                // blocked folder falls back to the built-in editor.
                string assetError;
                if (!WebView2Assets.EnsureExtracted(out assetError))
                {
                    throw new IOException("the WebView2 files could not be unpacked: " + assetError);
                }
                WebView2Assets.ConfigureLoader();

                // Creation lives in its own method: when the WebView2 assemblies
                // are absent, the JIT failure happens inside this try and the app
                // falls back instead of dying on a missing type.
                Control host = CreateMonacoHost();
                _editorHost.Controls.Add(host);
                _monacoControl = host;
                WireMonacoHost(host);
                // The WebView2 is a separate HWND (airspace): the RichTextBox must
                // move out of both the paint order and the hit-test order, or the
                // user types into the invisible built-in editor underneath.
                ShowBuiltInEditor(false);
                _editorHost.Padding = new Padding(1);
                host.BringToFront();
                StartMonacoHost(host);
                return true;
            }
            catch (Exception ex)
            {
                _monacoFailed = true;
                string reason = (ex is FileNotFoundException || ex is TypeLoadException)
                    ? "the WebView2 files are missing in rNotes\\lib\\dlls"
                    : ex.Message;
                _monacoFailureMessage = "Monaco editor unavailable, using the built-in editor: " + reason;
                if (_monacoControl != null)
                {
                    _editorHost.Controls.Remove(_monacoControl);
                    _monacoControl.Dispose();
                    _monacoControl = null;
                }
                ShowBuiltInEditor(true);
                _editorHost.Padding = new Padding(28, 16, 20, 10);
                SetMessage(_monacoFailureMessage);
                return false;
            }
            finally
            {
                UseWaitCursor = false;
            }
        }

        private static Control CreateMonacoHost()
        {
            var host = new MonacoEditorHost();
            host.Dock = DockStyle.Fill;
            host.Visible = false;
            return host;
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
            host.FindNextRequested += delegate { FindNextShortcut(); };
            host.FontZoomRequested += OnEditorFontZoom;
            host.Failed += OnMonacoFailed;
        }

        private void StartMonacoHost(Control control)
        {
            MonacoEditorHost host = (MonacoEditorHost)control;
            host.SetFont(_cfg.FontName, _cfg.FontSize);
            host.SetLineNumbers(_cfg.MonacoLineNumbers);
            host.Start();
        }

        /// <summary>
        /// Switches the editing surface without losing the open text. The pick is
        /// written to rnotes.cfg immediately, so the next launch starts the same way.
        /// </summary>
        private void SetEditorMode(EditorMode mode)
        {
            if (mode == _cfg.Editor && (mode == EditorMode.BuiltIn || _monacoControl != null))
            {
                return;
            }

            string text = CurrentText();
            int selectionStart = CurrentSelectionStart();
            int selectionLength = CurrentSelectionLength();
            bool wasDirty = _dirty;
            string previousMessage = _message;

            if (mode == EditorMode.Monaco)
            {
                if (!EnsureMonaco())
                {
                    if (_settingsForm != null)
                    {
                        _settingsForm.SetValues(_cfg.FontName, _cfg.FontSize, _cfg.Editor, _cfg.MonacoLineNumbers);
                    }
                    return;
                }

                _cfg.Editor = EditorMode.Monaco;
                _cfg.Save();
                _monacoText = text;
                _monacoLine = 1;
                _monacoColumn = 1;
                _monacoSelectionStart = Math.Min(selectionStart, text.Length);
                _monacoSelectionLength = Math.Min(selectionLength, text.Length - _monacoSelectionStart);

                MonacoEditorHost host = MonacoHost();
                if (host != null)
                {
                    host.SetFont(_cfg.FontName, _cfg.FontSize);
                    host.SetText(text);
                    host.Select(_monacoSelectionStart, _monacoSelectionLength);
                }
                _editorHost.Padding = new Padding(1);
            }
            else
            {
                _cfg.Editor = EditorMode.BuiltIn;
                _cfg.Save();

                if (_monacoControl != null)
                {
                    _monacoControl.Visible = false;
                }
                _editorHost.Padding = new Padding(28, 16, 20, 10);

                bool wasLoading = _loading;
                _loading = true;
                try
                {
                    ShowBuiltInEditor(true);
                    _editor.Text = text;
                }
                finally
                {
                    _loading = wasLoading;
                }

                int start = Math.Max(0, Math.Min(selectionStart, _editor.TextLength));
                int length = Math.Max(0, Math.Min(selectionLength, _editor.TextLength - start));
                _editor.Select(start, length);
                _editor.ReformatNow();
                _editor.ClearUndo();
            }

            _editorHost.PerformLayout();
            if (MonacoActive)
            {
                ShowBuiltInEditor(false);
                if (_monacoControl != null)
                {
                    _monacoControl.Visible = _currentPath != null && !_emptyPanel.Visible;
                    _monacoControl.BringToFront();
                }
            }
            else
            {
                ShowBuiltInEditor(true);
            }
            if (_emptyPanel.Visible)
            {
                _emptyPanel.Bounds = _editorHost.ClientRectangle;
                _emptyPanel.BringToFront();
            }

            RefreshWordCount();
            UpdateCaretReadout();
            _editorHost.Invalidate();

            // Re-attaching the RichTextBox and restyling it raises TextChanged;
            // changing the surface does not change the document.
            _dirty = wasDirty;
            if (!wasDirty)
            {
                _autosave.Stop();
            }
            SetMessage(previousMessage);
        }

        private void OnMonacoTextChanged()
        {
            MonacoEditorHost host = MonacoHost();
            if (host != null)
            {
                _monacoText = host.DocumentText;
            }
            if (_loading || _currentPath == null)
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
            if (!_dirty)
            {
                SetMessage("No changes to save");
            }
            SaveCurrent(true);
        }

        /// <summary>
        /// A machine without the WebView2 Evergreen runtime (or a copied folder
        /// missing the two WebView2 assemblies) keeps working: the app falls back
        /// to the built-in editor and says why in the status bar.
        /// </summary>
        private void OnMonacoFailed(string message)
        {
            _monacoFailed = true;
            if (_closing)
            {
                return;
            }
            if (_cfg.Editor == EditorMode.Monaco)
            {
                string text = _monacoText;
                _cfg.Editor = EditorMode.BuiltIn;
                _cfg.Save();

                if (_monacoControl != null)
                {
                    _monacoControl.Visible = false;
                }
                _editorHost.Padding = new Padding(28, 16, 20, 10);

                bool wasLoading = _loading;
                _loading = true;
                try
                {
                    ShowBuiltInEditor(true);
                    _editor.Text = text;
                }
                finally
                {
                    _loading = wasLoading;
                }
                _editor.SelectionStart = Math.Min(_monacoSelectionStart, _editor.TextLength);
                _editor.SelectionLength = 0;
                _editor.ReformatNow();
                ShowEmptyState(_currentPath == null);
                RefreshWordCount();
                UpdateCaretReadout();
                _editorHost.PerformLayout();
                if (_settingsForm != null)
                {
                    _settingsForm.SetValues(_cfg.FontName, _cfg.FontSize, EditorMode.BuiltIn, _cfg.MonacoLineNumbers);
                }
            }
            _monacoFailureMessage = "Monaco editor unavailable, using the built-in editor: " + message;
            SetMessage(_monacoFailureMessage);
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
                // The built-in editor is detached while Monaco is active, so the
                // form's normal child disposal would miss it.
                if (_editor != null && _editor.Parent == null)
                {
                    _editor.Dispose();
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

        private void PaintEditorArea(object sender, PaintEventArgs e)
        {
            if (_currentPath != null)
            {
                DrawCaretMarker(e.Graphics);
            }
        }

        private void DrawCaretMarker(Graphics g)
        {
            if (MonacoActive || !_editor.Visible || _editor.TextLength == 0)
            {
                return;
            }

            Point caret = _editor.GetPositionFromCharIndex(_editor.SelectionStart);
            int top = _editor.Top + caret.Y;
            int height = Math.Max(10, _editor.Font.Height - 4);
            if (top + height < _editor.Top || top > _editor.Top + _editor.Height)
            {
                return;
            }

            g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
            using (GraphicsPath path = Theme.RoundedRect(new Rectangle(11, top + 1, 3, height), 1))
            using (var brush = new SolidBrush(Theme.Accent))
            {
                g.FillPath(brush, path);
            }
        }

        protected override void OnShown(EventArgs e)
        {
            base.OnShown(e);

            ApplyDarkTitleBar();
            _editor.ApplyDarkScrollbars();
            if (_cfg.Editor == EditorMode.Monaco && !EnsureMonaco())
            {
                _cfg.Editor = EditorMode.BuiltIn;
                _cfg.Save();
            }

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
            if (!string.IsNullOrEmpty(_monacoFailureMessage))
            {
                SetMessage(_monacoFailureMessage);
            }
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
            _find.Clear();
            ClearFind();
            UpdateEditorTools();
            _loading = true;
            try
            {
                if (MonacoActive)
                {
                    _monacoText = text;
                    _monacoLine = 1;
                    _monacoColumn = 1;
                    _monacoSelectionStart = 0;
                    _monacoSelectionLength = 0;
                    MonacoEditorHost host = MonacoHost();
                    if (host != null)
                    {
                        host.SetText(text);
                        host.Select(0, 0);
                    }
                }
                else
                {
                    _editor.Text = text;
                }
            }
            finally
            {
                _loading = false;
            }

            if (!MonacoActive)
            {
                _editor.SelectionStart = 0;
                _editor.SelectionLength = 0;
                _editor.ReformatNow();
                _editor.ClearUndo();
            }
            _dirty = false;
            _autosave.Stop();
            _cfg.LastNote = path;

            ShowEmptyState(false);
            RefreshWordCount();
            UpdateTitle();
            if (outgoingRenamed)
            {
                RefreshList(_search.Query, _currentPath);
            }
            SetMessage(_renameWarning ?? "");
            UpdateCountReadout();
            return true;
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
            RefreshList(null, path);
            _list.SelectedIndex = IndexOfPath(path);
            _list.Focus();
            OpenNote(path);
            FocusEditorEnd();
            SetMessage("Created " + NoteStore.Title(path));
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
                _currentPath = null;
                _dirty = false;
                _autosave.Stop();
                _find.Clear();
                ClearFind();
                UpdateEditorTools();
                _loading = true;
                try
                {
                    if (MonacoActive)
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
                    else
                    {
                        _editor.Text = "";
                    }
                }
                finally
                {
                    _loading = false;
                }
                if (!MonacoActive)
                {
                    _editor.ClearUndo();
                }
                Text = "rNotes";
                ShowEmptyState(true);
                RefreshWordCount();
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
                    if (MonacoActive)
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
                    else
                    {
                        _editor.Text = fresh;
                    }
                }
                finally
                {
                    _loading = false;
                }
                if (!MonacoActive)
                {
                    _editor.SelectionStart = 0;
                    _editor.SelectionLength = 0;
                    _editor.ReformatNow();
                    _editor.ClearUndo();
                }
                _dirty = false;
                _autosave.Stop();
                ShowEmptyState(false);
                RefreshWordCount();
                UpdateTitle();
            }
            else
            {
                OpenNote(path);
            }

            FocusEditorStart();
            SetMessage(reloaded ? "Welcome note reloaded" : "Welcome note created");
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
            RefreshList(null, path);
            _list.SelectedIndex = IndexOfPath(path);
            OpenNote(path);
            FocusEditorEnd();
            SetMessage("Created " + NoteStore.Title(path));
        }

        // ------------------------------------------------------------- saving

        private void OnEditorTextChanged(object sender, EventArgs e)
        {
            if (_loading || _currentPath == null)
            {
                return;
            }
            _dirty = true;
            _autosave.Stop();
            _autosave.Start();
            _editorHost.Invalidate();
            RefreshWordCount();
            SetMessage("Unsaved changes");
        }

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

            _renameWarning = null;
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

            if (MonacoActive)
            {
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

            bool wasLoading = _loading;
            _loading = true;
            try
            {
                _editor.Select(0, length);
                _editor.SelectedText = newFirst;
            }
            finally
            {
                _loading = wasLoading;
            }

            _editor.Select(newStart, newEndSelection - newStart);
            _editor.ReformatNow();
            return updated;
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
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
            if (_settingsForm == null)
            {
                _settingsForm = new SettingsForm(_cfg.FontName, _cfg.FontSize, _cfg.Editor, _cfg.MonacoLineNumbers);
                _settingsForm.FontChosen = SetEditorFont;
                _settingsForm.EditorChosen = SetEditorMode;
                _settingsForm.LineNumbersChosen = SetMonacoLineNumbers;
            }
            else
            {
                _settingsForm.SetValues(_cfg.FontName, _cfg.FontSize, _cfg.Editor, _cfg.MonacoLineNumbers);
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
        /// Shows or hides Monaco's line numbers and records the pick. The built-in
        /// editor has no line numbers, so the setting only affects Monaco; it is
        /// applied to the live editor when one exists and sent to the page at the
        /// next start otherwise.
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

            // Re-styling the document raises TextChanged; the note itself did not change.
            bool wasLoading = _loading;
            _loading = true;
            try
            {
                _editor.SetEditorFont(name, size);
            }
            finally
            {
                _loading = wasLoading;
            }

            // The editor may have fallen back to another family (a font that was
            // uninstalled, a broken name); the settings follow the font that is
            // really on screen.
            _cfg.FontName = _editor.BaseFont.Name;
            if (_monacoControl != null)
            {
                MonacoEditorHost host = MonacoHost();
                if (host != null)
                {
                    host.SetFont(_cfg.FontName, size);
                }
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
                _settingsForm.SetValues(_cfg.FontName, size, _cfg.Editor, _cfg.MonacoLineNumbers);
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

            int line;
            int column;
            if (MonacoActive)
            {
                line = _monacoLine;
                column = _monacoColumn;
            }
            else
            {
                int index = _editor.SelectionStart;
                line = _editor.GetLineFromCharIndex(index) + 1;
                int first = _editor.GetFirstCharIndexFromLine(line - 1);
                if (first < 0)
                {
                    first = 0;
                }
                column = index - first + 1;
            }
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
            ClearFind();
            FocusEditor();
        }

        /// <summary>
        /// Finds the next occurrence after <paramref name="start"/>, wrapping at the
        /// end of the note. The comparison ignores case.
        /// </summary>
        private int FindInNote(string term, int start, bool forward)
        {
            string text = CurrentText();
            if (term.Length == 0 || text.Length == 0)
            {
                return -1;
            }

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
                int index = text.IndexOf(term, start, StringComparison.OrdinalIgnoreCase);
                if (index < 0 && start > 0)
                {
                    index = text.IndexOf(term, 0, StringComparison.OrdinalIgnoreCase);
                }
                return index;
            }

            if (start >= text.Length)
            {
                start = text.Length - 1;
            }
            int reverseIndex = start < 0
                ? -1
                : text.LastIndexOf(term, start, StringComparison.OrdinalIgnoreCase);
            if (reverseIndex < 0 && start < text.Length - 1)
            {
                reverseIndex = text.LastIndexOf(term, text.Length - 1, StringComparison.OrdinalIgnoreCase);
            }
            return reverseIndex;
        }

        private void ShowFindResult(string term, int index)
        {
            _findIndex = index;
            if (index < 0)
            {
                if (MonacoActive)
                {
                    MonacoEditorHost host = MonacoHost();
                    if (host != null)
                    {
                        host.SetSearch(term, -1);
                    }
                }
                else
                {
                    _editor.SetSearch(term, -1);
                }
                SetMessage("No matches for \"" + term + "\"");
                return;
            }

            if (MonacoActive)
            {
                MonacoEditorHost host = MonacoHost();
                if (host != null)
                {
                    host.SetSearch(term, index);
                }
            }
            else
            {
                _editor.SetSearch(term, index);
                _editor.SelectionStart = index + term.Length;
                _editor.SelectionLength = 0;
                _editor.ScrollToCaret();
            }
            int count = CountMatches(term);
            SetMessage(count == 1 ? "1 match" : count + " matches");
        }

        private int CountMatches(string term)
        {
            string text = CurrentText();
            int count = 0;
            int start = 0;
            while (term.Length > 0 && start <= text.Length - term.Length)
            {
                int index = text.IndexOf(term, start, StringComparison.OrdinalIgnoreCase);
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
            if (MonacoActive)
            {
                MonacoEditorHost host = MonacoHost();
                if (host != null)
                {
                    host.ClearSearch();
                }
            }
            else
            {
                _editor.SetSearch("", -1);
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
                if (_currentPath == null)
                {
                    SetMessage("No note to search");
                }
                else
                {
                    _find.FocusInput();
                }
                e.SuppressKeyPress = true;
                e.Handled = true;
            }
            else if (e.Control && e.KeyCode == Keys.F)
            {
                _search.FocusInput();
                e.SuppressKeyPress = true;
                e.Handled = true;
            }
            else if (e.KeyCode == Keys.F3)
            {
                if (_currentPath != null)
                {
                    if (_find.Query.Length == 0)
                    {
                        _find.FocusInput();
                    }
                    else
                    {
                        OnFindSubmit(this, EventArgs.Empty);
                    }
                }
                e.SuppressKeyPress = true;
                e.Handled = true;
            }
            else if (e.Control && e.KeyCode == Keys.S)
            {
                if (!_dirty)
                {
                    SetMessage("No changes to save");
                }
                SaveCurrent(true);
                e.SuppressKeyPress = true;
                e.Handled = true;
            }
        }
    }
}
