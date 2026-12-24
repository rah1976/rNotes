using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace rNotes
{
    internal enum IconKind
    {
        NewNote,
        Search,
        Delete,
        Welcome,
        Settings,
        ExportHtml,
        ExportPdf
    }

    /// <summary>A flat toolbar button that paints its own glyph.</summary>
    internal sealed class IconButton : Control
    {
        private bool _hover;
        private bool _down;

        public IconKind Kind { get; private set; }

        public IconButton(IconKind kind)
        {
            Kind = kind;
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint |
                     ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            Size = new Size(28, 28);
            Cursor = Cursors.Hand;
            TabStop = false;
            BackColor = Theme.Window;
        }

        protected override void OnMouseEnter(EventArgs e)
        {
            _hover = true;
            Invalidate();
            base.OnMouseEnter(e);
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            _hover = false;
            _down = false;
            Invalidate();
            base.OnMouseLeave(e);
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            if (e.Button == MouseButtons.Left)
            {
                _down = true;
                Invalidate();
            }
            base.OnMouseDown(e);
        }

        protected override void OnMouseUp(MouseEventArgs e)
        {
            _down = false;
            Invalidate();
            base.OnMouseUp(e);
        }

        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space)
            {
                OnClick(EventArgs.Empty);
                e.Handled = true;
                e.SuppressKeyPress = true;
                return;
            }
            base.OnKeyDown(e);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.Clear(Theme.Window);

            if (Enabled && (_hover || _down))
            {
                using (GraphicsPath path = Theme.RoundedRect(new Rectangle(1, 1, Width - 2, Height - 2), 5))
                using (var brush = new SolidBrush(_down ? Theme.Border : Theme.Hover))
                {
                    g.FillPath(brush, path);
                }
            }

            Color fg = !Enabled ? Theme.Muted : (_hover ? Color.White : Theme.Text);
            float cx = Width / 2f;
            float cy = Height / 2f;
            using (var pen = new Pen(fg, 1.4f))
            {
                pen.StartCap = LineCap.Round;
                pen.EndCap = LineCap.Round;
                switch (Kind)
                {
                    case IconKind.NewNote:
                        g.DrawLine(pen, cx - 5f, cy, cx + 5f, cy);
                        g.DrawLine(pen, cx, cy - 5f, cx, cy + 5f);
                        break;

                    case IconKind.Search:
                        g.DrawEllipse(pen, cx - 6f, cy - 6.5f, 8.5f, 8.5f);
                        g.DrawLine(pen, cx + 2.2f, cy + 2.2f, cx + 6f, cy + 6f);
                        break;

                    case IconKind.Welcome:
                        // a small open book: two covers either side of the spine
                        g.DrawLine(pen, cx, cy - 4.5f, cx, cy + 5f);
                        g.DrawLine(pen, cx - 6.5f, cy - 3.5f, cx - 6.5f, cy + 5.5f);
                        g.DrawLine(pen, cx + 6.5f, cy - 3.5f, cx + 6.5f, cy + 5.5f);
                        g.DrawLine(pen, cx - 6.5f, cy - 3.5f, cx - 0.6f, cy - 5.2f);
                        g.DrawLine(pen, cx + 6.5f, cy - 3.5f, cx + 0.6f, cy - 5.2f);
                        g.DrawLine(pen, cx - 6.5f, cy + 5.5f, cx - 0.6f, cy + 4f);
                        g.DrawLine(pen, cx + 6.5f, cy + 5.5f, cx + 0.6f, cy + 4f);
                        g.DrawLine(pen, cx - 4.5f, cy - 1.5f, cx - 1.6f, cy - 2.2f);
                        g.DrawLine(pen, cx + 4.5f, cy - 1.5f, cx + 1.6f, cy - 2.2f);
                        break;

                    case IconKind.Delete:
                        g.DrawLine(pen, cx - 5.5f, cy - 4.5f, cx + 5.5f, cy - 4.5f);
                        g.DrawLine(pen, cx - 2f, cy - 7f, cx + 2f, cy - 7f);
                        g.DrawLine(pen, cx - 2f, cy - 7f, cx - 2f, cy - 4.5f);
                        g.DrawLine(pen, cx + 2f, cy - 7f, cx + 2f, cy - 4.5f);
                        g.DrawLine(pen, cx - 4f, cy - 4.5f, cx - 3.2f, cy + 6.5f);
                        g.DrawLine(pen, cx + 4f, cy - 4.5f, cx + 3.2f, cy + 6.5f);
                        g.DrawLine(pen, cx - 3.2f, cy + 6.5f, cx + 3.2f, cy + 6.5f);
                        g.DrawLine(pen, cx, cy - 1.5f, cx, cy + 4.5f);
                        break;

                    case IconKind.Settings:
                        // a gear: inner and outer ring with eight teeth
                        g.DrawEllipse(pen, cx - 5f, cy - 5f, 10f, 10f);
                        g.DrawEllipse(pen, cx - 1.8f, cy - 1.8f, 3.6f, 3.6f);
                        for (int angle = 0; angle < 360; angle += 45)
                        {
                            double rad = angle * Math.PI / 180.0;
                            float dx = (float)Math.Cos(rad);
                            float dy = (float)Math.Sin(rad);
                            g.DrawLine(pen, cx + dx * 5f, cy + dy * 5f, cx + dx * 7f, cy + dy * 7f);
                        }
                        break;

                    case IconKind.ExportHtml:
                        // </> - the note leaves as a web page
                        g.DrawLine(pen, cx - 2f, cy - 5f, cx - 7f, cy);
                        g.DrawLine(pen, cx - 7f, cy, cx - 2f, cy + 5f);
                        g.DrawLine(pen, cx + 2f, cy - 5f, cx + 7f, cy);
                        g.DrawLine(pen, cx + 7f, cy, cx + 2f, cy + 5f);
                        g.DrawLine(pen, cx + 1.5f, cy - 6.5f, cx - 1.5f, cy + 6.5f);
                        break;

                    case IconKind.ExportPdf:
                        // a page with a downward arrow
                        g.DrawRectangle(pen, cx - 7f, cy - 7f, 9f, 12f);
                        g.DrawLine(pen, cx - 5f, cy - 4f, cx, cy - 4f);
                        g.DrawLine(pen, cx - 5f, cy - 1f, cx, cy - 1f);
                        g.DrawLine(pen, cx + 4f, cy - 2f, cx + 4f, cy + 6f);
                        g.DrawLine(pen, cx + 1f, cy + 3f, cx + 4f, cy + 6f);
                        g.DrawLine(pen, cx + 7f, cy + 3f, cx + 4f, cy + 6f);
                        break;
                }
            }
        }
    }

    /// <summary>Rounded search field with a native cue banner and a magnifier glyph.</summary>
    internal sealed class NoteSearchBox : Control
    {
        private const int EM_SETCUEBANNER = 0x1501;
        private const int EM_GETCUEBANNER = 0x1502;

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern IntPtr SendMessage(IntPtr hWnd, int msg, IntPtr wParam, string lParam);

        private readonly TextBox _box;
        private readonly Font _italicFont = new Font("Segoe UI", 9.75f, FontStyle.Italic);
        private readonly Font _regularFont = new Font("Segoe UI", 9.75f, FontStyle.Regular);
        private readonly string _cue;
        private bool _focused;
        private bool _clearHot;

        public event EventHandler QueryChanged;
        public event EventHandler Submit;
        public event EventHandler CancelPressed;

        public string Query
        {
            get { return _box.Text; }
        }

        private void UpdateBoxFont()
        {
            Font wanted = _box.TextLength == 0 ? _italicFont : _regularFont;
            if (!ReferenceEquals(_box.Font, wanted))
            {
                _box.Font = wanted;
                _box.BackColor = Theme.Window;
                _box.ForeColor = Theme.Text;
            }
            UpdateBoxLayout();
            Invalidate();
        }

        private Rectangle ClearBounds
        {
            get { return new Rectangle(Width - 28, 0, 28, Height); }
        }

        /// <summary>
        /// The text box leaves room for the clear X only when there is text to clear.
        /// An empty box keeps its full width so the longer cue text still fits.
        /// </summary>
        private void UpdateBoxLayout()
        {
            if (_box == null)
            {
                return;
            }
            int h = _box.PreferredHeight;
            int right = _box.TextLength == 0 ? 10 : 30;
            _box.SetBounds(30, Math.Max(2, (Height - h) / 2), Math.Max(10, Width - 30 - right), h);
        }

        public NoteSearchBox()
            : this("Search or create note")
        {
        }

        public NoteSearchBox(string cue)
        {
            _cue = string.IsNullOrEmpty(cue) ? "Search" : cue;
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint |
                     ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            Height = 28;
            BackColor = Theme.Window;

            _box = new TextBox();
            _box.BorderStyle = BorderStyle.None;
            _box.AccessibleName = _cue;
            _box.BackColor = Theme.Window;
            _box.ForeColor = Theme.Text;
            _box.Font = _italicFont;
            _box.TextChanged += delegate
            {
                UpdateBoxFont();
                EventHandler h = QueryChanged;
                if (h != null) h(this, EventArgs.Empty);
            };
            _box.GotFocus += delegate { _focused = true; Invalidate(); };
            _box.LostFocus += delegate { _focused = false; Invalidate(); };
            _box.KeyDown += OnBoxKeyDown;
            _box.HandleCreated += delegate
            {
                SendMessage(_box.Handle, EM_SETCUEBANNER, (IntPtr)1, _cue);
            };
            Controls.Add(_box);
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                _italicFont.Dispose();
                _regularFont.Dispose();
            }
            base.Dispose(disposing);
        }

        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            if (_box.IsHandleCreated)
            {
                SendMessage(_box.Handle, EM_SETCUEBANNER, (IntPtr)1, _cue);
            }
        }

        protected override void OnCreateControl()
        {
            base.OnCreateControl();
            if (_box.IsHandleCreated)
            {
                SendMessage(_box.Handle, EM_SETCUEBANNER, (IntPtr)1, _cue);
            }
        }

        private void OnBoxKeyDown(object sender, KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Enter)
            {
                EventHandler h = Submit;
                if (h != null) h(this, EventArgs.Empty);
                e.SuppressKeyPress = true;
            }
            else if (e.KeyCode == Keys.Escape)
            {
                if (_box.TextLength > 0)
                {
                    _box.Clear();
                }
                EventHandler h = CancelPressed;
                if (h != null) h(this, EventArgs.Empty);
                e.SuppressKeyPress = true;
            }
        }

        public void Clear()
        {
            _box.Clear();
            Invalidate();
        }

        public void FocusInput()
        {
            _box.Focus();
            _box.SelectAll();
        }

        protected override void OnResize(EventArgs e)
        {
            base.OnResize(e);
            UpdateBoxLayout();
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            bool hot = Enabled && _box.TextLength > 0 && ClearBounds.Contains(e.Location);
            if (hot != _clearHot)
            {
                _clearHot = hot;
                Invalidate(ClearBounds);
            }
            Cursor = hot ? Cursors.Hand : Cursors.Default;
            base.OnMouseMove(e);
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            base.OnMouseLeave(e);
            if (_clearHot)
            {
                _clearHot = false;
                Cursor = Cursors.Default;
                Invalidate(ClearBounds);
            }
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            if (e.Button == MouseButtons.Left && Enabled &&
                _box.TextLength > 0 && ClearBounds.Contains(e.Location))
            {
                _box.Clear();
                _box.Focus();
                Invalidate();
                return;
            }
            base.OnMouseDown(e);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.Clear(Theme.Window);

            var rect = new Rectangle(0, 0, Width - 1, Height - 1);
            using (GraphicsPath path = Theme.RoundedRect(rect, 5))
            {
                using (var fill = new SolidBrush(Theme.Field))
                {
                    g.FillPath(fill, path);
                }
                using (var pen = new Pen(_focused ? Theme.BorderStrong : Theme.Border))
                {
                    g.DrawPath(pen, path);
                }
            }

            using (var pen = new Pen(Theme.Muted, 1.3f))
            {
                pen.StartCap = LineCap.Round;
                pen.EndCap = LineCap.Round;
                float cy = Height / 2f;
                g.DrawEllipse(pen, 10f, cy - 4.7f, 7f, 7f);
                g.DrawLine(pen, 16f, cy + 1.6f, 18.5f, cy + 4f);
            }

            if (Enabled && _box.TextLength > 0)
            {
                using (var pen = new Pen(_clearHot ? Theme.Text : Theme.Muted, 1.3f))
                {
                    pen.StartCap = LineCap.Round;
                    pen.EndCap = LineCap.Round;
                    float x = Width - 15f;
                    float y = Height / 2f;
                    g.DrawLine(pen, x - 3.5f, y - 3.5f, x + 3.5f, y + 3.5f);
                    g.DrawLine(pen, x + 3.5f, y - 3.5f, x - 3.5f, y + 3.5f);
                }
            }
        }
    }

    /// <summary>Owner-drawn note list with the orange selection bar from the reference.</summary>
    internal sealed class NoteListBox : ListBox
    {
        private const int WM_ERASEBKGND = 0x0014;

        [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)]
        private static extern int SetWindowTheme(IntPtr hWnd, string subApp, string subIdList);

        private int _hot = -1;

        public NoteListBox()
        {
            DrawMode = DrawMode.OwnerDrawFixed;
            ItemHeight = 22;
            BorderStyle = BorderStyle.None;
            BackColor = Theme.Window;
            ForeColor = Theme.Text;
            IntegralHeight = false;
            Font = new Font("Segoe UI", 9.75f);
            TabStop = true;
            SetStyle(ControlStyles.OptimizedDoubleBuffer | ControlStyles.AllPaintingInWmPaint, true);
        }

        /// <summary>
        /// The list cannot double buffer itself: the native control erases its whole
        /// background in one message and draws the rows in the next, so a repaint
        /// flashes the orange selection bar back to the window colour. Every row
        /// paints itself opaque, so only the strip under the last row needs erasing.
        /// </summary>
        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            // Without this the list draws the stock light scrollbar as soon as the
            // notes outgrow the panel.
            SetWindowTheme(Handle, "DarkMode_Explorer", null);
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == WM_ERASEBKGND)
            {
                FillBelowRows(m.WParam);
                m.Result = (IntPtr)1;
                return;
            }
            base.WndProc(ref m);
        }

        private void FillBelowRows(IntPtr hdc)
        {
            int visible = (ClientSize.Height + ItemHeight - 1) / ItemHeight;
            int shown = Math.Max(0, Math.Min(Items.Count - TopIndex, visible));
            int bottom = shown * ItemHeight;
            if (bottom >= ClientSize.Height)
            {
                return;
            }
            using (Graphics g = Graphics.FromHdc(hdc))
            using (var brush = new SolidBrush(BackColor))
            {
                g.FillRectangle(brush, 0, bottom, ClientSize.Width, ClientSize.Height - bottom);
            }
        }

        /// <summary>Repainting just the rows whose colour changed keeps the rest of the
        /// list, including the selection bar, untouched.</summary>
        private void InvalidateRow(int index)
        {
            if (index < 0 || index >= Items.Count)
            {
                return;
            }
            Rectangle row = GetItemRectangle(index);
            if (!row.IsEmpty)
            {
                Invalidate(row, false);
            }
        }

        protected override void OnDrawItem(DrawItemEventArgs e)
        {
            if (e.Index < 0 || e.Index >= Items.Count)
            {
                return;
            }

            Rectangle r = e.Bounds;
            bool selected = (e.State & DrawItemState.Selected) == DrawItemState.Selected;
            Color back = selected ? Theme.Accent : (e.Index == _hot ? Theme.Hover : Theme.Window);
            using (var brush = new SolidBrush(back))
            {
                e.Graphics.FillRectangle(brush, r);
            }

            var item = Items[e.Index] as NoteItem;
            string title = item != null ? item.Title : Items[e.Index].ToString();
            Color fg = selected ? Color.FromArgb(18, 16, 15) : Theme.Text;
            DrawPageGlyph(e.Graphics, new Rectangle(r.Left + 9, r.Top + 5, 10, 12), selected ? Color.FromArgb(70, 25, 5) : Theme.Muted);
            TextRenderer.DrawText(e.Graphics, title, Font,
                new Rectangle(r.Left + 26, r.Top, r.Width - 32, r.Height), fg,
                TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        }

        private static void DrawPageGlyph(Graphics g, Rectangle r, Color color)
        {
            using (var pen = new Pen(color, 1f))
            {
                g.DrawRectangle(pen, r.Left, r.Top, r.Width - 1, r.Height - 1);
                g.DrawLine(pen, r.Left + 2, r.Top + 4, r.Right - 3, r.Top + 4);
                g.DrawLine(pen, r.Left + 2, r.Top + 7, r.Right - 3, r.Top + 7);
                g.DrawLine(pen, r.Left + 2, r.Top + 10, r.Right - 5, r.Top + 10);
            }
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            int idx = IndexFromPoint(e.Location);
            if (idx != _hot)
            {
                int previous = _hot;
                _hot = idx;
                InvalidateRow(previous);
                InvalidateRow(idx);
            }
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            base.OnMouseLeave(e);
            if (_hot != -1)
            {
                int previous = _hot;
                _hot = -1;
                InvalidateRow(previous);
            }
        }
    }

    /// <summary>A small dark pill button used by the settings window.</summary>
    internal sealed class PillButton : Control
    {
        private bool _hover;
        private bool _down;

        public bool ShowGlyph { get; set; }

        public PillButton()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint |
                     ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            Height = 24;
            Cursor = Cursors.Hand;
            TabStop = false;
            ShowGlyph = true;
            BackColor = Theme.Window;
            Font = Theme.PillFont;
        }

        protected override void OnTextChanged(EventArgs e)
        {
            base.OnTextChanged(e);
            Invalidate();
        }

        protected override void OnMouseEnter(EventArgs e)
        {
            _hover = true;
            Invalidate();
            base.OnMouseEnter(e);
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            _hover = false;
            _down = false;
            Invalidate();
            base.OnMouseLeave(e);
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            if (e.Button == MouseButtons.Left)
            {
                _down = true;
                Invalidate();
            }
            base.OnMouseDown(e);
        }

        protected override void OnMouseUp(MouseEventArgs e)
        {
            _down = false;
            Invalidate();
            base.OnMouseUp(e);
        }

        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space)
            {
                OnClick(EventArgs.Empty);
                e.Handled = true;
                e.SuppressKeyPress = true;
                return;
            }
            base.OnKeyDown(e);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.Clear(Theme.Window);

            var rect = new Rectangle(0, 0, Width - 1, Height - 1);
            using (GraphicsPath path = Theme.RoundedRect(rect, 5))
            {
                using (var fill = new SolidBrush(_down ? Theme.Border : (_hover ? Theme.Hover : Theme.Field)))
                {
                    g.FillPath(fill, path);
                }
                using (var pen = new Pen(_hover ? Theme.BorderStrong : Theme.Border))
                {
                    g.DrawPath(pen, path);
                }
            }

            Color fg = _hover ? Color.White : Theme.Text;
            // A button without the drop-down glyph has no arrow to leave room for.
            TextRenderer.DrawText(g, Text, Font, new Rectangle(9, 0, ShowGlyph ? Width - 28 : Width - 12, Height), fg,
                TextFormatFlags.VerticalCenter | TextFormatFlags.Left | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);

            if (ShowGlyph)
            {
                using (var pen = new Pen(Theme.Muted, 1.3f))
                {
                    pen.StartCap = LineCap.Round;
                    pen.EndCap = LineCap.Round;
                    float x = Width - 15f;
                    float y = Height / 2f;
                    g.DrawLine(pen, x - 3f, y - 2f, x, y + 1.5f);
                    g.DrawLine(pen, x + 3f, y - 2f, x, y + 1.5f);
                }
            }

            if (Focused)
            {
                ControlPaint.DrawFocusRectangle(g, new Rectangle(3, 3, Width - 6, Height - 6), fg, Theme.Field);
            }
        }
    }

    /// <summary>
    /// A small checkable pill for the find bar's Match case option. Checked fills
    /// orange like a selected row; Enter or Space toggles it from the keyboard.
    /// </summary>
    internal sealed class TogglePill : Control
    {
        private bool _hover;
        private bool _down;
        private bool _checked;

        public bool Checked
        {
            get { return _checked; }
            set
            {
                if (_checked != value)
                {
                    _checked = value;
                    Invalidate();
                }
            }
        }

        public TogglePill()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint |
                     ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw |
                     ControlStyles.Selectable, true);
            Size = new Size(34, 28);
            Cursor = Cursors.Hand;
            TabStop = true;
            BackColor = Theme.Window;
            Font = Theme.PillFont;
        }

        protected override void OnTextChanged(EventArgs e)
        {
            base.OnTextChanged(e);
            Invalidate();
        }

        protected override void OnMouseEnter(EventArgs e)
        {
            _hover = true;
            Invalidate();
            base.OnMouseEnter(e);
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            _hover = false;
            _down = false;
            Invalidate();
            base.OnMouseLeave(e);
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            if (e.Button == MouseButtons.Left)
            {
                _down = true;
                Invalidate();
            }
            base.OnMouseDown(e);
        }

        protected override void OnMouseUp(MouseEventArgs e)
        {
            bool wasDown = _down;
            _down = false;
            Invalidate();
            if (wasDown && e.Button == MouseButtons.Left && ClientRectangle.Contains(e.Location))
            {
                Toggle();
            }
            base.OnMouseUp(e);
        }

        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space)
            {
                Toggle();
                e.Handled = true;
                e.SuppressKeyPress = true;
                return;
            }
            base.OnKeyDown(e);
        }

        protected override void OnGotFocus(EventArgs e)
        {
            base.OnGotFocus(e);
            Invalidate();
        }

        protected override void OnLostFocus(EventArgs e)
        {
            base.OnLostFocus(e);
            Invalidate();
        }

        private void Toggle()
        {
            Checked = !Checked;
            OnClick(EventArgs.Empty);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.Clear(Theme.Window);

            var rect = new Rectangle(0, 0, Width - 1, Height - 1);
            Color fill = _checked ? Theme.Accent : (_down ? Theme.Border : (_hover ? Theme.Hover : Theme.Field));
            Color border = _checked ? Theme.Accent : (_hover || Focused ? Theme.BorderStrong : Theme.Border);
            using (GraphicsPath path = Theme.RoundedRect(rect, 5))
            {
                using (var brush = new SolidBrush(fill))
                {
                    g.FillPath(brush, path);
                }
                using (var pen = new Pen(border))
                {
                    g.DrawPath(pen, path);
                }
            }

            Color fg = _checked ? Color.FromArgb(18, 16, 15) : (_hover ? Color.White : Theme.Text);
            TextRenderer.DrawText(g, Text, Font, rect, fg,
                TextFormatFlags.VerticalCenter | TextFormatFlags.HorizontalCenter | TextFormatFlags.NoPrefix);
            if (Focused)
            {
                ControlPaint.DrawFocusRectangle(g, new Rectangle(3, 3, Width - 6, Height - 6), fg, fill);
            }
        }
    }

    /// <summary>A dark owner-drawn list for the settings window. The stock list
    /// paints a light scrollbar and erases its background in the system colour,
    /// so it themes itself the same way the note list does.</summary>
    internal sealed class ChoiceListBox : ListBox
    {
        private const int WM_ERASEBKGND = 0x0014;

        [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)]
        private static extern int SetWindowTheme(IntPtr hWnd, string subApp, string subIdList);

        public ChoiceListBox()
        {
            DrawMode = DrawMode.OwnerDrawFixed;
            ItemHeight = 22;
            BorderStyle = BorderStyle.None;
            BackColor = Theme.Field;
            ForeColor = Theme.Text;
            IntegralHeight = false;
            Font = Theme.MenuFont;
            TabStop = true;
            SetStyle(ControlStyles.OptimizedDoubleBuffer | ControlStyles.AllPaintingInWmPaint, true);
        }

        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            SetWindowTheme(Handle, "DarkMode_Explorer", null);
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == WM_ERASEBKGND)
            {
                using (Graphics g = Graphics.FromHdc(m.WParam))
                using (var brush = new SolidBrush(BackColor))
                {
                    g.FillRectangle(brush, ClientRectangle);
                }
                m.Result = (IntPtr)1;
                return;
            }
            base.WndProc(ref m);
        }

        protected override void OnDrawItem(DrawItemEventArgs e)
        {
            if (e.Index < 0 || e.Index >= Items.Count)
            {
                return;
            }

            Rectangle r = e.Bounds;
            bool selected = (e.State & DrawItemState.Selected) == DrawItemState.Selected;
            using (var brush = new SolidBrush(selected ? Theme.Accent : BackColor))
            {
                e.Graphics.FillRectangle(brush, r);
            }

            TextRenderer.DrawText(e.Graphics, Items[e.Index].ToString(), Font,
                new Rectangle(r.Left + 8, r.Top, r.Width - 12, r.Height),
                selected ? Color.FromArgb(18, 16, 15) : Theme.Text,
                TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        }
    }

    /// <summary>Slim dark status bar; text only, so the app never needs a message box to report state.</summary>
    internal sealed class StatusBarControl : Control
    {
        private string _left = "";
        private string _right = "";

        public string LeftText
        {
            get { return _left; }
            set
            {
                if (_left != value)
                {
                    _left = value ?? "";
                    Text = AccessibleText;
                    Invalidate();
                }
            }
        }

        public string RightText
        {
            get { return _right; }
            set
            {
                if (_right != value)
                {
                    _right = value ?? "";
                    Text = AccessibleText;
                    Invalidate();
                }
            }
        }

        public StatusBarControl()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint |
                     ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            Height = 26;
            BackColor = Theme.Bar;
            Font = new Font("Segoe UI", 8.75f);
            TabStop = false;
            AccessibleRole = AccessibleRole.StatusBar;
        }

        internal string AccessibleText
        {
            get
            {
                if (_left.Length == 0)
                {
                    return _right;
                }
                if (_right.Length == 0)
                {
                    return _left;
                }
                return _left + ", " + _right;
            }
        }

        protected override AccessibleObject CreateAccessibilityInstance()
        {
            return new StatusBarAccessible(this);
        }

        private sealed class StatusBarAccessible : ControlAccessibleObject
        {
            public StatusBarAccessible(StatusBarControl owner)
                : base(owner)
            {
            }

            public override string Name
            {
                get { return ((StatusBarControl)Owner).AccessibleText; }
            }
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            using (var brush = new SolidBrush(Theme.Bar))
            {
                g.FillRectangle(brush, ClientRectangle);
            }
            using (var pen = new Pen(Theme.Border))
            {
                g.DrawLine(pen, 0, 0, Width, 0);
            }

            // The right readout is measured first so a long status message is
            // ellipsized before it can run underneath the line:column and version.
            int rightWidth = TextRenderer.MeasureText(_right, Font).Width;
            TextRenderer.DrawText(g, _left, Font, new Rectangle(12, 0, Math.Max(10, Width - rightWidth - 36), Height),
                Theme.Muted, TextFormatFlags.VerticalCenter | TextFormatFlags.Left | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);

            TextRenderer.DrawText(g, _right, Font, new Rectangle(Width - rightWidth - 12, 0, rightWidth + 1, Height),
                Theme.Muted, TextFormatFlags.VerticalCenter | TextFormatFlags.Left | TextFormatFlags.NoPrefix);
        }
    }

    /// <summary>
    /// Font chooser popup. A ContextMenuStrip lays out one window per item, which
    /// takes seconds for the ~200 installed families; a single owner-drawn list
    /// opens immediately and still supports typing to jump.
    /// </summary>
    internal sealed class FontPicker : ToolStripDropDown
    {
        private readonly ListBox _list;

        public Action<string> Chosen { get; set; }

        public FontPicker(IList<string> families, string current)
        {
            AutoSize = true;
            Padding = Padding.Empty;
            Margin = Padding.Empty;
            BackColor = Theme.Bar;
            Renderer = new DarkMenuRenderer();

            _list = new ListBox();
            _list.DrawMode = DrawMode.OwnerDrawFixed;
            _list.ItemHeight = 22;
            _list.BorderStyle = BorderStyle.None;
            _list.BackColor = Theme.Bar;
            _list.ForeColor = Theme.Text;
            _list.Font = Theme.MenuFont;
            _list.IntegralHeight = false;
            _list.TabStop = false;
            _list.Width = 264;
            _list.Height = 372;
            foreach (string family in families) { _list.Items.Add(family); }
            _list.DrawItem += DrawItem;
            _list.MouseClick += OnListMouseClick;
            _list.KeyDown += OnListKeyDown;

            int index = -1;
            for (int i = 0; i < _list.Items.Count; i++)
            {
                if (string.Equals((string)_list.Items[i], current, StringComparison.OrdinalIgnoreCase))
                {
                    index = i;
                    break;
                }
            }
            if (index >= 0)
            {
                _list.SelectedIndex = index;
            }

            var host = new ToolStripControlHost(_list);
            host.Margin = Padding.Empty;
            host.Padding = Padding.Empty;
            host.AutoSize = false;
            host.Size = _list.Size;
            Items.Add(host);
        }

        protected override void OnOpened(EventArgs e)
        {
            base.OnOpened(e);
            _list.Focus();
        }

        /// <summary>
        /// Points the list at the font now in use, so a reused picker opens on the
        /// right row instead of wherever the previous selection was left.
        /// </summary>
        public void SelectFamily(string current)
        {
            int index = -1;
            for (int i = 0; i < _list.Items.Count; i++)
            {
                if (string.Equals((string)_list.Items[i], current, StringComparison.OrdinalIgnoreCase))
                {
                    index = i;
                    break;
                }
            }
            if (index >= 0)
            {
                _list.SelectedIndex = index;
                _list.TopIndex = Math.Max(0, index - 3);
            }
        }

        private void DrawItem(object sender, DrawItemEventArgs e)
        {
            if (e.Index < 0)
            {
                return;
            }

            bool selected = (e.State & DrawItemState.Selected) == DrawItemState.Selected;
            using (var brush = new SolidBrush(selected ? Theme.Accent : Theme.Bar))
            {
                e.Graphics.FillRectangle(brush, e.Bounds);
            }
            TextRenderer.DrawText(e.Graphics, (string)_list.Items[e.Index], _list.Font,
                new Rectangle(e.Bounds.Left + 10, e.Bounds.Top, e.Bounds.Width - 14, e.Bounds.Height),
                selected ? Color.FromArgb(18, 16, 15) : Theme.Text,
                TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        }

        private void OnListMouseClick(object sender, MouseEventArgs e)
        {
            int index = _list.IndexFromPoint(e.Location);
            if (index >= 0)
            {
                Pick(index);
            }
        }

        private void OnListKeyDown(object sender, KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Enter && _list.SelectedIndex >= 0)
            {
                Pick(_list.SelectedIndex);
                e.SuppressKeyPress = true;
            }
            else if (e.KeyCode == Keys.Escape)
            {
                Close();
                e.SuppressKeyPress = true;
            }
        }

        private void Pick(int index)
        {
            string name = (string)_list.Items[index];
            Action<string> chosen = Chosen;
            Close();
            if (chosen != null)
            {
                chosen(name);
            }
        }
    }

    /// <summary>Dark renderer for the font/size drop-down menus.</summary>
    internal sealed class DarkMenuRenderer : ToolStripProfessionalRenderer
    {
        public DarkMenuRenderer()
            : base(new DarkColorTable())
        {
        }

        protected override void OnRenderToolStripBackground(ToolStripRenderEventArgs e)
        {
            using (var brush = new SolidBrush(Theme.Bar))
            {
                e.Graphics.FillRectangle(brush, e.AffectedBounds);
            }
        }

        protected override void OnRenderToolStripBorder(ToolStripRenderEventArgs e)
        {
            using (var pen = new Pen(Theme.BorderStrong))
            {
                e.Graphics.DrawRectangle(pen, 0, 0, e.ToolStrip.Width - 1, e.ToolStrip.Height - 1);
            }
        }

        protected override void OnRenderMenuItemBackground(ToolStripItemRenderEventArgs e)
        {
            var r = new Rectangle(3, 1, e.Item.Width - 6, e.Item.Height - 2);
            using (var brush = new SolidBrush(e.Item.Selected ? Theme.Accent : Theme.Bar))
            {
                e.Graphics.FillRectangle(brush, r);
            }
        }

        protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e)
        {
            e.TextColor = e.Item.Selected ? Color.FromArgb(18, 16, 15) : Theme.Text;
            base.OnRenderItemText(e);
        }

        protected override void OnRenderSeparator(ToolStripSeparatorRenderEventArgs e)
        {
            using (var pen = new Pen(Theme.Border))
            {
                int y = e.Item.Height / 2;
                e.Graphics.DrawLine(pen, 6, y, e.Item.Width - 6, y);
            }
        }
    }

    internal sealed class DarkColorTable : ProfessionalColorTable
    {
        public override Color ToolStripDropDownBackground { get { return Theme.Bar; } }
        public override Color ImageMarginGradientBegin { get { return Theme.Bar; } }
        public override Color ImageMarginGradientMiddle { get { return Theme.Bar; } }
        public override Color ImageMarginGradientEnd { get { return Theme.Bar; } }
        public override Color MenuBorder { get { return Theme.BorderStrong; } }
        public override Color MenuItemBorder { get { return Theme.Accent; } }
        public override Color MenuItemSelected { get { return Theme.Accent; } }
        public override Color MenuItemSelectedGradientBegin { get { return Theme.Accent; } }
        public override Color MenuItemSelectedGradientEnd { get { return Theme.Accent; } }
        public override Color SeparatorDark { get { return Theme.Border; } }
        public override Color SeparatorLight { get { return Theme.Border; } }
        public override Color CheckBackground { get { return Theme.Accent; } }
        public override Color CheckSelectedBackground { get { return Theme.Accent; } }
        public override Color CheckPressedBackground { get { return Theme.Accent; } }
    }
}
