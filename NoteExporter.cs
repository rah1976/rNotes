using System;
using System.Collections.Generic;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Text;

namespace rNotes
{
    /// <summary>
    /// Writes a note as a standalone HTML page or a PDF, into the exports folder
    /// beside the exe. Both formats are generated here so the app stays a single
    /// portable executable with no external libraries.
    /// </summary>
    internal static class NoteExporter
    {
        private static readonly Encoding WinAnsi = Encoding.GetEncoding(1252);

        private const string LightCss =
            "body{font-family:'Segoe UI',Arial,sans-serif;font-size:15px;line-height:1.55;color:#222;background:#fff;" +
            "max-width:820px;margin:40px auto;padding:0 24px;}" +
            "h1,h2,h3,h4,h5,h6{color:#111;line-height:1.25;}" +
            "h1{font-size:2em;border-bottom:1px solid #ddd;padding-bottom:.2em;}" +
            "h2{font-size:1.5em;border-bottom:1px solid #eee;padding-bottom:.15em;}" +
            "h3{font-size:1.25em;}h4{font-size:1.1em;}h5,h6{font-size:1em;}" +
            "code{background:#f2f2f2;padding:2px 4px;border-radius:3px;" +
            "font-family:Consolas,'Courier New',monospace;font-size:.92em;}" +
            "pre{background:#f6f6f6;padding:12px;overflow:auto;border-radius:4px;}" +
            "pre code{background:none;padding:0;}" +
            "blockquote{border-left:4px solid #ddd;margin-left:0;padding-left:12px;color:#555;}" +
            "a{color:#0b62c4;}ul,ol{padding-left:24px;}";

        private const string DarkCss =
            "body{font-family:'Segoe UI',Arial,sans-serif;font-size:15px;line-height:1.55;color:#d4d4d4;background:#201f1f;" +
            "max-width:820px;margin:40px auto;padding:0 24px;}" +
            "h1,h2,h3,h4,h5,h6{color:#9eb6ff;line-height:1.25;}" +
            "h1{font-size:2em;border-bottom:1px solid #3a3939;padding-bottom:.2em;}" +
            "h2{font-size:1.5em;border-bottom:1px solid #333;padding-bottom:.15em;}" +
            "h3{font-size:1.25em;}h4{font-size:1.1em;}h5,h6{font-size:1em;}" +
            "code{background:#2a2929;padding:2px 4px;border-radius:3px;color:#ce9178;" +
            "font-family:Consolas,'Courier New',monospace;font-size:.92em;}" +
            "pre{background:#262525;padding:12px;overflow:auto;border-radius:4px;}" +
            "pre code{background:none;padding:0;color:#7e9e6a;}" +
            "blockquote{border-left:4px solid #3a3939;margin-left:0;padding-left:12px;color:#a0a0a0;}" +
            "a{color:#67a3e8;}ul,ol{padding-left:24px;}";

        /// <summary>
        /// The path an export of this title would take, created without writing
        /// anything so the caller can ask about an existing file first.
        /// </summary>
        public static string SuggestPath(string title, string extension)
        {
            Directory.CreateDirectory(AppPaths.ExportsFolder);
            return Path.Combine(AppPaths.ExportsFolder, BaseName(title, extension) + extension);
        }

        /// <summary>
        /// The first free numbered path for an existing export: "Name 2.html",
        /// "Name 3.html", ... The title is trimmed so the suffix keeps the whole
        /// file name inside the same 250-character limit the notes use.
        /// </summary>
        public static string FreePath(string path)
        {
            string folder = Path.GetDirectoryName(path);
            string extension = Path.GetExtension(path);
            string name = Path.GetFileNameWithoutExtension(path);

            for (int n = 2; n < 1000; n++)
            {
                string candidate = Path.Combine(folder, WithSuffix(name, " " + n, extension) + extension);
                if (!File.Exists(candidate))
                {
                    return candidate;
                }
            }
            return Path.Combine(folder,
                WithSuffix(name, " " + Guid.NewGuid().ToString("N").Substring(0, 8), extension) + extension);
        }

