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
  a name another note already uses becomes `Name 2.md`.
- **Notes list** with an orange selection bar and a page glyph per note, sorted by name.
  When the notes outgrow the panel the scrollbar is dark like the rest of the window.
- **Toolbar**: new note (`+`), focus search, delete note (asks first), and a book
  button that opens the welcome guide (recreating it if it was deleted).
- **Search or create**: the box above the list filters as you type; `Enter` opens the
  best match, or creates a note named after the query when nothing matches.
- **Markdown editing**: word wrap always on, setext/ATX headings, bullets,
  quotes, fenced code, bold/italic, inline code and links are coloured. The
  document stays plain text; colours are presentation only.
- **Autosave**: changes are written 10 seconds after you stop typing, and
  immediately when you switch notes, press `Ctrl+S` or close the window.
- **Font and size pickers** above the editor, remembered between runs.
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
```

`ui-smoke.ps1` covers first-run seeding, note creation, autosave timing, search
filtering, deletion, the empty state, Ctrl+S, search-to-create, window resizing
and the restored size. `font-picker.ps1` measures that the font popup opens
without freezing the UI, then checks the chosen font in the settings file, on the
pill and after a restart. `welcome.ps1` checks the seeded guide, its markdown
samples, the word count in the status bar, and that deleting it and pressing the
book button brings it back. `hover.ps1` sweeps the mouse down the note list and
checks that the selection bar keeps its orange, only the row under the cursor is
tinted, the rows it left are back to the window colour, and the strip under the
last note stays background. `scrollbar.ps1` gives the list 40 notes and measures
that the scrollbar it draws is dark. `notes-io.ps1` checks the storage edge
cases: a note that cannot be read never takes over the editor, typing then saving
leaves the other note alone, no `.tmp` files are left behind, and deleting the
notes folder under the running app neither raises an error dialog nor stops new
notes from being created. `titles.ps1` checks that the first line names the file:
autosave and Ctrl+S move the note, a taken name becomes `Name 2.md` without touching
the other note, an empty first line and a heading mark are handled, and switching
notes saves the outgoing note under its new name. All seven run against a copy of
the exe in `%TEMP%\...` so your own notes are never touched.
