using System;
using System.Drawing;
using System.Drawing.Drawing2D;

namespace rNotes
{
    /// <summary>Colour palette and small drawing helpers shared by every control.</summary>
    internal static class Theme
    {
        public static readonly Color Window = Color.FromArgb(32, 31, 31);
        public static readonly Color Editor = Color.FromArgb(32, 31, 31);
        public static readonly Color Bar = Color.FromArgb(48, 47, 47);
        public static readonly Color Border = Color.FromArgb(53, 52, 52);
        public static readonly Color BorderStrong = Color.FromArgb(70, 69, 69);
        public static readonly Color Text = Color.FromArgb(212, 212, 212);
        public static readonly Color Muted = Color.FromArgb(125, 124, 124);
        public static readonly Color Accent = Color.FromArgb(224, 87, 26);
        public static readonly Color AccentHover = Color.FromArgb(240, 101, 37);
        public static readonly Color Hover = Color.FromArgb(44, 43, 43);
        public static readonly Color Heading = Color.FromArgb(158, 182, 255);
        public static readonly Color Setext = Color.FromArgb(98, 96, 90);
        public static readonly Color CodeFg = Color.FromArgb(126, 158, 106);
        public static readonly Color InlineCode = Color.FromArgb(206, 145, 120);
        public static readonly Color Link = Color.FromArgb(103, 163, 232);
        public static readonly Color BoldText = Color.FromArgb(236, 236, 236);
        public static readonly Color LineHighlight = Color.FromArgb(45, 44, 44);
        public static readonly Color Field = Color.FromArgb(37, 36, 36);
        public static readonly Color SearchHighlight = Color.FromArgb(82, 68, 30);
        public static readonly Color SearchCurrent = Color.FromArgb(150, 96, 30);

        /// <summary>
        /// One 9.5 pt face for every drop-down. Allocating a Font per opening put a
        /// new GDI handle in the process each time and nothing released it.
        /// </summary>
        public static readonly Font MenuFont = new Font("Segoe UI", 9.5f);

        /// <summary>Shared faces for the export dialog and the small pill buttons.</summary>
        public static readonly Font DialogTitleFont = new Font("Segoe UI", 11f);
        public static readonly Font PillFont = new Font("Segoe UI", 8.75f);

        public static GraphicsPath RoundedRect(Rectangle bounds, int radius)
        {
            int d = radius * 2;
            var path = new GraphicsPath();
            if (bounds.Width < d || bounds.Height < d)
            {
                path.AddRectangle(bounds);
                return path;
            }
            path.AddArc(bounds.X, bounds.Y, d, d, 180, 90);
            path.AddArc(bounds.Right - d, bounds.Y, d, d, 270, 90);
            path.AddArc(bounds.Right - d, bounds.Bottom - d, d, d, 0, 90);
            path.AddArc(bounds.X, bounds.Bottom - d, d, d, 90, 90);
            path.CloseFigure();
            return path;
        }

        public static string NoteCount(int count)
        {
            return count == 1 ? "1 note" : count + " notes";
        }
    }
}