        public static string ExportHtml(string path, string title, string markdown, bool dark, bool overwrite)
        {
            Directory.CreateDirectory(AppPaths.ExportsFolder);
            Write(path, new UTF8Encoding(false).GetBytes(BuildHtml(title, markdown, dark)), overwrite);
            return path;
        }

        public static string ExportPdf(string path, string markdown, bool dark, bool overwrite)
        {
            Directory.CreateDirectory(AppPaths.ExportsFolder);
            Write(path, BuildPdf(markdown, dark), overwrite);
            return path;
        }

        private static string BaseName(string title, string extension)
        {
            string name = NoteStore.Sanitize(title);
            if (name.Length == 0)
            {
                name = "Note";
            }
            int max = NoteStore.MaxFileNameLength - extension.Length;
            if (name.Length > max)
            {
                name = name.Substring(0, max).TrimEnd(' ', '.');
            }
            if (name.Length == 0)
            {
                name = "Note";
            }
            return name;
        }

        private static string WithSuffix(string name, string suffix, string extension)
        {
            int max = NoteStore.MaxFileNameLength - extension.Length - suffix.Length;
            if (max < 1)
            {
                max = 1;
            }
            string trimmed = name.Length > max ? name.Substring(0, max).TrimEnd(' ', '.') : name;
            if (trimmed.Length == 0)
            {
                trimmed = "Note";
            }
            return trimmed + suffix;
        }

        /// <summary>
        /// Writes an export. Keeping both uses FileMode.CreateNew so a file that
        /// appeared after the numbered name was offered is never clobbered;
        /// overwriting uses the ordinary write.
        /// </summary>
        private static void Write(string path, byte[] bytes, bool overwrite)
        {
            if (overwrite)
            {
                File.WriteAllBytes(path, bytes);
                return;
            }
            using (var stream = new FileStream(path, FileMode.CreateNew, FileAccess.Write))
            {
                stream.Write(bytes, 0, bytes.Length);
            }
        }

        // ------------------------------------------------------------- HTML

        private static string BuildHtml(string title, string markdown, bool dark)
        {
            var sb = new StringBuilder();
            sb.Append("<!DOCTYPE html>\r\n<html lang=\"en\">\r\n<head>\r\n");
            sb.Append("<meta charset=\"utf-8\">\r\n");
            sb.Append("<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\r\n");
            if (dark)
            {
                sb.Append("<meta name=\"color-scheme\" content=\"dark\">\r\n");
            }
            sb.Append("<title>").Append(Escape(title ?? "")).Append("</title>\r\n");
            sb.Append("<style>\r\n").Append(dark ? DarkCss : LightCss).Append("\r\n</style>\r\n");
            sb.Append("</head>\r\n<body>\r\n");
            RenderHtmlBlocks(sb, ParseBlocks(markdown));
            sb.Append("</body>\r\n</html>\r\n");
            return sb.ToString();
        }

        private static void RenderHtmlBlocks(StringBuilder sb, List<Block> blocks)
        {
            for (int i = 0; i < blocks.Count; )
            {
                Block block = blocks[i];
                switch (block.Kind)
                {
                    case BlockKind.Heading:
                        int level = Math.Max(1, Math.Min(6, block.Level));
                        sb.Append("<h").Append(level).Append('>')
                          .Append(RenderInlineHtml(block.Text))
                          .Append("</h").Append(level).Append(">\r\n");
                        i++;
                        break;

                    case BlockKind.Paragraph:
                        sb.Append("<p>").Append(RenderInlineHtml(block.Text)).Append("</p>\r\n");
                        i++;
                        break;

                    case BlockKind.Bullet:
                        sb.Append("<ul>\r\n");
                        while (i < blocks.Count && blocks[i].Kind == BlockKind.Bullet)
                        {
                            sb.Append("<li>").Append(RenderInlineHtml(blocks[i].Text)).Append("</li>\r\n");
                            i++;
                        }
                        sb.Append("</ul>\r\n");
                        break;

                    case BlockKind.Numbered:
                        sb.Append("<ol>\r\n");
                        while (i < blocks.Count && blocks[i].Kind == BlockKind.Numbered)
                        {
                            sb.Append("<li>").Append(RenderInlineHtml(blocks[i].Text)).Append("</li>\r\n");
                            i++;
                        }
                        sb.Append("</ol>\r\n");
                        break;

                    case BlockKind.Quote:
                        sb.Append("<blockquote><p>").Append(RenderInlineHtml(block.Text))
                          .Append("</p></blockquote>\r\n");
                        i++;
                        break;

                    case BlockKind.Code:
                        sb.Append("<pre><code>").Append(Escape(block.Text)).Append("</code></pre>\r\n");
                        i++;
                        break;

                    default:
                        i++;
                        break;
                }
            }
        }

