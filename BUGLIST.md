# rNotes bug audit — v0.1.52

> The built-in editor and the editor-surface option were removed in v1.1.112;
> Monaco is now the only editor. The references to the built-in editor below
> describe the builds that were audited, not the current UI.
>
> A second pass audited v1.1.121 (Monaco editor, spelling, exports); it is at the
> end of this file and continues the B-numbering from B16.

First pass audited after v0.1.42 (hover repaint fix); this pass re-read every file
and probed the remaining paths at v0.1.49 against v0.1.52. Every item below was read
in the source and, where the path could be driven, reproduced against the built
executable. Line numbers are from the version named in each item.

| Severity | Meaning |
| --- | --- |
| Critical | Corrupts data or kills the process on a normal flow |
| High | Wrong behaviour, silent data loss, stuck state |
| Medium | Narrower path, needs an unusual file-system state |
| Low | Cosmetic, rare or tooling |

## Critical

### B1 — A note that fails to open is overwritten with the previous note's text — [reproduced]

`MainForm.cs:578` (`OpenNote`)

`OpenNote` assigned `_currentPath = path` *before* reading the file. When the read
threw `IOException` (file locked by another program, unreadable ACL) it reported
"Could not open note" and returned, leaving the editor showing the **previous**
note while `_currentPath` already pointed at the new one. The next autosave or
`Ctrl+S` wrote that text into the note that failed to open.

Reachability: click a note whose file is open in another program, type, wait 10 s.
With a lock held on `Note 02.md`, typing then `Ctrl+S` produced:

```
LEAKED ORIGINAL-ONE

body one
```

inside `Note 02.md`, whose original text (`ORIGINAL-TWO`) was gone.

Fixed: the file is read first and `_currentPath` only moves on success; a failed
open leaves the old note open, puts the list selection back, and `SaveCurrent`
now reports failure so `OpenNote` refuses to switch when the outgoing note could
not be written.

## High

### B2 — Deleting the notes folder under the running app throws and disables note creation — [reproduced]

`NoteStore.cs:43` (new `EnsureFolder`), `MainForm.cs:452` (`RefreshList`)

`NoteStore.Paths()` called `Directory.GetFiles` unconditionally. Remove the
`notes` folder while the app runs and type in the search box: the
`DirectoryNotFoundException` escaped the `TextChanged` handler. The captured
screen showed the WinForms crash dialog *"Unhandled exception has occurred in your
application … Could not find a part of the path '%TEMP%\…\notes'"* with
Continue/Quit. The list had already been cleared when the exception fired, the
status bar still read "1 note", and pressing `+` afterwards failed silently — the
folder was never recreated, so no note could be created for the rest of the
session.

Fixed: `NoteStore` recreates the folder on every access; `RefreshList` catches
`IOException`/`UnauthorizedAccessException`, leaves the rows it already has, and
reports in the status bar. The free-text probe now shows: no dialog, `+` recreates
the folder and writes the note.

### B3 — A save truncates the note before the new text is written — [code]

`NoteStore.cs:97` (`Write`)

`File.WriteAllText` opens with `FileMode.Create`, truncating the note to zero bytes
before writing. A crash, a kill, or a power cut during that window leaves the note
short or empty, and a full disk leaves it truncated with the old text gone.

Fixed: write to `path + ".tmp"`, then `File.Replace` (falling back to delete+move
on FAT/exFAT and shares that cannot replace in place); the temporary is removed on
failure, so an interrupted save leaves the previous note intact.

### B12 — A create from the search box could raise the unhandled-exception dialog — [reproduced] — fixed

`MainForm.cs` (`OnSearchSubmit`)

Enter in the search box with no match calls `NoteStore.CreateUnique` and `Write`
directly, with no `IOException`/`UnauthorizedAccessException` handler (the toolbar's
`NewNote` had one since B4). With the notes folder replaced by a plain file — a
folder that cannot be created is the same failure a read-only share gives — the
exception escaped the `KeyDown` handler into the WinForms error dialog. On v0.1.49
the process showed two visible windows titled "rNotes" (the form plus the
Continue/Quit dialog) and stayed blocked behind it.

Reproduced after emptying the list through the UI, renaming `notes` and putting a
file of that name in its place, then `Ctrl+F`, `zzz`, `Enter`. Fixed with the same
two catches as `NewNote` and a status-bar message; `tests/notes-io.ps1` now drives
that exact sequence and requires one visible window and a live process.

