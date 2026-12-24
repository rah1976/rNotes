# rNotes

A small, portable Markdown note taker for Windows (.NET Framework 4.8.1, WinForms).

Notes are plain `.md` files in `notes` beside `rNotes.exe`, each named after its
own first line. Everything else the app writes or ships lives in the `rNotes`
folder beside them. The window is a dark two-pane layout: the note list and
toolbar on the left, the editor on the right.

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
  standalone HTML page or a PDF into `rNotes\exports` beside the exe. A small
  dialog centred on the main window asks whether the export should use light or
  dark colours, and the chosen scheme is written into the file. When a file of that
  name is already in the folder, a second dialog asks whether to overwrite it or
  keep both, in which case the new export takes the first free numbered name
  (`Name 2.html`, `Name 3.html`, ...). The HTML export
  keeps headings, lists, quotes, code blocks, links and inline formatting; the PDF
  export lays the same structure out on Letter pages with built-in fonts. The PDF
  uses WinAnsi text, so characters outside that range become `?`; the HTML export
  keeps full UTF-8.
- **Find and replace in the note**: `Ctrl+F` puts the caret in the box at the right
  of the editor toolbar and searches the open note's content as you type,
  highlighting the matches (up to 5,000 are marked), with the current match
  stronger. Enter or F3 moves through every match, Shift+Enter to the previous one.
  `Ctrl+R` opens the replace row under the editor toolbar: Replace (or Enter in the
  replacement box) replaces the current match and selects the next one, Replace all
  replaces every match, and the `Aa` button beside the find box makes finding and
  replacing match case. The find and replace text stay in their boxes when the note
  switches, so the same string can be found or replaced in the next note without
  retyping it. Escape in the editor or in a box clears both texts and the highlights
  and hides the replace row; the X in the find box clears only the search, the X in
  the replace box only the replacement. The sidebar search box has the same X, which
  clears the filter and shows every note again.
- **Search or create**: the box above the list filters as you type; `Enter` opens the
  best match, or creates a note named after the query when nothing matches.
- **Markdown editing**: word wrap always on, setext/ATX headings, bullets,
  quotes, fenced code, bold/italic, inline code and links are coloured. The
  document stays plain text; colours are presentation only.
- **Autosave**: changes are written 5 seconds after you stop typing, and
  immediately when you switch notes, press `Ctrl+S` or close the window. The
  delay is chosen in the settings window: 5, 10, 15, 30 or 60 seconds.
- **Settings window** behind the gear: pick the font face, the font size, the
  autosave delay and whether the editor shows line numbers. The settings
  apply immediately and are remembered between runs.
  Monaco keeps the dark palette and word wrap, adds a minimap-free markdown
  view, and answers `Ctrl+S`, `Ctrl+N`, `Ctrl+F`, `Ctrl+R`, `Ctrl+Shift+F`, `F3`
  and `Ctrl`+wheel. The caret position in every note is remembered too, so a note
  reopens where you left it, even after a restart.
- **Monaco is bundled**: the editor page and Monaco's files ship as plain files
  in `rNotes\lib\editor\` and the WebView2 assemblies and native loader in
  `rNotes\lib\dlls\` beside the exe, laid out by the build, so nothing is
  unpacked at startup and no network or installer is needed. It runs in the
  Microsoft Edge WebView2 Runtime; if that runtime is missing, or the WebView2
  or editor files are not beside the exe, rNotes says so before opening a note
  and stops, rather than falling back to a second editor. Monaco headings are
  bold and grow with their level (H1 to H4); a heading too long to fit at a
  larger size stays at body size so its wrapping stays exact.
- **Zoom with `Ctrl`+wheel**: wheel up over the editor steps to the next font size,
  wheel down to the previous one; the choice is written to the settings file
  (`rNotes\lib\cfg\rnotes.cfg`) when the wheel stops.
- **Welcome guide**: seeded on first run as `Welcome to rNotes.md` with an example of
  every markdown feature and the characters needed to write it; the book button
  brings it back when you want it again.
- **Focus follows the note**: clicking a note in the list, or pressing `Enter`
  on it, puts the caret in the editor. Each note remembers where its caret was
  when you left it, and the position survives a restart.
- **Status bar**: the note count and messages on the left; the caret's line and
  column, a live word count and the version on the right.
- **Resizable window** that remembers its size, position, maximised state and
  sidebar width in the settings file.

## Portable by design

Everything lives beside the executable, and everything the app writes lives in
the one `rNotes` folder beside it:

```
rNotes.exe
rNotes.exe.config
notes\                  your notes as .md files
rNotes\                 everything else the app writes and the files it ships with
  exports\              HTML and PDF exports
  lib\                  everything that is not a note or an export
    cfg\                settings and caret positions
      rnotes.cfg        settings and per-note caret positions (created on first run)
    dlls\               the WebView2 assemblies and native loader (ship with the app)
    editor\             Monaco as plain files (ship with the app)
    webview2\           the WebView2 browser profile, created on first use
