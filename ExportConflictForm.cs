using System;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace rNotes
{
    internal enum ExportOverwriteChoice
    {
        Cancel,
        Overwrite,
        KeepBoth
    }

    /// <summary>
    /// Asks what to do when the export destination already exists: replace it,
    /// keep it and save the new copy under the next free numbered name, or
    /// abandon the export. The owner centres it on the main window.
    /// </summary>
    internal sealed class ExportConflictForm : Form
    {
        [DllImport("dwmapi.dll")]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);

        private const int ContentWidth = 472;

        private readonly PillButton _overwriteButton;
        private readonly PillButton _keepButton;
        private readonly PillButton _cancelButton;
        private ExportOverwriteChoice _choice = ExportOverwriteChoice.Cancel;

        /// <summary>What the user picked; Cancel when the window is dismissed.</summary>
        public ExportOverwriteChoice Choice
        {
            get { return _choice; }
        }

        public ExportConflictForm(string existingName, string alternativeName)
        {
            Text = "Export already exists";
            BackColor = Theme.Window;
            ForeColor = Theme.Text;
            Font = Theme.MenuFont;
            AutoScaleMode = AutoScaleMode.None;
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            MinimizeBox = false;
            ShowInTaskbar = false;
            ShowIcon = false;
            StartPosition = FormStartPosition.Manual;
            KeyPreview = true;

            string titleText = "The export already exists";
            string hintText = "The exports folder already has " + Elide(existingName) +
                ". Overwrite it, or keep both and save the new copy as " + Elide(alternativeName) + ".";
            Size titleSize = Measure(titleText, Theme.DialogTitleFont);
            Size hintSize = Measure(hintText, Theme.MenuFont);

            var title = new Label();
            title.Text = titleText;
            title.AutoSize = false;
            title.BackColor = Theme.Window;
            title.ForeColor = Theme.Text;
            title.Font = Theme.DialogTitleFont;
            title.SetBounds(24, 18, ContentWidth, titleSize.Height);

            var hint = new Label();
            hint.Text = hintText;
            hint.AutoSize = false;
            hint.BackColor = Theme.Window;
            hint.ForeColor = Theme.Muted;
            hint.Font = Theme.MenuFont;
            hint.SetBounds(24, title.Bottom + 10, ContentWidth, hintSize.Height);

            int top = hint.Bottom + 26;

            _overwriteButton = new PillButton();
            _overwriteButton.ShowGlyph = false;
            _overwriteButton.Text = "Overwrite";
            _overwriteButton.AccessibleName = "Overwrite the existing export";
            _overwriteButton.AccessibleRole = AccessibleRole.PushButton;
            _overwriteButton.TabStop = true;
            _overwriteButton.TabIndex = 0;
            _overwriteButton.SetBounds(24, top, 144, 32);
            _overwriteButton.Click += delegate { Choose(ExportOverwriteChoice.Overwrite); };

            _keepButton = new PillButton();
            _keepButton.ShowGlyph = false;
            _keepButton.Text = "Keep both";
            _keepButton.AccessibleName = "Keep both and save the new copy under a numbered name";
            _keepButton.AccessibleRole = AccessibleRole.PushButton;
            _keepButton.TabStop = true;
            _keepButton.TabIndex = 1;
            _keepButton.SetBounds(188, top, 144, 32);
            _keepButton.Click += delegate { Choose(ExportOverwriteChoice.KeepBoth); };

            _cancelButton = new PillButton();
            _cancelButton.ShowGlyph = false;
            _cancelButton.Text = "Cancel";
            _cancelButton.AccessibleName = "Cancel the export";
            _cancelButton.AccessibleRole = AccessibleRole.PushButton;
            _cancelButton.TabStop = true;
            _cancelButton.TabIndex = 2;
            _cancelButton.SetBounds(352, top, 144, 32);
            _cancelButton.Click += delegate { Choose(ExportOverwriteChoice.Cancel); };

            Controls.Add(title);
            Controls.Add(hint);
            Controls.Add(_overwriteButton);
            Controls.Add(_keepButton);
            Controls.Add(_cancelButton);

            ClientSize = new Size(520, top + 32 + 26);
        }

        protected override void OnShown(EventArgs e)
        {
            base.OnShown(e);
            _keepButton.Focus();
        }

        private void Choose(ExportOverwriteChoice choice)
        {
            _choice = choice;
            DialogResult = choice == ExportOverwriteChoice.Cancel ? DialogResult.Cancel : DialogResult.OK;
            Close();
        }

        protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
        {
            if (keyData == Keys.Escape)
            {
                Choose(ExportOverwriteChoice.Cancel);
                return true;
            }
            if (keyData == Keys.O)
            {
                Choose(ExportOverwriteChoice.Overwrite);
                return true;
            }
            if (keyData == Keys.K)
            {
                Choose(ExportOverwriteChoice.KeepBoth);
                return true;
            }
            if (keyData == Keys.Enter)
            {
                if (_overwriteButton.Focused)
                {
                    Choose(ExportOverwriteChoice.Overwrite);
                }
                else if (_cancelButton.Focused)
                {
                    Choose(ExportOverwriteChoice.Cancel);
                }
                else
                {
                    Choose(ExportOverwriteChoice.KeepBoth);
                }
                return true;
            }
            return base.ProcessCmdKey(ref msg, keyData);
        }

        /// <summary>Measures a wrapped label so the dialog can size itself exactly.</summary>
        private static Size Measure(string text, Font font)
        {
            return TextRenderer.MeasureText(text, font, new Size(ContentWidth, int.MaxValue),
                TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix);
        }

        /// <summary>Shortens a long file name for display, keeping both ends.</summary>
        private static string Elide(string name)
        {
            const int max = 70;
            if (name == null || name.Length <= max)
            {
                return name ?? "";
            }
            int keep = max - 1;
            int head = keep / 2;
            return name.Substring(0, head) + "\u2026" + name.Substring(name.Length - (keep - head));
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
    }
}