        private static string RenderInlineHtml(string text)
        {
            var sb = new StringBuilder();
            int i = 0;
            while (i < text.Length)
            {
                char c = text[i];
                if (c == '\n')
                {
                    sb.Append("<br>\r\n");
                    i++;
                    continue;
                }
                if (c == '`')
                {
                    int e = text.IndexOf('`', i + 1);
                    if (e > i + 1)
                    {
                        sb.Append("<code>").Append(Escape(text.Substring(i + 1, e - i - 1))).Append("</code>");
                        i = e + 1;
                        continue;
                    }
                }
                else if (c == '*' && i + 1 < text.Length && text[i + 1] == '*')
                {
                    int e = text.IndexOf("**", i + 2, StringComparison.Ordinal);
                    if (e > i + 2)
                    {
                        sb.Append("<strong>").Append(RenderInlineHtml(text.Substring(i + 2, e - i - 2))).Append("</strong>");
                        i = e + 2;
                        continue;
                    }
                }
                else if (c == '*' || c == '_')
                {
                    int e = text.IndexOf(c, i + 1);
                    if (e > i + 1)
                    {
                        sb.Append("<em>").Append(RenderInlineHtml(text.Substring(i + 1, e - i - 1))).Append("</em>");
                        i = e + 1;
                        continue;
                    }
                }
                else if (c == '[')
                {
                    int rb = text.IndexOf(']', i + 1);
                    if (rb > i + 1 && rb + 1 < text.Length && text[rb + 1] == '(')
                    {
                        int rp = text.IndexOf(')', rb + 2);
                        if (rp > rb)
                        {
                            string label = text.Substring(i + 1, rb - i - 1);
                            string url = text.Substring(rb + 2, rp - rb - 2);
                            sb.Append("<a href=\"").Append(EscapeAttribute(url)).Append("\">")
                              .Append(RenderInlineHtml(label)).Append("</a>");
                            i = rp + 1;
                            continue;
                        }
                    }
                }

                sb.Append(Escape(c.ToString()));
                i++;
            }
            return sb.ToString();
        }

        private static string Escape(string text)
        {
            if (string.IsNullOrEmpty(text))
            {
                return "";
            }
            return text.Replace("&", "&amp;").Replace("<", "&lt;").Replace(">", "&gt;");
        }

        private static string EscapeAttribute(string text)
        {
            return Escape(text).Replace("\"", "&quot;");
        }

        // -------------------------------------------------------------- PDF

