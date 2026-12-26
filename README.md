# rNotes

A small, 100% portable Markdown note taker for Windows (.NET Framework 4.8.1,
WinForms). The window is a dark two-pane layout: the note list and toolbar on the
left, a Monaco editor on the right. Notes are plain `.md` files, each named after
its own first line, and the app operates only within its own folder.

> **AI notice:** rNotes was created using AI. Its code, tests and documentation
> were written with Hermes Agent (Nous Research) working under the author's
> direction.

## Features

- **The first line names the note**: a note starting `Groceries` is stored as
  `Groceries.md` and renamed on the next save when the first line changes. A
  leading `#` is dropped, characters Windows forbids become spaces, an unusable
  first line leaves the file alone, and a taken name becomes `Name 2.md` (the
  first line is updated to carry the same number). A new note starts as
  `New Note - <guid>` until its first line gives it a name.
- **Startup scan**: whitespace before each note's first line is removed, the file
  is renamed to the name its first line asks for, and a note that cannot be read
  or rewritten is skipped.
- **Long titles stop at 250 characters**: the whole file name, including `.md`
  and any ` 2` suffix.
- **Notes list** with an orange selection bar, a page glyph per note, sorted by
  name, and a dark scrollbar.
- **Reopens where you left off**: the last open note and each note's caret
  position survive a restart; a deleted note or a path outside this notes folder
  falls back to the first note.
- **Toolbar**: new note (`+`), focus search, delete note (asks first), the
  welcome guide (recreated if deleted), and settings (gear).
- **Editor toolbar**: export the open note as HTML or PDF into `rNotes\exports`.
  A dialog asks for light or dark colours; an existing file asks overwrite or
  keep both (`Name 2.html`, ...). HTML keeps headings, lists, quotes, code,
  links, inline formatting and full UTF-8. PDF lays the same structure out on
  Letter pages with built-in WinAnsi fonts (other characters become `?`).
- **Find and replace**: `Ctrl+F` searches as you type and highlights matches (up
  to 5,000, the current one stronger); Enter/F3 next, Shift+Enter previous.
  `Ctrl+R` opens the replace row (Replace, Replace all); `Aa` toggles match case.
  Find and replace text stays in the boxes across note switches; `Esc` clears
  both and hides the row; the X in each box clears only that text. The sidebar
  search box has the same X.
- **Search or create**: the box above the list filters as you type; `Enter`
  opens the best match or creates a note named after the query.
- **Markdown editing**: word wrap always on; headings, bullets, quotes, fenced
  code, bold/italic, inline code and links are coloured; the document stays
  plain text. Monaco heading sizes grow H1-H4; headings too long for the larger
  size stay at body size so wrapping stays exact.
- **Autosave**: 5 seconds after you stop typing, and immediately on note switch,
  `Ctrl+S` or close. The delay is selectable: 5, 10, 15, 30 or 60 seconds.
- **Settings** (gear): font face, font size, autosave delay and line numbers;
  applied immediately and remembered. `Ctrl`+wheel also steps the font size.
- **Bundled editor**: the Monaco page and files ship as plain files in
  `rNotes\lib\editor\`, the WebView2 assemblies and loader in
  `rNotes\lib\dlls\`; nothing is unpacked at startup and no network is needed.
  The Microsoft Edge WebView2 Runtime must be installed (present on Windows 11
  by default); if it or the shipped files are missing, rNotes says so and stops.
- **Welcome guide**: seeded on first run as `Welcome to rNotes.md`; the book
  button brings it back.
- **Focus follows the note**: clicking or pressing Enter on a note puts the
  caret in the editor.
- **Status bar**: note count and messages on the left; caret line/column, live
  word count and version on the right.
- **Resizable window** that remembers size, position, maximised state and
  sidebar width.

## Portable by design

Everything lives beside `rNotes.exe`, and everything the app writes stays in
the one `rNotes` folder beside it:

```
rNotes.exe
rNotes.exe.config
notes\                  your notes as .md files
rNotes\                 everything else the app writes and the files it ships with
  exports\              HTML and PDF exports
  lib\
    cfg\rnotes.cfg      settings and per-note caret positions (created on first run)
    dlls\               the WebView2 assemblies and native loader (ship with the app)
    editor\             Monaco as plain files (ship with the app)
    webview2\           the WebView2 browser profile, created on first use