```

Copy the folder to another machine and the notes come with it. Deleting
`rNotes\lib\cfg\rnotes.cfg` only resets window size, font and caret
preferences; deleting `rNotes\lib\webview2\` only costs a fresh browser profile
on the next start. Keep `rNotes\lib\dlls\` and `rNotes\lib\editor\` with the
exe: they are part of the app, nothing is unpacked from it, and a folder that
lost one of those files reports the missing file and stops. Monaco needs the
Edge WebView2 Runtime; if the runtime is missing, install the Evergreen WebView2
Runtime from Microsoft (it is present on Windows 11 by default) before starting
rNotes.

Folders from older layouts (`exports\`, `editor\`, `webview2\` and the WebView2
DLLs beside the exe, notes kept in `rNotes\notes`, the previous `rNotes\dlls`
and `rNotes\editor`, and the `rnotes.cfg` beside the exe) are brought into the
current places on the first start: notes move out to `notes\` beside the exe,
exports and settings into `rNotes\`, and an old editor cache is dropped because
the editor ships as files now. The last-open note and the caret positions in the
settings file follow a moved notes folder, so upgrading keeps the notes and
where you were.

If the `notes` folder
is removed while the app is running it is recreated on the next note; saves go
through a temporary file and a replace, so an interrupted save cannot truncate a
note.

## Keyboard

| Key | Action |
| --- | --- |
| `Ctrl+N` | New note |
| `Ctrl+F` | Find in the note |
| `Ctrl+R` | Find and replace in the note |
| `Ctrl+S` | Save now |
| `Ctrl`+wheel | Larger (`up`) or smaller (`down`) editor font |
| `Ctrl+Shift+F` | Focus the sidebar search box (search notes) |
| `Enter` in the find box | Next match |
| `Shift+Enter` in the find box | Previous match |
| `Enter` in the replace box | Replace the current match, then next |
| `Esc` in the find or replace box, or in the editor | Clear find and replace |
| `F3` | Next match, or focus the find box |
| `X` in the find box | Clear the search |
| `X` in the replace box | Clear the replacement |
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

The build restores `Microsoft.Web.WebView2` and lays the portable folder out in
`bin\Release\net481\`: `rNotes.exe` and `rNotes.exe.config` beside
`rNotes\lib\dlls\` (the WebView2 assemblies and native loader) and
`rNotes\lib\editor\` (Monaco, unpacked at build time from `assets\monaco.zip`
plus `assets\monaco-index.html`). Every file is there before the app starts;
nothing is packed into the exe or unpacked at runtime, and no `.pdb` is
produced. The build clears runtime state an earlier run left behind (notes,
exports, settings and the browser profile), so the folder is the folder that
ships: copy all of it, not just `rNotes.exe`. The build is x64 so the WebView2
loader matches the 64-bit browser runtime.

The build number increments on every compile (`buildnumber.txt`), so the version
runs `1.1.z` where `z` counts builds; the assembly version, the file version and
the status bar all read the same number.

## Tests

### Check before running

Never run a harness without first reading `..\test_status.txt`. The file
holds one of four values, and it decides what may be run in this session:

| Value | What may run |
| --- | --- |
| `all tests` | Anything: the quick tier, `-Full`, or any single harness. |
| `only this feature` | Only the harnesses that cover the feature just changed. |
| `only this feature and related` | Those harnesses plus the ones sharing the same code path or neighbouring area. |
| `none` | No harness at all; the baseline stays documented, not re-run. |

Read the status file before every test run, including a single harness and
`-Only`, and run only what it authorises. A missing or unrecognised value is
treated like `none`: ask rather than assume. The file is outside the repo and
is not committed with it.

The UI harnesses drive the real executable with mouse and keyboard input and
write screenshots plus `PASS`/`FAIL` lines (exit code = number of failures). One
command runs them and times each:

```
powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-suite.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-suite.ps1 -Full
powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-suite.ps1 -Only find,titles
powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-suite.ps1 -List
```

The suite has two tiers so a small change does not pay for the whole sweep. The
default run is the quick tier - `ui-smoke`, `notes-io`, `find`, `replace`,
`exports`, `close-guard` and `titles`, about three and a half minutes - and
covers the ordinary note flows. The other harnesses are on demand: `-Full` runs
all twenty-three (about nine minutes), and `-Only` names any harness
or leading fragment for the area a change touches (`-Only monaco` after an editor or
handshake change, `-Only exports,export-speed` for the exporters, `-Only
switch-race` for the note-switch handshake). `-List` prints the two tiers.

The suite prints one line per harness (`PASS` count, `FAIL` count, seconds),
repeats the failures at the end, keeps each harness's full output in
`tests/logs\`, and exits with the total number of failed assertions. The
harnesses take the desktop's foreground window and type into it, so they run
one at a time; each keeps its own folder under `%TEMP%` so a run leaves your own
notes alone.

Every harness waits on the effect it is about to assert - the settings window
appearing, a key reaching `rnotes.cfg`, the notes folder settling after a save,
the app draining its input queue - through `tests/waits.ps1`, and only falls back
to the old fixed sleep once its allowance is spent. A fixed sleep is used where
the test asserts that something did *not* happen (no save before the autosave
delay) or where the app is genuinely busy (the ~3 s WebView2 start). Each
harness takes the foreground with `AltBring` (attaching to the foreground and the
target thread, raising and focusing the window) - no key is injected to unlock
the foreground, because a stale Alt state turns the next `SendKeys` chord into
an Alt combination.

A single harness still runs on its own:

```
powershell -NoProfile -ExecutionPolicy Bypass -File tests/ui-smoke.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/autosave.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/font-picker.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/welcome.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/hover.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/scrollbar.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/notes-io.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/titles.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/restore.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/layout.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/menus.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/trim.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/close-guard.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/zoom-center.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/long-name.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/exports.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/export-speed.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/find.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/replace.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/find-many.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/monaco.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/focus-caret.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests/switch-race.ps1
```

`ui-smoke.ps1` covers first-run seeding, note creation, autosave timing, search
filtering, deletion, the empty state, Ctrl+S, search-to-create, window resizing
and the restored size. `autosave.ps1` checks the 5-second default recorded in the
settings file, picks 10 seconds for Autosave in the settings window and confirms
`autosave=10` is saved and the list opens on it after a restart, then types and
checks the note is still unwritten past the old 5-second mark and is saved by the
10-second one, before returning the choice to 5 seconds. `font-picker.ps1` opens
the settings window from the gear,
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
falls back to the first note. `layout.ps1` checks the release layout: a fresh copy
seeds `notes\` beside the exe, creates nothing under `rNotes\notes`, and leaves
`rNotes\lib\editor` byte-for-byte untouched (nothing is extracted at startup); a
folder in the previous layout has its notes brought out of `rNotes\notes` and
merged with those beside the exe, its old editor caches and extraction marker
dropped, and `last=` and the caret positions in the settings file moved to the new
notes folder. `menus.ps1` opens and closes the settings window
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
and Escape cancels before the theme dialog; Tab to Cancel and Enter also cancels
without writing a file. `export-speed.ps1` calls the PDF exporter directly and
fails if an 8 000-character unbroken word, a 16 000-character one or a code block
with an 8 000-character line takes more than 1.5 s. `find.ps1` drives both search
boxes: Ctrl+F in the note, match counts, Enter, F3 and Shift+Enter navigation, the
Match case button, the find text surviving a note switch, Escape in the editor, the
find box X, the no-match message, and Ctrl+Shift+F for the sidebar filter and its
X. `replace.ps1` drives Ctrl+R: replacing the current match with Enter, Replace
all, the Match case option, the find and replace text surviving a note switch, the
replace box X clearing only the replacement, the find box X clearing only the
search, and Escape clearing both. `find-many.ps1` puts 1 200 matches in a note and
checks that the count is complete and that Shift+Enter from the first match jumps
to the last one, past Monaco's 999-match default limit. `monaco.ps1` starts the app,
checks that the WebView2 files ship in `rNotes\lib\dlls` and the Monaco files in
`rNotes\lib\editor`, proves the WebView2
window is alive, types and saves with `Ctrl+S` and autosave, searches inside the
note, hides and shows the line numbers from the settings window (checking the
gutter shift and the restart handshake), restarts, saves on a note switch and on
close, and proves a folder holding only the exe (or missing the WebView2 loader
or the editor page) reports the missing file and stops before showing a note.
`focus-caret.ps1` clicks
between notes and types without touching the editor first, checks that the caret
stays where it was left in each note, and restarts to prove those positions come
back from the settings file. `switch-race.ps1` types into a 3.4 MB note and clicks
another note row at once: the switch must not mark the new note dirty or let the
old note's text into it, and the keystroke must be saved with the note it was
typed in.
All twenty-three run against a copy of the app (the exe, `rNotes\lib\dlls` and
`rNotes\lib\editor`, see `tests/app.ps1`) and the WebView2 Runtime in
`%TEMP%\...` so your own notes are never touched.