        private static byte[] BuildPdf(string markdown, bool dark)
        {
            List<Block> blocks = ParseBlocks(markdown);
            var measurer = new TextMeasurer();
            try
            {
                var writer = new PdfPageWriter(612, 792, dark);
                Color headingColor = dark ? Color.FromArgb(158, 182, 255) : Color.FromArgb(17, 17, 17);
                Color bodyColor = dark ? Color.FromArgb(212, 212, 212) : Color.FromArgb(34, 34, 34);
                Color quoteColor = dark ? Color.FromArgb(160, 160, 160) : Color.FromArgb(85, 85, 85);
                Color codeColor = dark ? Color.FromArgb(126, 158, 106) : Color.FromArgb(40, 40, 40);
                double y = 738;
                foreach (Block block in blocks)
                {
                    double before;
                    double after;
                    double size;
                    double indent = 0;
                    string family = "Arial";
                    FontStyle style = FontStyle.Regular;
                    string prefix = null;
                    Color color = bodyColor;

                    switch (block.Kind)
                    {
                        case BlockKind.Heading:
                            size = block.Level == 1 ? 20 : (block.Level == 2 ? 16 : (block.Level == 3 ? 14 : 12));
                            before = block.Level == 1 ? 14 : 10;
                            after = 6;
                            style = FontStyle.Bold;
                            color = headingColor;
                            break;
                        case BlockKind.Paragraph:
                            size = 11;
                            before = 0;
                            after = 8;
                            break;
                        case BlockKind.Bullet:
                            size = 11;
                            before = 0;
                            after = 3;
                            indent = 14;
                            prefix = "\u2022";
                            break;
                        case BlockKind.Numbered:
                            size = 11;
                            before = 0;
                            after = 3;
                            indent = 18;
                            prefix = block.Number + ".";
                            break;
                        case BlockKind.Quote:
                            size = 11;
                            before = 2;
                            after = 6;
                            indent = 14;
                            style = FontStyle.Italic;
                            color = quoteColor;
                            break;
                        case BlockKind.Code:
                            size = 9;
                            before = 6;
                            after = 8;
                            indent = 8;
                            family = "Courier New";
                            color = codeColor;
                            break;
                        default:
                            size = 11;
                            before = 0;
                            after = 8;
                            break;
                    }

                    if (y - before - size * 1.35 < 54)
                    {
                        writer.NewPage();
                        y = 738;
                    }
                    y -= before;

                    string blockText = block.Kind == BlockKind.Code ? block.Text : StripInline(block.Text);
                    var lines = new List<string>();
                    double maxWidth = 612 - 108 - indent;
                    foreach (string rawLine in blockText.Split('\n'))
                    {
                        string line = (rawLine ?? "").Replace("\t", "    ").TrimEnd();
                        if (block.Kind == BlockKind.Code)
                        {
                            lines.AddRange(WrapCode(line, measurer, family, size, style, maxWidth));
                        }
                        else
                        {
                            lines.AddRange(WrapParagraph(line, measurer, family, size, style, maxWidth));
                        }
                    }
                    if (lines.Count == 0)
                    {
                        lines.Add("");
                    }

                    for (int i = 0; i < lines.Count; i++)
                    {
                        double lineHeight = size * 1.35;
                        if (y - lineHeight < 54)
                        {
                            writer.NewPage();
                            y = 738;
                        }
                        if (i == 0 && prefix != null)
                        {
                            writer.AddText(prefix, family, size, style, 54, y, color);
                        }
                        writer.AddText(lines[i], family, size, style, 54 + indent, y, color);
                        y -= lineHeight;
                    }
                    y -= after;
                }
                return writer.Build();
            }
            finally
            {
                measurer.Dispose();
            }
        }

        private static List<string> WrapParagraph(string line, TextMeasurer measurer,
            string family, double size, FontStyle style, double maxWidth)
        {
            var result = new List<string>();
            if (line.Length == 0)
            {
                result.Add("");
                return result;
            }

            string[] words = line.Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
            string current = "";
            foreach (string word in words)
            {
                string candidate = current.Length == 0 ? word : current + " " + word;
                if (measurer.Width(candidate, family, size, style) <= maxWidth)
                {
                    current = candidate;
                    continue;
                }

                if (current.Length > 0)
                {
                    result.Add(current);
                    current = "";
                }

                // A word wider than the line is split by measuring character by
                // character (one cached width per character) instead of re-measuring
                // every shorter prefix of the whole rest.
                string rest = word;
                while (rest.Length > 0)
                {
                    int fit = FitCount(rest, 0, measurer, family, size, style, maxWidth);
                    if (fit >= rest.Length)
                    {
                        break;
                    }
                    result.Add(rest.Substring(0, fit));
                    rest = rest.Substring(fit);
                }
                current = rest;
            }
            if (current.Length > 0)
            {
                result.Add(current);
            }
            if (result.Count == 0)
            {
                result.Add("");
            }
            return result;
        }