```

Copy the folder to another machine and the notes come with it. Deleting
`rNotes\lib\cfg\rnotes.cfg` only resets preferences; deleting `rNotes\lib\webview2\`
only costs a fresh browser profile. Keep `rNotes\lib\dlls\` and
`rNotes\lib\editor\` with the exe: they are part of the app. Folders from older
layouts (`exports\`, `editor\`, `webview2\`, the WebView2 DLLs beside the exe,
notes under `rNotes\notes`, settings beside the exe) are brought into the
current places on first start, and note paths in the settings follow the move.

## Keyboard

| Key | Action |
| --- | --- |
| `Ctrl+N` | New note |
| `Ctrl+F` | Find in the note |
| `Ctrl+R` | Find and replace in the note |
| `Ctrl+S` | Save now |
| `Ctrl`+wheel | Larger (`up`) or smaller (`down`) editor font |
| `Ctrl+Shift+F` | Focus the sidebar search box |
| `Enter` / `Shift+Enter` in find | Next / previous match |
| `Enter` in replace | Replace current, then next |
| `Esc` in find, replace or editor | Clear find and replace |
| `F3` | Next match, or focus the find box |
| `X` in find / replace box | Clear that text |
| `Enter` / `Esc` in search | Open or create / clear the filter |
| `Enter` / `Delete` in list | Focus the editor / delete the note |

## Build

Requires the .NET Framework 4.8.1 targeting pack (the .NET SDK is enough;
Visual Studio is not).

```
dotnet build rNotes.sln -c Release
```

The build produces the portable folder in `bin\Release\net481\`: `rNotes.exe`
(x64), `rNotes.exe.config`, `rNotes\lib\dlls\` (WebView2) and
`rNotes\lib\editor\` (Monaco, laid out from `assets\monaco.zip` plus
`assets\monaco-index.html`). It clears runtime state an earlier run left behind
(notes, exports, settings, browser profile, symbols), so the folder is what
ships. It also writes `rNotes-<version>.zip` in the project root: that folder
under one top-level `rNotes\` folder. The zip is git-ignored and is the asset
attached to the matching GitHub release; every Release build refreshes it.

The build number increments on every compile (`buildnumber.txt`), so the version
runs `1.1.z`; assembly version, file version and the status bar all read it.

## Tests

### Check before running

Never run a harness without first reading `test_status.txt`, the file in the
folder that holds this repository (one level above the repo folder). It decides
what may run in this session:

| Value | What may run |
| --- | --- |
| `all tests` | Anything: the quick tier, `-Full`, or any single harness. |
| `only this feature` | Only the harnesses that cover the feature just changed. |
| `only this feature and related` | Those plus harnesses on the same code path or neighbouring area. |
| `none` | No harness at all; the documented baseline stands, unverified. |

Read it before every test run, including a single harness and `-Only`, and run
only what it authorises. A missing or unrecognised value counts as `none`.

The harnesses drive the real executable with mouse and keyboard input and print
`PASS`/`FAIL` lines (exit code = number of failures). Run them with:

```
powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-suite.ps1          # quick tier
powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-suite.ps1 -Full    # all 23
powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-suite.ps1 -Only find,titles
powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-suite.ps1 -List
```

The quick tier (`ui-smoke`, `notes-io`, `find`, `replace`, `exports`,
`close-guard`, `titles`) takes about three and a half minutes; `-Full` runs all
twenty-three (about nine minutes). Logs go to `tests/logs\`, ignored by git.
Every harness copies the app (`tests/app.ps1`) into its own folder under
`%TEMP%` (override with `-WorkDir`), so your own notes are never touched. Waits
are effect-driven through `tests/waits.ps1`.

| Harness | Covers |
| --- | --- |
| `ui-smoke` | seeding, creation, autosave, search filter, delete, empty state, Ctrl+S, search-to-create, resize/restore |
| `autosave` | 5 s default, picking 10 s in settings, persistence, and the real delay |
| `font-picker` | walking font/size lists, persistence, unknown font fallback |
| `welcome` | seeded guide, samples, word count, delete and recreate |
| `hover` | selection bar colour, hovered-row tint, repaint of left rows |
| `scrollbar` | 40 notes: the drawn scrollbar is dark |
| `notes-io` | unreadable note, failed open, no `.tmp` left, deleted notes folder, create failure reporting |
| `titles` | first line names the file, taken names, empty/heading first lines, save on switch |
| `restore` | last note reopens; deleted or outside `last=` falls back |
| `layout` | release layout, legacy migration, release zip contents and portability |
| `menus` | 12 settings opens: GDI/USER handles stay flat |
| `trim` | startup removes whitespace before the first line, body untouched |
| `close-guard` | locked note on close: warning, decline keeps text, save after unlock |
| `zoom-center` | Ctrl+wheel steps the saved size; settings window stays centred |
| `long-name` | 300-character first line becomes a 250-character file name, text intact |
| `exports` | HTML/PDF structure, theme dialog, overwrite/keep both, Escape/Tab-Cancel |
| `export-speed` | PDF export of 8k/16k-character words and code lines under 1.5 s |
| `find` | Ctrl+F, navigation, match case, persistence across notes, Escape, X, sidebar filter |
| `replace` | Ctrl+R, replace current/all, match case, persistence, X per box, Escape |
| `find-many` | 1,200 matches: complete count and navigation past Monaco's 999 limit |
| `monaco` | shipped files, editor alive, save paths, line-number toggle, missing-file stop |
| `focus-caret` | per-note caret without touching the editor; survives restart |
| `switch-race` | typing in a 3.4 MB note then switching at once: no cross-contamination |

A single harness still runs on its own: `tests\<name>.ps1`, optionally with
`-Exe <path>`.

## Audit notes

See `BUGLIST.md` for a summary of the two audit passes and what each finding
fixed.