## Medium

### B4 — `UnauthorizedAccessException` escaped as a crash dialog — [reproduced, part of B2's probe]

`MainForm.cs` (`OpenNote`, `NewNote`, `DeleteNote`)

Only `IOException` was caught on the open/create/delete paths. A read-only notes
folder (or a note held with a deny ACL) raised `UnauthorizedAccessException` out
of the button handler and into the WinForms error dialog.

Fixed: the three paths catch it as well and report "Could not open/create/delete
note: …" in the status bar.

### B5 — Closing the window could discard unsaved work without a word — [code]

`MainForm.cs:884` (`OnFormClosing`)

`SaveCurrent(false)` swallowed its own failure, then `SaveSettings` ran and the
window closed. If the save failed (locked file, read-only note, full disk) the
changes were lost with no prompt.

Fixed: `SaveCurrent` returns success; closing after a failed save asks
"Yes/No — Close anyway?" with **No** as the default button and cancels the close
unless the user insists.

### B6 — Styling fonts leaked for the life of the process — [code]

`MarkdownEditor.cs:90` (`DisposeStyles`), `Controls.cs:141`

`SetEditorFont` called `_fonts.Clear()` without disposing the cached `Font`
objects — one GDI font per size/style combination per font change. `NoteSearchBox`
allocated a fresh `Font` every time the box went empty↔non-empty, i.e. per query.

Fixed: the cache is disposed on font change and on control dispose, the previous
base font is released, and the search box holds two cached fonts.

### B13 — The non-replace save fallback deleted the note before the new one was in place — [code] — fixed

`NoteStore.cs` (`Write`)

When `File.Replace` is unavailable (FAT/exFAT, some network shares) the fallback
was `File.Delete(path)` then `File.Move(tmp, path)`. A failure in that window — the
temporary locked by a scanner, the disk filling, a crash — left neither the old
note nor the new one, and the catch removed the temporary as well. That contradicts
B3's guarantee that an interrupted save leaves the previous note intact.

Fixed: the old file is moved to `path + ".bak"` first, the temporary is moved into
place, and the backup is deleted only after that succeeds; if the move fails the
backup is restored. Not reproduced here because it needs a filesystem without
`File.Replace` plus a failure inside the window; the normal path is unchanged and
covered by the suite (`notes-io.ps1`, `titles.ps1`).

## Low

### B7 — `rnotes.cfg` could be lost between delete and move — [code]

`AppSettings.cs` (`Save`)

The settings file was deleted, then the temporary moved into place. A failure in
between (or a process kill) left no settings file at all. Fixed with the same
`File.Replace` swap used for notes.

### B8 — `last=` is written to `rnotes.cfg` and never read — [reproduced] — fixed

`AppSettings.cs` (`LastNote`), `MainForm.cs` (`OnShown`), `NoteStore.cs` (`ResolveLast`)

The key was saved on close and startup ignored it, so the app always opened the
first note alphabetically.

Fixed: startup reopens the recorded note. `NoteStore.ResolveLast` accepts it only
when it is an existing `.md` file inside this notes folder, so a copied portable
folder whose settings still point at the old location, or a note deleted since the
last run, falls back to the first note instead of opening a file elsewhere.
`tests/restore.ps1` covers reopen, deleted note, outside path and relative path.

### B9 — Font picker and size menu drop-downs were never disposed — [reproduced] — fixed

`MainForm.cs` (`ShowFontMenu`, `ShowSizeMenu`), `Controls.cs` (`FontPicker`), `Theme.cs`

Each opening allocated a `ToolStripDropDown` (plus a hosted `ListBox` for fonts
and a `Font`) that was only reclaimed by the GC. Measured on v0.1.49, opening the
font picker and the size menu twelve times each grew the process by 24 GDI handles
and 61 USER objects (`tests/menus.ps1`: `gdi 59->83, user 58->119`).

Fixed: the size menu is disposed once its close has finished (the dispose is posted
behind `Closed`, so the drop-down is not torn down inside its own close path), the
font picker is built once and reused (WinForms leaves one GDI handle behind for
every `ListBox` it creates, even after `Dispose`, so recreating it per opening
would still creep), and the drop-down font is one shared `Theme.MenuFont` instead
of a fresh `Font` per opening. The same harness on v0.1.52 reads `gdi 59->59,
user 57->59`.