        /// <summary>
        /// How many characters from <paramref name="start"/> fit in maxWidth, at
        /// least one. Widths of single characters are cached, so a long unbroken
        /// token costs one measure per distinct character, not one per candidate.
        /// </summary>
        private static int FitCount(string text, int start, TextMeasurer measurer,
            string family, double size, FontStyle style, double maxWidth)
        {
            double width = 0;
            int i = start;
            for (; i < text.Length; i++)
            {
                double charWidth = measurer.CharWidth(text[i], family, size, style);
                if (i > start && width + charWidth > maxWidth)
                {
                    break;
                }
                width += charWidth;
            }
            return Math.Max(1, i - start);
        }

        private static List<string> WrapCode(string line, TextMeasurer measurer,
            string family, double size, FontStyle style, double maxWidth)
        {
            var result = new List<string>();
            if (line.Length == 0)
            {
                result.Add("");
                return result;
            }

            string rest = line;
            while (rest.Length > 0)
            {
                int fit = FitCount(rest, 0, measurer, family, size, style, maxWidth);
                result.Add(rest.Substring(0, fit));
                rest = rest.Substring(fit);
            }
            return result;
        }

        private static string StripInline(string text)
        {
            var sb = new StringBuilder();
            int i = 0;
            while (i < text.Length)
            {
                char c = text[i];
                if (c == '`')
                {
                    int e = text.IndexOf('`', i + 1);
                    if (e > i + 1)
                    {
                        sb.Append(text.Substring(i + 1, e - i - 1));
                        i = e + 1;
                        continue;
                    }
                }
                else if (c == '*' && i + 1 < text.Length && text[i + 1] == '*')
                {
                    int e = text.IndexOf("**", i + 2, StringComparison.Ordinal);
                    if (e > i + 2)
                    {
                        sb.Append(StripInline(text.Substring(i + 2, e - i - 2)));
                        i = e + 2;
                        continue;
                    }
                }
                else if (c == '*' || c == '_')
                {
                    int e = text.IndexOf(c, i + 1);
                    if (e > i + 1)
                    {
                        sb.Append(StripInline(text.Substring(i + 1, e - i - 1)));
                        i = e + 1;
                        continue;
                    }
                }
                else if (c == '[')
                {
                    int rb = text.IndexOf(']', i + 1);
                    if (rb > i + 1 && rb + 1 < text.Length && text[rb + 1] == '(')
                    {
                        int rp = text.IndexOf(')', rb + 2);
                        if (rp > rb)
                        {
                            string label = text.Substring(i + 1, rb - i - 1);
                            string url = text.Substring(rb + 2, rp - rb - 2);
                            sb.Append(StripInline(label));
                            if (url.Length > 0)
                            {
                                sb.Append(" (").Append(url).Append(")");
                            }
                            i = rp + 1;
                            continue;
                        }
                    }
                }
                sb.Append(c);
                i++;
            }
            return sb.ToString();
        }

        private static string PdfString(string text)
        {
            byte[] bytes = WinAnsi.GetBytes(text ?? "");
            var sb = new StringBuilder(bytes.Length + 2);
            sb.Append('(');
            foreach (byte b in bytes)
            {
                if (b == (byte)'(' || b == (byte)')' || b == (byte)'\\')
                {
                    sb.Append('\\').Append((char)b);
                }
                else if (b < 32 || b > 126)
                {
                    sb.Append('\\').Append(Convert.ToString(b, 8).PadLeft(3, '0'));
                }
                else
                {
                    sb.Append((char)b);
                }
            }
            sb.Append(')');
            return sb.ToString();
        }

        private static string Format(double value)
        {
            return value.ToString("0.###", CultureInfo.InvariantCulture);
        }

        private static string Rgb(Color color)
        {
            return Format(color.R / 255.0) + " " + Format(color.G / 255.0) + " " + Format(color.B / 255.0);
        }

        private sealed class PdfPageWriter
        {
            private readonly double _width;
            private readonly double _height;
            private readonly bool _dark;
            private readonly List<string> _pages = new List<string>();
            private readonly StringBuilder _current = new StringBuilder();

            public PdfPageWriter(double width, double height, bool dark)
            {
                _width = width;
                _height = height;
                _dark = dark;
                if (_dark)
                {
                    AppendBackground();
                }
            }

