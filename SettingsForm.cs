using System;
using System.Collections.Generic;
using System.Drawing;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace rNotes
{
    /// <summary>
    /// The settings window behind the gear button: the font family and size the
    /// editor draws with. It is built once and hidden when closed, so the font
    /// list (and the GDI handles behind it) is never rebuilt per opening.
    /// </summary>
    internal sealed class SettingsForm : Form
    {
        internal static readonly float[] Sizes =
        {
            8f, 9f, 9.5f, 10f, 10.5f, 11f, 11.5f, 12f, 13f, 14f, 15f, 16f,
            18f, 20f, 22f, 24f, 28f, 32f, 36f, 42f, 48f, 60f, 72f
        };

        [DllImport("dwmapi.dll")]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);

        private readonly ChoiceListBox _editorList;
        private readonly ChoiceListBox _lineNumberList;
        private readonly ChoiceListBox _fontList;
        private readonly ChoiceListBox _sizeList;
        private readonly PillButton _closeButton;
        private readonly Timer _apply;

        private bool _updating;
        private string _fontName;
        private float _fontSize;

        /// <summary>Raised when a pick is made. The values are applied live.</summary>
        public Action<string, float> FontChosen { get; set; }

        /// <summary>Raised when the editor surface is chosen; applied at once.</summary>
        public Action<EditorMode> EditorChosen { get; set; }

        /// <summary>Raised when the Monaco line-number pick changes; applied at once.</summary>
        public Action<bool> LineNumbersChosen { get; set; }

        public SettingsForm(string fontName, float fontSize, EditorMode editorMode, bool monacoLineNumbers)
        {
            _fontName = fontName;
            _fontSize = fontSize;

            Text = "rNotes settings";
            BackColor = Theme.Window;
            ForeColor = Theme.Text;
            Font = new Font("Segoe UI", 9f);
            ClientSize = new Size(480, 418);
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            MinimizeBox = false;
            ShowInTaskbar = false;
            ShowIcon = false;
            StartPosition = FormStartPosition.Manual;
            KeyPreview = true;

            var editorLabel = new Label();
            editorLabel.Text = "Editor";
            editorLabel.AutoSize = true;
            editorLabel.BackColor = Theme.Window;
            editorLabel.ForeColor = Theme.Muted;
            editorLabel.Font = Theme.MenuFont;
            editorLabel.Location = new Point(16, 8);

            _editorList = new ChoiceListBox();
            _editorList.AccessibleName = "Editor";
            _editorList.AccessibleRole = AccessibleRole.List;
            _editorList.SetBounds(16, 30, 300, 54);
            _editorList.Items.Add("Built-in editor");
            _editorList.Items.Add("Monaco");
            _editorList.TabIndex = 0;
            _editorList.SelectedIndexChanged += OnEditorSelected;

            var lineNumberLabel = new Label();
            lineNumberLabel.Text = "Monaco line numbers";
            lineNumberLabel.AutoSize = true;
            lineNumberLabel.BackColor = Theme.Window;
            lineNumberLabel.ForeColor = Theme.Muted;
            lineNumberLabel.Font = Theme.MenuFont;
            lineNumberLabel.Location = new Point(332, 8);

            _lineNumberList = new ChoiceListBox();
            _lineNumberList.AccessibleName = "Monaco line numbers";
            _lineNumberList.AccessibleRole = AccessibleRole.List;
            _lineNumberList.SetBounds(332, 30, 132, 54);
            _lineNumberList.Items.Add("On");
            _lineNumberList.Items.Add("Off");
            _lineNumberList.TabIndex = 1;
            _lineNumberList.SelectedIndexChanged += OnLineNumberSelected;

            var fontLabel = new Label();
            fontLabel.Text = "Font";
            fontLabel.AutoSize = true;
            fontLabel.BackColor = Theme.Window;
            fontLabel.ForeColor = Theme.Muted;
            fontLabel.Font = Theme.MenuFont;
            fontLabel.Location = new Point(16, 96);

            _fontList = new ChoiceListBox();
            _fontList.AccessibleName = "Font family";
            _fontList.AccessibleRole = AccessibleRole.List;
            _fontList.SetBounds(16, 118, 300, 244);
            _fontList.TabIndex = 2;
            foreach (string family in FontFamilies())
            {
                _fontList.Items.Add(family);
            }
            _fontList.SelectedIndexChanged += OnFontSelected;

            var sizeLabel = new Label();
            sizeLabel.Text = "Size";
            sizeLabel.AutoSize = true;
            sizeLabel.BackColor = Theme.Window;
            sizeLabel.ForeColor = Theme.Muted;
            sizeLabel.Font = Theme.MenuFont;
            sizeLabel.Location = new Point(332, 96);

            _sizeList = new ChoiceListBox();
            _sizeList.AccessibleName = "Font size";
            _sizeList.AccessibleRole = AccessibleRole.List;
            _sizeList.SetBounds(332, 118, 132, 244);
            _sizeList.TabIndex = 3;
            foreach (float size in Sizes)
            {
                _sizeList.Items.Add(size.ToString("0.#", CultureInfo.InvariantCulture));
            }
            _sizeList.SelectedIndexChanged += OnSizeSelected;

            _closeButton = new PillButton();
            _closeButton.ShowGlyph = false;
            _closeButton.Text = "Close";
            _closeButton.AccessibleName = "Close settings";
            _closeButton.AccessibleRole = AccessibleRole.PushButton;
            _closeButton.TabIndex = 4;
            _closeButton.SetBounds(388, 376, 76, 26);
            _closeButton.Click += delegate { HideSettings(); };

            // A pick is applied after the keyboard has settled. Restyling the whole
            // document on every arrow press swallowed type-ahead characters, so
            // "Arial" ended on Leelawadee UI; the short delay keeps the not-yet-
            // applied pick and lets the list finish its own search.
            _apply = new Timer();
            _apply.Interval = 200;
            _apply.Tick += delegate
            {
                _apply.Stop();
                ApplyFont();
            };

            Controls.Add(editorLabel);
            Controls.Add(_editorList);
            Controls.Add(lineNumberLabel);
            Controls.Add(_lineNumberList);
            Controls.Add(fontLabel);
            Controls.Add(_fontList);
            Controls.Add(sizeLabel);
            Controls.Add(_sizeList);
            Controls.Add(_closeButton);

            SetValues(fontName, fontSize, editorMode, monacoLineNumbers);
        }

        /// <summary>Shows the family, size, editor surface and Monaco line numbers actually in use.</summary>
        public void SetValues(string family, float size, EditorMode editorMode, bool monacoLineNumbers)
        {
            _updating = true;
            try
            {
                _fontName = family;
                _fontSize = size;

                _editorList.SelectedIndex = editorMode == EditorMode.Monaco ? 1 : 0;
                _lineNumberList.SelectedIndex = monacoLineNumbers ? 0 : 1;

                int familyIndex = IndexOf(_fontList, family);
                if (familyIndex >= 0)
                {
                    _fontList.SelectedIndex = familyIndex;
                    _fontList.TopIndex = Math.Max(0, familyIndex - 5);
                }

                int sizeIndex = -1;
                for (int i = 0; i < Sizes.Length; i++)
                {
                    if (Math.Abs(Sizes[i] - size) < 0.01f)
                    {
                        sizeIndex = i;
                        break;
                    }
                }
                if (sizeIndex >= 0)
                {
                    _sizeList.SelectedIndex = sizeIndex;
                    _sizeList.TopIndex = Math.Max(0, sizeIndex - 5);
                }
            }
            finally
            {
                _updating = false;
            }
        }

        /// <summary>
        /// The next or previous size in the same list the settings window shows.
        /// A size that is not in the list (a hand-edited settings file) steps to the
        /// nearest entry in the asked-for direction.
        /// </summary>
        internal static float StepSize(float current, int direction)
        {
            if (direction > 0)
            {
                for (int i = 0; i < Sizes.Length; i++)
                {
                    if (Sizes[i] > current + 0.001f)
                    {
                        return Sizes[i];
                    }
                }
                return Sizes[Sizes.Length - 1];
            }

            for (int i = Sizes.Length - 1; i >= 0; i--)
            {
                if (Sizes[i] < current - 0.001f)
                {
                    return Sizes[i];
                }
            }
            return Sizes[0];
        }

        private static int IndexOf(ListBox list, string text)
        {
            for (int i = 0; i < list.Items.Count; i++)
            {
                if (string.Equals(list.Items[i].ToString(), text, StringComparison.OrdinalIgnoreCase))
                {
                    return i;
                }
            }
            return -1;
        }

        private void OnEditorSelected(object sender, EventArgs e)
        {
            if (_updating || _editorList.SelectedIndex < 0)
            {
                return;
            }
            EditorMode mode = _editorList.SelectedIndex == 1 ? EditorMode.Monaco : EditorMode.BuiltIn;
            Action<EditorMode> chosen = EditorChosen;
            if (chosen != null)
            {
                chosen(mode);
            }
        }

        private void OnLineNumberSelected(object sender, EventArgs e)
        {
            if (_updating || _lineNumberList.SelectedIndex < 0)
            {
                return;
            }
            Action<bool> chosen = LineNumbersChosen;
            if (chosen != null)
            {
                chosen(_lineNumberList.SelectedIndex == 0);
            }
        }

        private void OnFontSelected(object sender, EventArgs e)
        {
            if (_updating || _fontList.SelectedIndex < 0)
            {
                return;
            }
            _fontName = (string)_fontList.Items[_fontList.SelectedIndex];
            QueueApply();
        }

        private void OnSizeSelected(object sender, EventArgs e)
        {
            if (_updating || _sizeList.SelectedIndex < 0)
            {
                return;
            }

            float size;
            if (!float.TryParse((string)_sizeList.Items[_sizeList.SelectedIndex],
                NumberStyles.Float, CultureInfo.InvariantCulture, out size))
            {
                return;
            }
            _fontSize = size;
            QueueApply();
        }

        private void QueueApply()
        {
            _apply.Stop();
            _apply.Start();
        }

        private void HideSettings()
        {
            // A pick made just before closing must not be lost behind the pause.
            if (_apply.Enabled)
            {
                _apply.Stop();
                ApplyFont();
            }
            Hide();
        }

        private void ApplyFont()
        {
            _apply.Stop();
            Action<string, float> chosen = FontChosen;
            if (chosen != null)
            {
                chosen(_fontName, _fontSize);
            }
        }

        protected override void OnShown(EventArgs e)
        {
            base.OnShown(e);
            _fontList.Focus();
        }

        /// <summary>
        /// The window is hidden rather than disposed on close, so a gear press a
        /// second time reuses the same lists and the process does not grow a GDI
        /// handle per opening. The owner disposes it when the app closes.
        /// </summary>
        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            if (e.CloseReason == CloseReason.UserClosing)
            {
                e.Cancel = true;
                HideSettings();
                return;
            }
            base.OnFormClosing(e);
        }

        protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
        {
            if (keyData == Keys.Escape)
            {
                HideSettings();
                return true;
            }
            return base.ProcessCmdKey(ref msg, keyData);
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                if (_apply != null)
                {
                    _apply.Stop();
                    _apply.Dispose();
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

        private static List<string> _fontFamilies;

        /// <summary>Installed fonts are enumerated once: the collection is slow and rarely changes.</summary>
        private static List<string> FontFamilies()
        {
            if (_fontFamilies == null)
            {
                var names = new List<string>();
                foreach (FontFamily family in FontFamily.Families)
                {
                    names.Add(family.Name);
                }
                names.Sort(StringComparer.OrdinalIgnoreCase);
                _fontFamilies = names;
            }
            return _fontFamilies;
        }
    }
}