### B10 — Toolbar buttons are mouse-only — [code]

`Controls.cs` (`IconButton`)

`TabStop = false` and no mnemonics, so new/search/delete/welcome are unreachable
from the keyboard; `Ctrl+N`, `Ctrl+F`, `Del` cover three of the four actions.
Accessibility gap rather than a defect. **Left as is.**

### B11 — The note list drew the stock light scrollbar — [reproduced] — fixed

`Controls.cs:323`

A list longer than the panel showed a 12 px light system scrollbar against the
dark UI. `SetWindowTheme(Handle, "DarkMode_Explorer", null)` on handle creation
fixed it (mean luminance 47, no stock-light pixels; `tests/scrollbar.ps1`).

### B14 — A long status message ran into the line/word/version readout — [reproduced] — fixed

`Controls.cs` (`StatusBarControl.OnPaint`)

The left message was drawn into a fixed `Width - 140` rectangle while the right
readout was placed from its own measured width. At the minimum window width a long
message (a save failure names the path) reached the right block: on v0.1.49 at
680x460 the message ended `…\notes\` with `2:1` drawn against it, with no ellipsis;
on v0.1.52 the same frame ends `…by anoth…` with a clear gap before `2:1`.

Fixed by measuring the right readout first and sizing the left rectangle from it.
Verified by screenshots of both builds at 680x460 with a locked note.

### B15 — An unknown font in `rnotes.cfg` was shown on the pill but not used — [code] — fixed

`MainForm.cs` (`SetEditorFont`, constructor)

`MarkdownEditor.SetEditorFont` falls back to a generic family when `new Font(name…)`
throws (a font uninstalled since the settings were written, or a hand-edited name),
but the pill and `font=` kept the name that was rejected. The document was styled
in the fallback while the UI named something else.

Fixed: after applying a font the pill and `_cfg.FontName` take
`_editor.BaseFont.Name`, i.e. the family actually on screen, so the next save
records it. `tests/font-picker.ps1` starts with `font=No Such Font Family` and
checks the pill names a real family and that the corrected name is written back.

## Ruled out (checked, not bugs)

- **Case-only rename** (`notes\ideas.md` → `Ideas.md` when the first line changes
  case): `File.Move` performs it on NTFS; probed directly.
- **Line endings rewritten on save**: a `RichTextBox` hands back the text it was
  given - CRLF text comes back as CRLF, LF text as LF - so saving a note does not
  silently convert its line endings. Probed with the real control.
- **Read-only notes folder**: with write and delete denied on the folder, autosave
  (`Save failed: …`), `+` (`Could not create note: …`) and delete (`Could not delete
  note: …`) each report in the status bar with no dialog, and the edit saves once
  the rights are restored. Probed with an inherited deny ACE on v0.1.52.
- **Close guard for a note that cannot be saved**: with the file locked, closing
  shows the warning (`No` default); declining keeps the window, the note and its
  text, and the edit saves after the lock is released. `tests/close-guard.ps1`.
- **Reused font picker**: clicking the pill again while its drop-down is open
  neither opens a second popup nor leaves a dialog; the picker still selects
  afterwards. Probed with five double-click cycles.
- **A control does not dispose a `Font` assigned to it** (probed with
  `RichTextBox.Font`), so one shared `Theme.MenuFont` is safe even though menus and
  the picker are disposed.
- **Reserved device names** (`CON.md`, `NUL.md`, `COM1.md`): created and read back
  correctly on this runtime (.NET 4.8.1 uses `\\?\` paths), so search-to-create
  with those names is safe here.
- **Restyling marking the document dirty**: with a note open and untouched, the
  file's `LastWriteTime` was unchanged after 12 s, so the 10 s autosave does not
  fire while idle.
- **Hover repaint**: fixed in v0.1.42 and covered by `tests/hover.ps1`.
- **Inline markdown styling** (`**bold**`, `*italic*`, `` `code` ``, links): looked
  unstyled in a downscaled screenshot; an instrumented build read `SelectionFont.Style`
  back as Bold/Italic for the exact ranges, and native-resolution crops show the
  weight and slant. Working as documented.
- **Autosave delay, word wrap, deletion, resize restore, empty state**: covered by
  `tests/ui-smoke.ps1`, all green.

## Left as is (known behaviour)

- **Undo after a styling pause**: the markdown pass records character formatting
  in RichEdit's own undo stack, so `Ctrl+Z` after typing has stopped walks those
  formatting steps before it reaches the text. In a probe, typing a word then
  pausing 0.9 s left it in place after 30 `Ctrl+Z` presses and removed it after 40
  in a tight run; typing and pressing `Ctrl+Z` before the 180 ms pass undoes it in
  one press. The saved text is unaffected. The clean fix is to wrap the styling
  pass in `ITextDocument::Undo(tomSuspend/tomResume)`, which needs a hand-built COM
  vtable into RichEdit; that is more risk than this ordering is worth, and the
  project's documented keyboard does not promise undo.
- **Toolbar buttons are mouse-only** (B10): deliberate; `Ctrl+N`, `Ctrl+F` and
  `Delete` cover three of the four actions.

## Suggested order of work

1. B1 (data loss on a failed open) — done.
2. B2 + B4 + B12 (unhandled exceptions around the notes folder) — done.
3. B3 + B13 (interrupted saves) — done.
4. B5 + B7 (silent loss on close, settings swap) — done.
5. B6, B11, B14 (fonts, scrollbar, status bar) — done.
6. B8 (restore the last note), B9 (menu lifetime), B15 (font fallback) — done.
   B10 (keyboard access to the toolbar) is left as is by request.

---

# Second pass — v1.1.121 (Monaco editor, spelling, exports)

Audited HEAD `baddbf0` (v1.1.121) in a scratch build; fixed and built as v1.1.123.
**Status: fixed in v1.1.123** - B16-B20 and B22-B25 below carry the fix and its test;
B21 and B23 went away with the spell checking feature, which was removed in v1.1.123. Tags: `[reproduced]` = a probe against the
built exe or the bundled Monaco page showed it, `[code]` = read and traced, not driven.
Severity follows the table at the top of this file.

## Baseline (this pass)

- `dotnet build rNotes.sln -c Release`: 0 warnings, 0 errors. The build increments
  `buildnumber.txt`, so it was run in a copy, not this tree.
- `tests/run-suite.ps1` against that build, first run (unmodified harnesses):
  **279 pass / 23 fail**. The failures were not product failures: the harnesses'
  `Activate` (AttachThreadInput + SetForegroundWindow, no Alt unlock) could not take the
  foreground from the terminal that launched them, and a UIA read right after start
  showed keyboard focus still on the runner's terminal (or on the note list), so the
  typed keys and clicks went to the wrong window. A copy of `tests/` with an Alt-key
  unlock added to every `Activate` scored **248 pass / 16 fail** on the same exe; those
  16 are timing-sensitive steps in hover / notes-io / menus / close-guard / exports /
  font-picker, each of which passed all (or more) of its checks in the other run. The
  one deterministic harness defect found is B24. The suite cannot be called green or
  red on this machine without a reliable activation.

## Critical

### B16 — Switching notes right after typing can overwrite the newly opened note with the previous note's text — [reproduced]

`assets/monaco-index.html:273` (`onDidChangeContent` → `post({type:'change', text: model.getValue()})`),
`MonacoEditorHost.cs:330` (`case "change"`), `MainForm.cs:458` (`OnMonacoTextChanged`),
`MainForm.cs:873` (`OpenNote`), `MainForm.cs:1284` (`SaveCurrent`), `MonacoEditorHost.cs:444` (`Post`)

The page posts the whole document after every edit as one asynchronous WebView2
message, and the host treats the last message it receives as the text of whatever note
is open *now*. `OpenNote` switches `_currentPath` and `_monacoText` synchronously and
posts `setText` to the page, but the `change` message for the previous note can still
be in flight. If it arrives after `OpenNote`'s `_loading` window has closed,
`OnMonacoTextChanged` stores the previous note's text in `_monacoText` and sets
`_dirty = true`; the next autosave or `Ctrl+S` writes that text into the newly opened
note's file and `RenameToTitle` renames the file after the previous note's first line.

Reachability: type a character and click another note row at once (the window is the
time the page takes to stringify and post the change against the time from key to
click; larger notes make it wider). Probe against the built exe: note `Alpha` of
3 388 910 bytes and note `Beta` of 25 bytes, tap `X`, raw-click the Beta row with no
pause, wait 1.5 s, press `Ctrl+S` — 4 of 4 attempts:

```
after switch: title='rNotes - Beta'  status=[... Unsaved changes ... 760001 words ...]
after Ctrl+S: notes: Alpha 2.md | Alpha.md
  Alpha 2.md  len=3388913  first: Alpha 2\r\n=====\r\n\r\nalpha line 1 of the big ...
  Alpha.md    len=3388910