            public void AddText(string text, string family, double size, FontStyle style,
                double x, double y, Color color)
            {
                if (string.IsNullOrEmpty(text))
                {
                    return;
                }
                _current.Append(Rgb(color)).Append(" rg\n");
                _current.Append("BT /").Append(FontResource(family, style)).Append(' ')
                        .Append(Format(size)).Append(" Tf ")
                        .Append(Format(x)).Append(' ').Append(Format(y)).Append(" Td ")
                        .Append(PdfString(text)).Append(" Tj ET\n");
            }

            public void NewPage()
            {
                if (_current.Length > 0)
                {
                    _pages.Add(_current.ToString());
                    _current.Length = 0;
                    if (_dark)
                    {
                        AppendBackground();
                    }
                }
            }

            private void AppendBackground()
            {
                _current.Append(Rgb(Theme.Window)).Append(" rg 0 0 ")
                        .Append(Format(_width)).Append(' ').Append(Format(_height)).Append(" re f\n");
            }

            public byte[] Build()
            {
                if (_current.Length > 0 || _pages.Count == 0)
                {
                    _pages.Add(_current.ToString());
                    _current.Length = 0;
                }

                var builder = new PdfBuilder();
                builder.Add("<< /Type /Catalog /Pages 2 0 R >>");
                builder.Add("");
                builder.Add(FontObject("Helvetica"));
                builder.Add(FontObject("Helvetica-Bold"));
                builder.Add(FontObject("Helvetica-Oblique"));
                builder.Add(FontObject("Helvetica-BoldOblique"));
                builder.Add(FontObject("Courier"));

                var kids = new List<string>();
                foreach (string content in _pages)
                {
                    int contentId = builder.Add("<< /Length " + content.Length.ToString(CultureInfo.InvariantCulture) +
                        " >>\nstream\n" + content + "endstream");
                    int pageId = builder.Add("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 " +
                        Format(_width) + " " + Format(_height) + "] /Resources << /Font << /F1 3 0 R /F2 4 0 R " +
                        "/F3 5 0 R /F4 6 0 R /F5 7 0 R >> >> /Contents " + contentId + " 0 R >>");
                    kids.Add(pageId + " 0 R");
                }
                builder.Set(2, "<< /Type /Pages /Kids [" + string.Join(" ", kids.ToArray()) +
                    "] /Count " + kids.Count.ToString(CultureInfo.InvariantCulture) + " >>");
                return builder.Build();
            }

            private static string FontObject(string baseFont)
            {
                return "<< /Type /Font /Subtype /Type1 /BaseFont /" + baseFont +
                    " /Encoding /WinAnsiEncoding >>";
            }

            private static string FontResource(string family, FontStyle style)
            {
                if (string.Equals(family, "Courier New", StringComparison.Ordinal))
                {
                    return "F5";
                }
                bool bold = (style & FontStyle.Bold) != 0;
                bool italic = (style & FontStyle.Italic) != 0;
                if (bold && italic)
                {
                    return "F4";
                }
                if (bold)
                {
                    return "F2";
                }
                if (italic)
                {
                    return "F3";
                }
                return "F1";
            }
        }

        private sealed class PdfBuilder
        {
            private readonly List<byte[]> _objects = new List<byte[]>();

            public int Add(string body)
            {
                _objects.Add(Encoding.ASCII.GetBytes(body));
                return _objects.Count;
            }

            public void Set(int id, string body)
            {
                _objects[id - 1] = Encoding.ASCII.GetBytes(body);
            }

