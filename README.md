# rNotes

A small, portable Markdown note taker for Windows (.NET Framework 4.8.1, WinForms).

Notes are plain `.md` files in a `notes` folder next to `rNotes.exe`, each named after
its own first line. The window is a dark two-pane layout: the note list and toolbar on
the left, the editor on the right.

## Features

- **The first line names the note**: a note that starts with `Groceries` is stored as
  `Groceries.md`, and the file is renamed the next time the note is saved when the
  first line changes. A leading `#` heading mark is dropped, characters Windows
  forbids become spaces, a first line with no usable name leaves the file alone, and
  a name another note already uses becomes `Name 2.md`. When a note has to take a
  numbered name, its first line is updated to carry the same number (`Groceries 2`),
  so the document and its file keep naming each other. A new note starts life named
  `New Note - <guid>` until its first line gives it a name.
- **Startup scan**: every note is read when the app opens; whitespace before its
  first line (blank lines, indentation) is removed, and the file is renamed to the
  name its first line asks for. A note already carrying its title's name is left
  alone, and a note that cannot be read or rewritten is skipped.
- **Long titles stop at 250 characters**: the whole file name, including `.md` and
  any ` 2` suffix, is capped at 250 characters, both on the startup scan and when a
  save follows a long first line.
- **Notes list** with an orange selection bar and a page glyph per note, sorted by name.
  When the notes outgrow the panel the scrollbar is dark like the rest of the window.
- **Reopens where you left off**: the note that was open when the app closed is the
  one that opens next time. A note deleted since, or a `last=` path outside this
  notes folder (a copied portable folder), falls back to the first note.
- **Toolbar**: new note (`+`), focus search, delete note (asks first), a book
  button that opens the welcome guide (recreating it if it was deleted), and a gear
  button that opens the settings window.
- **Editor toolbar**: two export icons above the editor write the open note as a
  standalone HTML page or a PDF into the `exports` folder beside the exe. A small
  dialog centred on the main window asks whether the export should use light or
  dark colours, and the chosen scheme is written into the file. When a file of that
  name is already in the folder, a second dialog asks whether to overwrite it or
  keep both, in which case the new export takes the first free numbered name
  (`Name 2.html`, `Name 3.html`, ...). The HTML export
  keeps headings, lists, quotes, code blocks, links and inline formatting; the PDF
  export lays the same structure out on Letter pages with built-in fonts. The PDF
  uses WinAnsi text, so characters outside that range become `?`; the HTML export
  keeps full UTF-8.
- **Search in the note**: the box at the right of the editor toolbar highlights
  every match in the open note, with the current match stronger. Enter or F3 moves
  to the next match, Shift+Enter to the previous one, and Escape or the X clears
  the search. The sidebar search box has the same X, which clears the filter and
  shows every note again.
- **Search or create**: the box above the list filters as you type; `Enter` opens the
  best match, or creates a note named after the query when nothing matches.
- **Markdown editing**: word wrap always on, setext/ATX headings, bullets,
  quotes, fenced code, bold/italic, inline code and links are coloured. The
  document stays plain text; colours are presentation only.
- **Autosave**: changes are written 10 seconds after you stop typing, and
  immediately when you switch notes, press `Ctrl+S` or close the window.
- **Settings window** behind the gear: pick an installed font family and size from
  dark lists; the choice applies to the editor immediately and is remembered
  between runs. The window opens centred on the main window, even after being
  hidden and shown again.
- **Zoom with `Ctrl`+wheel**: wheel up over the editor steps to the next font size,
  wheel down to the previous one; the choice is written to `rnotes.cfg` when the
  wheel stops.
- **Welcome guide**: seeded on first run as `Welcome to rNotes.md` with an example of
  every markdown feature and the characters needed to write it; the book button
  brings it back when you want it again.
- **Current line marker**: a thin orange tick in the editor gutter, with the
  caret position and a live word count in the status bar.
- **Resizable window** that remembers its size, position, maximised state and
  sidebar width in `rnotes.cfg`.

## Portable by design

Everything lives beside the executable:

```
rNotes.exe
rNotes.exe.config
rnotes.cfg      settings (created on first run)
notes\          your notes as .md files
exports\        HTML and PDF exports (created on the first export)
```

Copy the folder to another machine and the notes come with it. Deleting
`rnotes.cfg` only resets window size and font preferences. If the `notes` folder
is removed while the app is running it is recreated on the next note; saves go
through a temporary file and a replace, so an interrupted save cannot truncate a
note.

## Keyboard