```

`Beta.md` was renamed to `Alpha 2.md` and holds Alpha's 3.39 MB text (Beta's 25 bytes
are gone); the `X` typed into Alpha was never saved to Alpha. With a 330 KB note the
same probe missed the window in 3 of 3 switched attempts (the change message beat the
click) — the race is real but its width scales with the document size and the machine.

Two secondary paths share the cause: `MonacoEditorHost.Post` swallows every exception,
so a `setText` the browser refuses leaves the page on the old note while `_text` already
holds the new one (the next change from the page then carries the old text back and the
same overwrite follows); and closing the window right after a keystroke saves the cached
copy, which may be one change behind.

Fix direction: stamp every `setText` with a generation and have the page echo it in each
`change`, dropping changes that do not match the live generation; or stop trusting the
cached copy on save/switch and fetch `model.getValue()` from the page (request/reply
message or `ExecuteScriptAsync`). Stop-gap: ignore `change` until the page acknowledges
the pending `setText`, and do not let `Post` fail silently.

**Fixed (v1.1.123):** every `setText` carries a generation the page echoes in each `change` and the host drops mismatched ones; note switches, saves and closes ask the page for `model.getValue()` first (`getText`/`text`, ordered with `change`) and the page coalesces changes to one per 150 ms. `tests/switch-race.ps1` fires the race on a 3.4 MB note: red on the build before the fix (Beta became `Alpha 2.md`), green after.

## Medium

### B17 — In-note search stops at 999 matches — [reproduced]

`assets/monaco-index.html:156` (`model.findMatches(term, false, false, false, null, false)`),
`MainForm.cs:1869` (`CountMatches`), `MainForm.cs:1780` (`OnFindSubmit`)

`findMatches` with no `limitResultCount` returns at most 999 matches (Monaco's
`FindMatch.defaultLimit`). `doSearch` decorates only those, and when the requested
offset is past the 999th, `current` falls back to 0; `CountMatches` in C# counts every
hit. A common term in a large note reports e.g. "1500 matches", highlights the first
999, and Enter jumps back to the first match after the 999th instead of continuing.
README.md:46-50 promises "highlights every match in the open note". Probed on the
bundled Monaco page: a model with 1500 occurrences of `aaa` gives
`findMatches('aaa', false,false,false,null,false).length == 999`; passing a limit of
5000 returns 1500. Fix: pass a limit large enough for the document (or page matches),
cap decorations separately, and only wrap when the search really wrapped.

**Fixed (v1.1.123):** `findMatches` is called with a 5,000-match limit, results are cached per term, and the host's exact match offset is selected directly even past the limit. `tests/find-many.ps1` (1 200 matches; Shift+Enter from the first match must reach the last, line 1203) is red before the fix and green after. The README now says up to 5,000 matches are marked.

### B18 — PDF export turns quadratic and freezes the app on a long unbroken line — [reproduced, measured]

`NoteExporter.cs:460` (`WrapParagraph` long-word loop), `NoteExporter.cs:498` (`WrapCode`),
`NoteExporter.cs:792` (`TextMeasurer.Width`), `MainForm.cs:1729` (export runs on the UI thread)

Fitting a token wider than the line measures `rest.Substring(0, fit)` from the full
length downward, one GDI+ `MeasureString` per candidate — O(L²); code lines do the same.
Times measured on the built exe through `NoteExporter.BuildPdf`:

| input | time |
| --- | --- |
| paragraph, one 1 000-char word | 25 ms |
| paragraph, one 2 000-char word | 170 ms |
| paragraph, one 4 000-char word | 1 006 ms |
| paragraph, one 8 000-char word | 5 792 ms |
| paragraph, one 16 000-char word | 39 756 ms |
| fenced code, one 4 000-char line | 1 030 ms |
| fenced code, one 8 000-char line | 6 536 ms |

(HTML export of the same notes: 0-1 ms.) A note with a pasted base64 blob, data URL or
minified line of 20-50k chars blocks the UI for tens of seconds to minutes on one export
click, with no progress and no cancel. Fix: measure incrementally (add the width of the
fitting prefix) or binary-search `fit`; for monospace code use a per-character width
instead of re-measuring substrings.

**Fixed (v1.1.123):** a word or code line wider than the line is fitted with cached per-character widths (`TextMeasurer.CharWidth` / `NoteExporter.FitCount`) instead of re-measuring every prefix. `tests/export-speed.ps1`: the 16 000-character word went from 40.7 s to under a second; the harness fails on the old build and passes now.

### B19 — Every keystroke ships the whole document to C# and rescans every line for headings — [reproduced, measured]

`assets/monaco-index.html:273-284` (`model.getValue()` + `applyHeadings()` on every content
change), `assets/monaco-index.html:68-124` (`applyHeadings`), `MonacoEditorHost.cs:330`,
`MainForm.cs:458-474` (`OnMonacoTextChanged` → `RefreshWordCount` → `CountWords`),
`MainForm.cs:134` (sidebar `QueryChanged` → `RefreshList`), `MainForm.cs:747-810`
(`RefreshList` on every sidebar-search keystroke, `NoteStore.cs:59-68` directory listing
and sort by `Title()`)

Per inserted character: `JSON.stringify` of the full text and an IPC message of that
size, a `JavaScriptSerializer` parse of the same text in C#, `CountWords` over it and a
status repaint; in the page `applyHeadings` pulls `getLinesContent()`, regex-tests every
line, canvas-measures every heading and re-sends the heading decoration list. None of
this is debounced (spell checking is). Measured (bundled Monaco page in a browser; the
app's own serializer and `CountWords` through reflection):

| note | applyHeadings | change message | C# parse | CountWords |
| --- | --- | --- | --- | --- |
| 1 000 lines / 54 KB | 4.2 ms | 55 KB | ~1 ms | 0.4 ms |
| 5 000 lines / 275 KB | 15.0 ms | 280 KB | 3.2 ms | 0.8 ms |
| 20 000 lines / 1.1 MB | 39.8 ms | 1.14 MB | 11.8 ms | 3.3 ms |

A 5 000-line note costs ~20 ms of main-thread work and a 280 KB message per keystroke
(1.1 MB note: ~60 ms and 1.14 MB), on top of Monaco's own work; `applyHeadings` also
runs on every layout change. Fix: send a version or a changed range instead of the full
text (or ask for the text only when saving), debounce `applyHeadings`, update headings
for the touched lines only. The sidebar search's `RefreshList` (directory scan and
`Title()` inside the sort comparator on every keystroke) should reuse a cached list.

**Fixed (v1.1.123):** the page coalesces `change` posts to one per 150 ms and debounces `applyHeadings` (120 ms); `RefreshList` builds `NoteItem`s once, sorts them and filters them instead of calling `Title()` inside the sort comparator and the filter. Typing in a note no longer pays the full round trip per keystroke.

### B20 — AppSettings.Save still deletes rnotes.cfg before putting the new one in place — [code]

`AppSettings.cs:119-136` (fallback `File.Delete(path); File.Move(tmp, path)`), same pattern
in `AppInfo.cs:331` (`RetargetLastNote`)

BUGLIST B7 says the delete-then-move window in the settings file was fixed "with the
same File.Replace swap used for notes". `NoteStore.Write` got the rename-to-`.bak`
fallback in B13, but `AppSettings.Save` still falls into delete-then-move whenever
`File.Replace` throws `IOException`/`PlatformNotSupportedException` — the FAT/exFAT/network
share case its own comment names. A failure or kill between the two lines leaves no cfg
at all (window size, font, caret positions, last note gone). Narrow path, so Medium,
but the B7 entry currently reads as closed. Fix: reuse the `.bak` fallback (or one shared
swap helper) and correct B7.

**Fixed (v1.1.123):** the `.bak` swap moved into `NoteStore.SwapIntoPlace`, used by `Write`, `AppSettings.Save` and `AppInfo.RetargetLastNote`.

## Low

### B21 — Spell checking silently turns itself off in notes over 250 000 characters — [code]

`assets/spell/spell.js:17` (`MAX_TEXT`), `:387` (`text.length > MAX_TEXT` → `clearDecorations(); return`),
`:579-584` (`"No spelling errors"` once `issues` is empty)

A note over 250 000 chars gets no marks at all, and `F2` then reports "No spelling
errors" because the scan never ran; README.md:53-61 documents no size limit. Either say
so in the status bar or document the cap.

**Removed (v1.1.123):** spell checking was removed from the app, so the cap no longer exists (B21 closed with the feature).

### B22 — Enter on the Cancel button in the export-conflict dialog keeps both files — [code]

`ExportConflictForm.cs:146-150`

`ProcessCmdKey` handles Enter before any button does:
`_overwriteButton.Focused ? Overwrite : KeepBoth`. Tab to Cancel and press Enter and the
choice is KeepBoth (a numbered copy is written), not Cancel. Map the focused button
instead.

**Fixed (v1.1.123):** Enter maps the focused button (Overwrite, Cancel, otherwise Keep both). Added to `tests/exports.ps1` (Tab to Cancel, Enter): red on the old build, green now.

### B23 — A user-dictionary file without a trailing newline gets its last word fused with the next — [code]

`UserDictionary.cs:75` (`File.AppendAllText(FilePath, word + Environment.NewLine, Utf8NoBom)`)

`Add` appends without checking the file ends in a line break; a hand-edited
`userdict.txt` whose last line lacks a newline becomes `lastwordnewword` on the next
"Add to dictionary", and neither word is recognised afterwards. Check the last byte (or
append the newline first) before appending.

**Removed (v1.1.123):** `UserDictionary` went away with the spell checking feature (B23 closed with it).

### B24 — Harness defects: welcome.ps1 calls a method that does not exist; default `-Exe` points at the sibling repo — [reproduced]

`tests/welcome.ps1:146` (`[WN]::Activate($h)` — the class has no such static method; the
script's own `Activate` function is the helper), `tests/run-suite.ps1:2` and every
harness's `param` (`$Exe = "rNotes/bin/Release/net481/rNotes.exe"`)

The welcome harness aborts at line 146 ("Method invocation failed because [WN] does not
contain a method named 'Activate'"), costing three assertions in every run. It should be
`Activate $h`. And in this clone the default `-Exe` names the original
`rNotes` build folder, not this checkout's `bin\Release\net481\rNotes.exe`, so
running the suite with no `-Exe` tests another tree's exe.

**Fixed (v1.1.123):** `welcome.ps1` calls `Activate $h`; every harness resolves its default `-Exe` from `$PSScriptRoot` (`bin\Release\net481\rNotes.exe` under the repo root), and `AltBring` gives a reliable no-key foreground switch. The suite is now tiered: the default run is the quick tier, `-Full` runs all twenty, `-List` shows the groups.

### B25 — Stale tooltip — [code]

`MainForm.cs:184`: the gear tooltip still reads "Settings (font and size)"; the window
now also holds Line numbers and Spelling.

**Fixed (v1.1.123):** the tooltip reads "Settings (font, size, line numbers)".

## Ruled out (this pass)

- **Line endings rewritten by Monaco**: the bundled page keeps CRLF —
  `createModel('')` then `setValue('alpha\r\nbeta\r\ngamma')` reports `getEOL()` `\r\n`
  and returns the CRLF text, so saving after an edit does not convert CRLF notes to LF
  and C#/JS offsets agree. A note saved during the runs kept its CRLF terminators.
- **Spell scan cost**: whole-document scan after the 350 ms debounce measured 2.4 ms on
  2 000 words (18 KB) and 4.9 ms on 10 000 words (93 KB) in the browser. Above
  250 000 chars it is skipped (B21).
- **B1/B3/B13 still in place**: `OpenNote` reads before moving `_currentPath` and refuses
  to switch when the outgoing note cannot be saved; `NoteStore.Write` is still tmp +
  `File.Replace` with the `.bak` fallback; `EnsureFolder` is still on every access.
- **Reverse search near the start**: `LastIndexOf(term, start, OrdinalIgnoreCase)` with
  `start < term.Length` returns -1, no exception (probed in .NET Framework 4.8).
- **focus-caret / titles / restore / long-name**: those harnesses pass (7 / 31 / 9 / 10)
  in the runs where the harness can take the foreground.
- **Exports**: 63 of 63 checks passed in the first run when activation happened to work
  (HTML/PDF structure, theme, overwrite, keep both, Escape).

## Suggested order of work (second pass)

1. B16 — the only data-loss item; fixed.
2. B18 and B19 — the two performance items; fixed.
3. B17 — the 999-match search cap; fixed.
4. B20 — settings swap fallback; fixed. B21 went with the spell checking removal.
5. B22, B23, B24, B25 — fixed (B23 went with the spell checking removal).