            public byte[] Build()
            {
                using (var stream = new MemoryStream())
                {
                    Write(stream, "%PDF-1.4\n");
                    stream.Write(new byte[] { 0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A }, 0, 6);

                    var offsets = new List<int>();
                    for (int i = 0; i < _objects.Count; i++)
                    {
                        offsets.Add((int)stream.Position);
                        Write(stream, (i + 1).ToString(CultureInfo.InvariantCulture) + " 0 obj\n");
                        stream.Write(_objects[i], 0, _objects[i].Length);
                        Write(stream, "\nendobj\n");
                    }

                    int xref = (int)stream.Position;
                    Write(stream, "xref\n0 " + (_objects.Count + 1).ToString(CultureInfo.InvariantCulture) + "\n");
                    Write(stream, "0000000000 65535 f \n");
                    foreach (int offset in offsets)
                    {
                        Write(stream, offset.ToString("D10", CultureInfo.InvariantCulture) + " 00000 n \n");
                    }
                    Write(stream, "trailer\n<< /Size " + (_objects.Count + 1).ToString(CultureInfo.InvariantCulture) +
                        " /Root 1 0 R >>\n");
                    Write(stream, "startxref\n" + xref.ToString(CultureInfo.InvariantCulture) + "\n%%EOF\n");
                    return stream.ToArray();
                }
            }

            private static void Write(Stream stream, string text)
            {
                byte[] bytes = Encoding.ASCII.GetBytes(text);
                stream.Write(bytes, 0, bytes.Length);
            }
        }

        private sealed class TextMeasurer : IDisposable
        {
            private readonly Bitmap _bitmap;
            private readonly Graphics _graphics;
            private readonly Dictionary<string, Font> _fonts = new Dictionary<string, Font>();
            private readonly Dictionary<string, double> _charWidths = new Dictionary<string, double>();

            public TextMeasurer()
            {
                _bitmap = new Bitmap(1, 1);
                _graphics = Graphics.FromImage(_bitmap);
                _graphics.PageUnit = GraphicsUnit.Point;
            }

            public double Width(string text, string family, double size, FontStyle style)
            {
                if (string.IsNullOrEmpty(text))
                {
                    return 0;
                }
                Font font = GetFont(family, size, style);
                return _graphics.MeasureString(text, font, PointF.Empty, StringFormat.GenericTypographic).Width;
            }

            /// <summary>The width of one character, measured once per character and font.</summary>
            public double CharWidth(char c, string family, double size, FontStyle style)
            {
                string key = family + "|" + style + "|" + size.ToString("0.###", CultureInfo.InvariantCulture) + "|" + (int)c;
                double width;
                if (!_charWidths.TryGetValue(key, out width))
                {
                    Font font = GetFont(family, size, style);
                    width = _graphics.MeasureString(c.ToString(), font, PointF.Empty, StringFormat.GenericTypographic).Width;
                    _charWidths[key] = width;
                }
                return width;
            }

            private Font GetFont(string family, double size, FontStyle style)
            {
                string key = family + "|" + style + "|" + size.ToString("0.###", CultureInfo.InvariantCulture);
                Font font;
                if (!_fonts.TryGetValue(key, out font))
                {
                    try
                    {
                        font = new Font(family, (float)size, style, GraphicsUnit.Point);
                    }
                    catch (ArgumentException)
                    {
                        FontFamily fallback = family == "Courier New"
                            ? FontFamily.GenericMonospace
                            : FontFamily.GenericSansSerif;
                        font = new Font(fallback, (float)size, style, GraphicsUnit.Point);
                    }
                    _fonts[key] = font;
                }
                return font;
            }

            public void Dispose()
            {
                foreach (Font font in _fonts.Values)
                {
                    font.Dispose();
                }
                _graphics.Dispose();
                _bitmap.Dispose();
            }
        }

        // ---------------------------------------------------------- markdown

        private enum BlockKind
        {
            Paragraph,
            Heading,
            Bullet,
            Numbered,
            Quote,
            Code
        }

        private sealed class Block
        {
            public readonly BlockKind Kind;
            public readonly int Level;
            public readonly int Number;
            public readonly string Text;

            public Block(BlockKind kind, int level, int number, string text)
            {
                Kind = kind;
                Level = level;
                Number = number;
                Text = text ?? "";
            }
        }

