# rNotes audit notes

Two audit passes were run against earlier builds. Every finding below is fixed
and covered by a harness unless noted; the full write-ups live in the git
history.

## Pass 1 - v0.1.52 (built-in editor, replaced by Monaco in v1.1.112)

| # | Severity | Finding | Fix |
| --- | --- | --- | --- |
| B1 | Critical | A note that failed to open was overwritten with the previous note's text | read first; switch the current path only on success |
| B2 | High | Deleting the notes folder under the running app threw and disabled note creation | recreate the folder on every access; report in the status bar |
| B3 | High | A save truncated the note before writing the new text | write a `.tmp` file, then swap it into place |
| B12 | High | Creating a note from the search box could raise the error dialog | catch IO errors; report in the status bar |
| B4 | Medium | `UnauthorizedAccessException` escaped as a crash dialog | caught on open/create/delete |
| B5 | Medium | Closing could discard unsaved work without a word | a failed save asks Yes/No, No as default |
| B6 | Medium | Styling fonts leaked for the life of the process | dispose cached fonts |
| B13 | Medium | Non-replace save fallback deleted the note before the new one was in place | move the old file to `.bak`, restore on failure |
| B7 | Low | `rnotes.cfg` could be lost between delete and move | same swap helper |
| B8 | Low | `last=` was saved but never read | reopen the last note if it is inside this notes folder |
| B9 | Low | Font picker and size menus leaked GDI/USER handles | reuse and dispose the drop-downs |
| B10 | Low | Toolbar buttons are mouse-only | left as is; Ctrl+N, Ctrl+F and Delete cover most actions |
| B11 | Low | Note list drew a light scrollbar | dark theme hint |
| B14 | Low | Long status message ran into the caret/word/version readout | measure the right block first |
| B15 | Low | Unknown font was shown although a fallback was used | record the family actually applied |

## Pass 2 - v1.1.121 (Monaco editor, exports, spelling)

| # | Severity | Finding | Fix |
| --- | --- | --- | --- |
| B16 | Critical | Switching notes right after typing could overwrite the new note with the old note's text | generation-stamped `setText`/`change`; saves fetch `model.getValue()` |
| B17 | Medium | In-note search stopped at 999 matches | 5,000-match limit; exact offset selection |
| B18 | Medium | PDF export went quadratic on a long unbroken line | cached per-character widths |
| B19 | Medium | Every keystroke sent the whole document and rescanned headings | coalesced changes, debounced headings |
| B20 | Medium | Settings save still used delete-then-move on the fallback path | shared `SwapIntoPlace` helper |
| B21 | Low | Spell checking silently stopped above 250,000 characters | feature removed in v1.1.123 |
| B22 | Low | Enter on Cancel in the export-conflict dialog kept both files | map the focused button |
| B23 | Low | User-dictionary append without a trailing newline fused words | feature removed in v1.1.123 |
| B24 | Low | Harness defects (welcome call, default `-Exe`) | fixed |
| B25 | Low | Stale settings tooltip | updated |