| Key | Action |
| --- | --- |
| `Ctrl+N` | New note |
| `Ctrl+F` | Focus the search box |
| `Ctrl+S` | Save now |
| `Ctrl`+wheel | Larger (`up`) or smaller (`down`) editor font |
| `Ctrl+Shift+F` | Focus the in-note search |
| `Enter` in the in-note search | Next match |
| `Shift+Enter` in the in-note search | Previous match |
| `Esc` in the in-note search | Clear the search |
| `F3` | Next match, or focus the in-note search |
| `X` in either search box | Clear the search |
| `Enter` in search | Open the match, or create a note |
| `Esc` in search | Clear the filter |
| `Enter` in the list | Move focus into the editor |
| `Delete` in the list | Delete the selected note |

## Build

Requires the .NET Framework 4.8.1 targeting pack (the .NET SDK alone is enough,
Visual Studio is not).

```
dotnet build rNotes.sln -c Release
```

The executable lands in `bin\Release\net481\rNotes.exe`.

The build number increments on every compile (`buildnumber.txt`), so the version
runs `0.1.z` where `z` counts builds; the assembly version, the file version and
the status bar all read the same number.

## Tests

The UI harnesses drive the real executable with mouse and keyboard input and
write screenshots plus `PASS`/`FAIL` lines (exit code = number of failures):

```
powershell -NoProfile -ExecutionPolicy Bypass -File tests/ui-smoke.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/font-picker.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/welcome.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/hover.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/scrollbar.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/notes-io.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/titles.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/restore.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/menus.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/trim.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/close-guard.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/zoom-center.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/long-name.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/exports.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/find.ps1
```

`ui-smoke.ps1` covers first-run seeding, note creation, autosave timing, search
filtering, deletion, the empty state, Ctrl+S, search-to-create, window resizing
and the restored size. `font-picker.ps1` opens the settings window from the gear,
walks the font family and size lists with the arrow keys, checks that each pick
reaches the settings file and survives a restart, and that a font name that no
longer exists falls back to a real family that is recorded in the settings.
`welcome.ps1` checks the seeded guide, its markdown
samples, the word count in the status bar, and that deleting it and pressing the
book button brings it back. `hover.ps1` sweeps the mouse down the note list and
checks that the selection bar keeps its orange, only the row under the cursor is
tinted, the rows it left are back to the window colour, and the strip under the
last note stays background. `scrollbar.ps1` gives the list 40 notes and measures
that the scrollbar it draws is dark. `notes-io.ps1` checks the storage edge
cases: a note that cannot be read never takes over the editor, typing then saving
leaves the other note alone, no `.tmp` files are left behind, deleting the
notes folder under the running app neither raises an error dialog nor stops new
notes from being created, and a create from the search box with an unusable folder
reports in the status bar instead of opening the error dialog. `titles.ps1` checks that the first line names the file:
autosave and Ctrl+S move the note, a taken name becomes `Name 2.md` without touching
the other note, an empty first line and a heading mark are handled, and switching
notes saves the outgoing note under its new name. `restore.ps1` checks that the last
note reopens, and that a deleted note or a `last=` path outside the notes folder
falls back to the first note. `menus.ps1` opens and closes the settings window
twelve times and measures the process's GDI and USER counts, so a window that is
built anew and never released shows up as growth. `trim.ps1` checks that a
startup scan strips blank lines and indentation before every note's first line,
leaves the rest of each body alone, does not rewrite an already-clean note, and
leaves no temporary files behind. `close-guard.ps1` locks a
note, types, closes the window and checks that the warning appears, that declining
keeps the window and its text, and that the edit saves once the lock is gone.
`zoom-center.ps1` checks that Ctrl+wheel steps the saved size up and down and that
the settings window's centre matches the main window's centre on repeated opens.
`long-name.ps1` gives a note a 300-character first line and checks that the startup
scan and an autosave both produce a 250-character file name without truncating the
note text. `exports.ps1` clicks both editor export icons, checks that the theme
dialog is centred, chooses light for HTML and dark for PDF, and checks the HTML
structure, the PDF header, page objects, fonts, dark background and xref, plus that
the note file is untouched. It also exports each format twice: Overwrite replaces
the file and leaves no copy, Keep both writes `Alpha 2.html` and `Alpha 2.pdf`
without touching the first files, a third HTML export skips to `Alpha 3.html`,
and Escape cancels before the theme dialog. `find.ps1` drives both search boxes: the sidebar filter
and its X, match counts, Enter, F3 and Shift+Enter navigation, the in-note X, the
no-match message and Escape. All fifteen run against a copy of the exe in
`%TEMP%\...` so your own notes are never touched.
