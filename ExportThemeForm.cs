using System;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace rNotes
{
    /// <summary>
    /// Small modal window that asks which colour scheme the exported file should
    /// use. The owner centres it on the main window before ShowDialog.
    /// </summary>
    internal sealed class ExportThemeForm : Form
    {
        [DllImport("dwmapi.dll")]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);

        private readonly PillButton _lightButton;
        private readonly PillButton _darkButton;
        private bool _dark;

        /// <summary>True when the user picked the dark theme.</summary>
        public bool Dark
        {
            get { return _dark; }
        }

        public ExportThemeForm()
        {
            Text = "Export note";
            BackColor = Theme.Window;
            ForeColor = Theme.Text;
            Font = Theme.MenuFont;
            AutoScaleMode = AutoScaleMode.None;
            ClientSize = new Size(360, 150);
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            MinimizeBox = false;
            ShowInTaskbar = false;
            ShowIcon = false;
            StartPosition = FormStartPosition.Manual;
            KeyPreview = true;

            var title = new Label();
            title.Text = "Choose an export theme";
            title.AutoSize = true;
            title.BackColor = Theme.Window;
            title.ForeColor = Theme.Text;
            title.Font = Theme.DialogTitleFont;
            title.Location = new Point(24, 18);

            var hint = new Label();
            hint.Text = "Light or dark colors are written into the exported file.";
            hint.AutoSize = true;
            hint.BackColor = Theme.Window;
            hint.ForeColor = Theme.Muted;
            hint.Font = Theme.MenuFont;
            hint.Location = new Point(24, 48);

            _lightButton = new PillButton();
            _lightButton.ShowGlyph = false;
            _lightButton.Text = "Light";
            _lightButton.AccessibleName = "Export with a light theme";
            _lightButton.AccessibleRole = AccessibleRole.PushButton;
            _lightButton.TabStop = true;
            _lightButton.TabIndex = 0;
            _lightButton.SetBounds(44, 92, 120, 32);
            _lightButton.Click += delegate { Choose(false); };

            _darkButton = new PillButton();
            _darkButton.ShowGlyph = false;
            _darkButton.Text = "Dark";
            _darkButton.AccessibleName = "Export with a dark theme";
            _darkButton.AccessibleRole = AccessibleRole.PushButton;
            _darkButton.TabStop = true;
            _darkButton.TabIndex = 1;
            _darkButton.SetBounds(196, 92, 120, 32);
            _darkButton.Click += delegate { Choose(true); };

            Controls.Add(title);
            Controls.Add(hint);
            Controls.Add(_lightButton);
            Controls.Add(_darkButton);
        }

        protected override void OnShown(EventArgs e)
        {
            base.OnShown(e);
            _lightButton.Focus();
        }

        private void Choose(bool dark)
        {
            _dark = dark;
            DialogResult = DialogResult.OK;
            Close();
        }

        protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
        {
            if (keyData == Keys.Escape)
            {
                DialogResult = DialogResult.Cancel;
                Close();
                return true;
            }
            if (keyData == Keys.L)
            {
                Choose(false);
                return true;
            }
            if (keyData == Keys.D)
            {
                Choose(true);
                return true;
            }
            return base.ProcessCmdKey(ref msg, keyData);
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
