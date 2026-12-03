# rNotes bug audit — v0.1.46

Audited after v0.1.42 (hover repaint fix). Every item below was read in the source
and, where the path could be driven, reproduced against the built executable. Line
numbers are from the version named in each item.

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

## Low

### B7 — `rnotes.cfg` could be lost between delete and move — [code]

`AppSettings.cs` (`Save`)

The settings file was deleted, then the temporary moved into place. A failure in
between (or a process kill) left no settings file at all. Fixed with the same
`File.Replace` swap used for notes.

### B8 — `last=` is written to `rnotes.cfg` and never read — [code]

`AppSettings.cs` (`LastNote`)

The key is saved on close and startup ignores it, so the app always opens the
first note alphabetically. Either restore it at startup or stop writing it.
**Left as is** — restoring it is a feature, not a fix; needs a decision.

### B9 — Font picker and size menu drop-downs are never disposed — [code]

`MainForm.cs` (`ShowFontMenu`, `ShowSizeMenu`), `Controls.cs` (`FontPicker`)

Each opening allocates a `ToolStripDropDown` (plus a hosted `ListBox` for fonts)
that is only reclaimed by the GC. Small and bounded by how often the menus are
used. **Left as is** — disposing inside `Closed` risks use-after-dispose in the
drop-down's own close path; not worth the risk for a leak this size.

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

## Ruled out (checked, not bugs)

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

## Suggested order of work

1. B1 (data loss on a failed open) — done.
2. B2 + B4 (unhandled exceptions around the notes folder) — done.
3. B3 (truncating saves) — done.
4. B5 + B7 (silent loss on close, settings swap) — done.
5. B6 (font leaks), B11 (scrollbar) — done. B8/B9/B10 need a decision before
   anything is changed.
