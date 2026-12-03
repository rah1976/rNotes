using System;
using System.Collections.Generic;
using System.Drawing;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace rNotes
{
    /// <summary>
    /// Word-wrapping markdown editor. The document itself is plain text; the colours
    /// are presentation only and are re-applied shortly after typing pauses.
    /// </summary>
    internal sealed class MarkdownEditor : RichTextBox
    {
        private const int WM_SETREDRAW = 0x000B;
        private const int EM_GETFIRSTVISIBLELINE = 0x00CE;
        private const int EM_LINESCROLL = 0x00B6;

        [DllImport("user32.dll", CharSet = CharSet.Auto)]
        private static extern IntPtr SendMessage(IntPtr hWnd, int msg, IntPtr wParam, IntPtr lParam);

        [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)]
        private static extern int SetWindowTheme(IntPtr hWnd, string subApp, string subIdList);

        private readonly Timer _idle;
        private readonly Dictionary<string, Font> _fonts = new Dictionary<string, Font>();
        private Font _baseFont;
        private bool _applying;
        private string _searchTerm = "";
        private int _searchCurrent = -1;

        public event EventHandler CaretMoved;

        /// <summary>+1 for a wheel notch up, -1 for a notch down, with Ctrl held.</summary>
        public event Action<int> FontZoomRequested;

        public MarkdownEditor()
        {
            BorderStyle = BorderStyle.None;
            BackColor = Theme.Editor;
            ForeColor = Theme.Text;
            WordWrap = true;
            ScrollBars = RichTextBoxScrollBars.Vertical;
            HideSelection = false;
            AcceptsTab = true;
            DetectUrls = false;
            ShortcutsEnabled = true;
            Font = new Font("Segoe UI", 11.5f);
            _baseFont = Font;

            _idle = new Timer();
            _idle.Interval = 180;
            _idle.Tick += OnIdleTick;
        }

        public Font BaseFont
        {
            get { return _baseFont; }
        }

        public void SetEditorFont(string family, float size)
        {
            Font font;
            try
            {
                font = new Font(family, size, FontStyle.Regular);
            }
            catch (ArgumentException)
            {
                font = new Font(FontFamily.GenericSansSerif, size, FontStyle.Regular);
            }

            Font previous = _baseFont;
            DisposeStyles();
            Font = font;
            if (!ReferenceEquals(Font, font))
            {
                // Control.Font keeps its existing object when the new font is equal in
                // value (same family, size and style), so the control is still using
                // `previous`; keep that one and drop the font that was never applied.
                font.Dispose();
                _baseFont = Font;
                ReformatNow();
                return;
            }
            _baseFont = font;
            if (previous != null && !ReferenceEquals(previous, font))
            {
                previous.Dispose();
            }
            ReformatNow();
        }

        private void DisposeStyles()
        {
            foreach (Font cached in _fonts.Values)
            {
                cached.Dispose();
            }
            _fonts.Clear();
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                _idle.Stop();
                _idle.Dispose();
                DisposeStyles();
                if (_baseFont != null)
                {
                    _baseFont.Dispose();
                    _baseFont = null;
                }
            }
            base.Dispose(disposing);
        }

        public void ReformatNow()
        {
            _idle.Stop();
            ApplyFormatting();
        }

        /// <summary>
        /// Paints every occurrence of the term in the document, with the current
        /// match stronger than the rest. An empty term clears the highlights.
        /// </summary>
        public void SetSearch(string term, int current)
        {
            _searchTerm = term ?? "";
            _searchCurrent = current;
            if (!IsHandleCreated)
            {
                return;
            }

            int selStart = SelectionStart;
            int selLength = SelectionLength;
            bool wasApplying = _applying;
            _applying = true;
            try
            {
                SelectAll();
                SelectionBackColor = BackColor;
                ApplySearchHighlights(Text);
            }
            finally
            {
                Select(selStart, selLength);
                _applying = wasApplying;
            }
        }

        private void ApplySearchHighlights(string text)
        {
            if (_searchTerm.Length == 0 || text.Length == 0)
            {
                return;
            }

            int start = 0;
            while (start <= text.Length - _searchTerm.Length)
            {
                int index = text.IndexOf(_searchTerm, start, StringComparison.OrdinalIgnoreCase);
                if (index < 0)
                {
                    break;
                }
                Select(index, _searchTerm.Length);
                SelectionBackColor = index == _searchCurrent ? Theme.SearchCurrent : Theme.SearchHighlight;
                start = index + Math.Max(1, _searchTerm.Length);
            }
        }

        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            ApplyDarkScrollbars();
        }

        /// <summary>Asks the scrollbar to draw in the dark theme on Windows 10 1809+.</summary>
        public void ApplyDarkScrollbars()
        {
            if (IsHandleCreated)
            {
                SetWindowTheme(Handle, "DarkMode_Explorer", null);
            }
        }

        protected override void OnTextChanged(EventArgs e)
        {
            base.OnTextChanged(e);
            if (_applying)
            {
                return;
            }

            _idle.Stop();
            _idle.Start();
        }

        protected override void OnSelectionChanged(EventArgs e)
        {
            base.OnSelectionChanged(e);
            if (_applying)
            {
                return;
            }
            EventHandler h = CaretMoved;
            if (h != null)
            {
                h(this, EventArgs.Empty);
            }
        }

        protected override void OnMouseWheel(MouseEventArgs e)
        {
            if ((ModifierKeys & Keys.Control) == Keys.Control)
            {
                Action<int> h = FontZoomRequested;
                if (h != null)
                {
                    h(e.Delta > 0 ? 1 : -1);
                }
                var handled = e as HandledMouseEventArgs;
                if (handled != null)
                {
                    handled.Handled = true;
                }
                return;
            }
            base.OnMouseWheel(e);
        }

        private void OnIdleTick(object sender, EventArgs e)
        {
            _idle.Stop();
            ApplyFormatting();
        }

        private Font StyleFont(float scale, FontStyle style)
        {
            float size = (float)Math.Round(_baseFont.Size * scale, 1);
            if (size < 6f)
            {
                size = 6f;
            }

            string key = size.ToString("0.0", CultureInfo.InvariantCulture) + "|" + (int)style;
            Font font;
            if (!_fonts.TryGetValue(key, out font))
            {
                font = new Font(_baseFont.FontFamily, size, style, GraphicsUnit.Point);
                _fonts[key] = font;
            }
            return font;
        }

        private void StyleRange(int start, int length, Font font, Color color)
        {
            if (length <= 0 || start < 0 || start >= TextLength)
            {
                return;
            }
            if (start + length > TextLength)
            {
                length = TextLength - start;
            }
            try
            {
                Select(start, length);
                SelectionFont = font;
                SelectionColor = color;
            }
            catch (ArgumentException)
            {
                // A range that has collapsed (the text changed mid-pass) is skipped.
            }
        }

        private void ApplyFormatting()
        {
            if (_applying || !IsHandleCreated)
            {
                return;
            }

            string text = Text;
            int selStart = SelectionStart;
            int selLength = SelectionLength;
            int topLine = SendMessage(Handle, EM_GETFIRSTVISIBLELINE, IntPtr.Zero, IntPtr.Zero).ToInt32();

            // Split into lines up front so heading detection can look at the next line.
            var starts = new List<int>();
            var lines = new List<string>();
            int p = 0;
            while (true)
            {
                int nl = text.IndexOf('\n', p);
                int end = nl < 0 ? text.Length : nl;
                string ln = text.Substring(p, end - p);
                if (ln.Length > 0 && ln[ln.Length - 1] == '\r')
                {
                    ln = ln.Substring(0, ln.Length - 1);
                }
                starts.Add(p);
                lines.Add(ln);
                if (nl < 0)
                {
                    break;
                }
                p = nl + 1;
            }

            _applying = true;
            SendMessage(Handle, WM_SETREDRAW, IntPtr.Zero, IntPtr.Zero);
            try
            {
                SelectAll();
                SelectionFont = _baseFont;
                SelectionColor = Theme.Text;
                SelectionBackColor = BackColor;

                bool inFence = false;
                for (int i = 0; i < lines.Count; i++)
                {
                    string line = lines[i];
                    int offset = starts[i];
                    string trimmed = line.Trim();

                    if (trimmed.StartsWith("```", StringComparison.Ordinal))
                    {
                        inFence = !inFence;
                        StyleRange(offset, line.Length, StyleFont(1f, FontStyle.Regular), Theme.CodeFg);
                        continue;
                    }
                    if (inFence)
                    {
                        StyleRange(offset, line.Length, StyleFont(1f, FontStyle.Regular), Theme.CodeFg);
                        continue;
                    }
                    if (trimmed.Length == 0)
                    {
                        continue;
                    }

                    // Setext underline ("====" / "----") dims; the line above it becomes the heading.
                    if (IsUnderline(trimmed, '=') || IsUnderline(trimmed, '-'))
                    {
                        StyleRange(offset, line.Length, StyleFont(1f, FontStyle.Regular), Theme.Setext);
                        continue;
                    }

                    bool nextIsEquals = i + 1 < lines.Count && IsUnderline(lines[i + 1].Trim(), '=');
                    bool nextIsDash = i + 1 < lines.Count && IsUnderline(lines[i + 1].Trim(), '-');
                    if (nextIsEquals)
                    {
                        StyleRange(offset, line.Length, StyleFont(1.8f, FontStyle.Bold), Theme.Heading);
                        continue;
                    }
                    if (nextIsDash)
                    {
                        StyleRange(offset, line.Length, StyleFont(1.45f, FontStyle.Bold), Theme.Heading);
                        continue;
                    }

                    if (trimmed[0] == '>')
                    {
                        StyleRange(offset, line.Length, StyleFont(1f, FontStyle.Italic), Theme.CodeFg);
                        continue;
                    }

                    int hashes = 0;
                    while (hashes < trimmed.Length && hashes < 6 && trimmed[hashes] == '#')
                    {
                        hashes++;
                    }
                    if (hashes > 0 && hashes < trimmed.Length && (trimmed[hashes] == ' ' || trimmed[hashes] == '\t'))
                    {
                        float scale = 1.8f;
                        if (hashes == 2) scale = 1.45f;
                        else if (hashes == 3) scale = 1.25f;
                        else if (hashes == 4) scale = 1.12f;
                        else if (hashes >= 5) scale = 1f;
                        StyleRange(offset, line.Length, StyleFont(scale, FontStyle.Bold), Theme.Heading);
                        continue;
                    }

                    int bullet = BulletLength(line);
                    if (bullet > 0)
                    {
                        StyleRange(offset, bullet, StyleFont(1f, FontStyle.Regular), Theme.Accent);
                    }

                    StyleInline(line, offset);
                }

                ApplySearchHighlights(text);
            }
            finally
            {
                Select(selStart, selLength);
                int nowTop = SendMessage(Handle, EM_GETFIRSTVISIBLELINE, IntPtr.Zero, IntPtr.Zero).ToInt32();
                if (nowTop != topLine)
                {
                    SendMessage(Handle, EM_LINESCROLL, IntPtr.Zero, (IntPtr)(topLine - nowTop));
                }
                SendMessage(Handle, WM_SETREDRAW, (IntPtr)1, IntPtr.Zero);
                _applying = false;
            }

            Invalidate();
        }

        private static bool IsUnderline(string trimmed, char c)
        {
            if (trimmed.Length < 2)
            {
                return false;
            }
            for (int i = 0; i < trimmed.Length; i++)
            {
                if (trimmed[i] != c)
                {
                    return false;
                }
            }
            return true;
        }

        private static int BulletLength(string line)
        {
            int i = 0;
            while (i < line.Length && (line[i] == ' ' || line[i] == '\t'))
            {
                i++;
            }
            if (i < line.Length && (line[i] == '-' || line[i] == '*' || line[i] == '+'))
            {
                int j = i + 1;
                while (j < line.Length && (line[j] == ' ' || line[j] == '\t'))
                {
                    j++;
                }
                return j > i + 1 && j < line.Length ? j : 0;
            }
            int digits = i;
            while (digits < line.Length && char.IsDigit(line[digits]))
            {
                digits++;
            }
            if (digits > i && digits < line.Length && line[digits] == '.')
            {
                int j = digits + 1;
                while (j < line.Length && (line[j] == ' ' || line[j] == '\t'))
                {
                    j++;
                }
                return j > digits + 1 && j < line.Length ? j : 0;
            }
            return 0;
        }

        private void StyleInline(string line, int offset)
        {
            int i = 0;
            while (i < line.Length)
            {
                char c = line[i];
                if (c == '`')
                {
                    int e = line.IndexOf('`', i + 1);
                    if (e > i + 1)
                    {
                        StyleRange(offset + i, e - i + 1, StyleFont(1f, FontStyle.Regular), Theme.InlineCode);
                        i = e + 1;
                        continue;
                    }
                }
                else if (c == '*' && i + 1 < line.Length && line[i + 1] == '*')
                {
                    int e = line.IndexOf("**", i + 2, StringComparison.Ordinal);
                    if (e > i + 2)
                    {
                        StyleRange(offset + i, e - i + 2, StyleFont(1f, FontStyle.Bold), Theme.BoldText);
                        i = e + 2;
                        continue;
                    }
                }
                else if (c == '*' || c == '_')
                {
                    int e = line.IndexOf(c, i + 1);
                    if (e > i + 1)
                    {
                        StyleRange(offset + i, e - i + 1, StyleFont(1f, FontStyle.Italic), Theme.Text);
                        i = e + 1;
                        continue;
                    }
                }
                else if (c == '[')
                {
                    int rb = line.IndexOf(']', i + 1);
                    if (rb > i + 1 && rb + 1 < line.Length && line[rb + 1] == '(')
                    {
                        int rp = line.IndexOf(')', rb + 2);
                        if (rp > rb)
                        {
                            StyleRange(offset + i, rp - i + 1, StyleFont(1f, FontStyle.Underline), Theme.Link);
                            i = rp + 1;
                            continue;
                        }
                    }
                }
                i++;
            }
        }

    }
}