        private static List<Block> ParseBlocks(string markdown)
        {
            var blocks = new List<Block>();
            string text = (markdown ?? "").Replace("\r\n", "\n").Replace('\r', '\n');
            string[] lines = text.Split('\n');
            var paragraph = new StringBuilder();

            for (int i = 0; i < lines.Length; i++)
            {
                string line = lines[i].Trim();
                if (line.StartsWith("```", StringComparison.Ordinal))
                {
                    FlushParagraph(blocks, paragraph);
                    var code = new StringBuilder();
                    i++;
                    while (i < lines.Length && !lines[i].Trim().StartsWith("```", StringComparison.Ordinal))
                    {
                        if (code.Length > 0)
                        {
                            code.Append('\n');
                        }
                        code.Append(lines[i]);
                        i++;
                    }
                    blocks.Add(new Block(BlockKind.Code, 0, 0, code.ToString()));
                    continue;
                }
                if (line.Length == 0)
                {
                    FlushParagraph(blocks, paragraph);
                    continue;
                }
                if (i + 1 < lines.Length)
                {
                    string under = lines[i + 1].Trim();
                    if (IsUnderline(under, '='))
                    {
                        FlushParagraph(blocks, paragraph);
                        blocks.Add(new Block(BlockKind.Heading, 1, 0, line));
                        i++;
                        continue;
                    }
                    if (IsUnderline(under, '-'))
                    {
                        FlushParagraph(blocks, paragraph);
                        blocks.Add(new Block(BlockKind.Heading, 2, 0, line));
                        i++;
                        continue;
                    }
                }

                int hashes = 0;
                while (hashes < line.Length && hashes < 6 && line[hashes] == '#')
                {
                    hashes++;
                }
                if (hashes > 0 && hashes < line.Length && (line[hashes] == ' ' || line[hashes] == '\t'))
                {
                    FlushParagraph(blocks, paragraph);
                    blocks.Add(new Block(BlockKind.Heading, hashes, 0, line.Substring(hashes).Trim()));
                    continue;
                }

                string item;
                int number;
                if (TryBullet(line, out item))
                {
                    FlushParagraph(blocks, paragraph);
                    blocks.Add(new Block(BlockKind.Bullet, 0, 0, item));
                    continue;
                }
                if (TryNumbered(line, out number, out item))
                {
                    FlushParagraph(blocks, paragraph);
                    blocks.Add(new Block(BlockKind.Numbered, 0, number, item));
                    continue;
                }
                if (line[0] == '>')
                {
                    FlushParagraph(blocks, paragraph);
                    blocks.Add(new Block(BlockKind.Quote, 0, 0, line.Substring(1).Trim()));
                    continue;
                }

                if (paragraph.Length > 0)
                {
                    paragraph.Append('\n');
                }
                paragraph.Append(line);
            }

            FlushParagraph(blocks, paragraph);
            return blocks;
        }

        private static void FlushParagraph(List<Block> blocks, StringBuilder paragraph)
        {
            if (paragraph.Length == 0)
            {
                return;
            }
            blocks.Add(new Block(BlockKind.Paragraph, 0, 0, paragraph.ToString()));
            paragraph.Length = 0;
        }

        private static bool IsUnderline(string line, char c)
        {
            if (line.Length < 2)
            {
                return false;
            }
            for (int i = 0; i < line.Length; i++)
            {
                if (line[i] != c)
                {
                    return false;
                }
            }
            return true;
        }

        private static bool TryBullet(string line, out string text)
        {
            text = null;
            if (line.Length < 2)
            {
                return false;
            }
            if ((line[0] == '-' || line[0] == '*' || line[0] == '+') &&
                (line[1] == ' ' || line[1] == '\t'))
            {
                text = line.Substring(1).Trim();
                return true;
            }
            return false;
        }

        private static bool TryNumbered(string line, out int number, out string text)
        {
            number = 1;
            text = null;
            int i = 0;
            while (i < line.Length && char.IsDigit(line[i]))
            {
                i++;
            }
            if (i == 0 || i + 1 >= line.Length || line[i] != '.' ||
                (line[i + 1] != ' ' && line[i + 1] != '\t'))
            {
                return false;
            }
            int parsed;
            if (int.TryParse(line.Substring(0, i), NumberStyles.Integer, CultureInfo.InvariantCulture, out parsed))
            {
                number = parsed;
            }
            text = line.Substring(i + 1).Trim();
            return true;
        }
    }
}
