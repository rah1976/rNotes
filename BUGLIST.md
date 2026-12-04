# rNotes bug audit — v0.1.52

> The built-in editor and the editor-surface option were removed in v1.1.112;
> Monaco is now the only editor. The references to the built-in editor below
> describe the builds that were audited, not the current UI.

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
