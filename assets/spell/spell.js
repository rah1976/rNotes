/* rNotes spelling.
 *
 * Hunspell-style checking for the Monaco page. The dictionary, its affix file
 * and a frequency list are unpacked beside the editor; nspell does the affix
 * work and this file owns the markdown-aware scan, the wavy underlines, the
 * F2 correction and the right-click suggestions.
 *
 * The page calls window.rnotesSpell.create({ editor, model, monaco, post })
 * once Monaco is up and forwards setSpellCheck/setUserWords from the host.
 */
(function () {
  'use strict';

  var WORD = /[A-Za-z]+(?:['\u2019][A-Za-z]+)*/g;
  var MIN_WORD_LENGTH = 3;
  var RESCAN_DELAY = 350;
  var MAX_TEXT = 250000;
  var MAX_ISSUES = 3000;
  var MAX_SUGGESTIONS = 6;

  // Words the notes use that a general dictionary does not carry.
  var EXTRA_WORDS = [
    'rnotes', 'webview', 'webview2', 'autosave', 'setext', 'frontmatter',
    'winansi', 'guid', 'monaco'
  ];

  // Classic traps where frequency alone ranks the wrong word first. The
  // correction is only used when the typo is typed exactly as written.
  var COMMON = {
    'teh': 'the',
    'adn': 'and',
    'taht': 'that',
    'thier': 'their',
    'wich': 'which',
    'ect': 'etc',
    'alot': 'a lot',
    'adress': 'address',
    'fourty': 'forty',
    'freind': 'friend',
    'seperate': 'separate',
    'recieve': 'receive',
    'definately': 'definitely',
    'occured': 'occurred',
    'goverment': 'government',
    'untill': 'until',
    'publically': 'publicly',
    'humerous': 'humorous',
    'seige': 'siege',
    'becuase': 'because',
    'tommorow': 'tomorrow',
    'thoes': 'those',
    'wierd': 'weird'
  };

  var editor = null;
  var model = null;
  var monaco = null;
  var post = null;
  var engine = null;
  var stems = null;
  var freq = null;
  var loading = false;
  var failed = false;

  var enabled = true;
  var extraWords = new Set(EXTRA_WORDS);
  var userWords = new Set();
  var ignoredWords = new Set();

  var spellIds = [];
  var issues = [];
  var dirtyScan = true;
  var scanTimer = 0;

  var menuActions = [];
  var menuTimer = 0;
  var actionSeq = 0;

  function normalize(word) {
    return word.toLowerCase().replace(/\u2019/g, "'");
  }

  function fetchText(url) {
    return fetch(url, { cache: 'no-cache' }).then(function (response) {
      if (!response.ok) {
        throw new Error('could not load ' + url);
      }
      return response.text();
    });
  }

  function loadEngine() {
    if (engine || loading || failed) {
      return;
    }
    loading = true;
    Promise.all([
      fetchText('spell/en_US.aff'),
      fetchText('spell/en_US.dic'),
      fetchText('spell/freq.txt')
    ]).then(function (parts) {
      engine = nspell(parts[0], parts[1]);
      parseStems(parts[1]);
      parseFrequency(parts[2]);
      loading = false;
      dirtyScan = true;
      scanNow();
    }).catch(function () {
      loading = false;
      failed = true;
    });
  }

  function parseStems(dicText) {
    stems = new Set();
    var lines = dicText.split('\n');
    for (var i = 1; i < lines.length; i++) {
      var entry = lines[i];
      if (!entry) {
        continue;
      }
      var slash = entry.indexOf('/');
      var word = (slash >= 0 ? entry.substring(0, slash) : entry).trim().toLowerCase();
      var space = word.indexOf(' ');
      if (space > 0) {
        word = word.substring(0, space);
      }
      if (word) {
        stems.add(word);
      }
    }
  }

  function parseFrequency(text) {
    freq = new Map();
    var lines = text.split('\n');
    for (var i = 0; i < lines.length; i++) {
      var word = lines[i].trim();
      if (word && !freq.has(word)) {
        freq.set(word, i);
      }
    }
  }

  function doubles(word) {
    var n = 0;
    for (var i = 1; i < word.length; i++) {
      if (word.charAt(i) === word.charAt(i - 1)) {
        n++;
      }
    }
    return n;
  }

  function edits1(word) {
    var out = new Map();
    var letters = 'abcdefghijklmnopqrstuvwxyz\'';
    for (var i = 0; i <= word.length; i++) {
      if (i < word.length) {
        var deleted = word.substring(0, i) + word.substring(i + 1);
        if (!out.has(deleted)) {
          out.set(deleted, 'del');
        }
      }
      if (i < word.length - 1) {
        var swapped = word.substring(0, i) + word.charAt(i + 1) + word.charAt(i) + word.substring(i + 2);
        if (!out.has(swapped)) {
          out.set(swapped, 'trans');
        }
      }
      for (var l = 0; l < letters.length; l++) {
        var c = letters.charAt(l);
        if (i < word.length) {
          if (c !== word.charAt(i)) {
            var replaced = word.substring(0, i) + c + word.substring(i + 1);
            if (!out.has(replaced)) {
              out.set(replaced, 'sub');
            }
          }
        }
        var inserted = word.substring(0, i) + c + word.substring(i);
        if (!out.has(inserted)) {
          out.set(inserted, 'ins');
        }
      }
    }
    return out;
  }

  function accepted(candidate) {
    if (candidate.length < 2) {
      return false;
    }
    if (stems.has(candidate)) {
      return true;
    }
    return engine.correct(candidate);
  }

  function known(word) {
    var lower = normalize(word);
    if (lower.length < MIN_WORD_LENGTH) {
      return true;
    }
    if (extraWords.has(lower) || userWords.has(lower) || ignoredWords.has(lower)) {
      return true;
    }
    if (!engine) {
      return true;
    }
    if (lower !== word && engine.correct(lower)) {
      return true;
    }
    if (engine.correct(word)) {
      return true;
    }
    if (/['\u2019]s$/.test(lower)) {
      return engine.correct(lower.substring(0, lower.length - 2));
    }
    return false;
  }

  function displayCase(original, candidate) {
    if (original.length > 1 && original === original.toUpperCase()) {
      return candidate.toUpperCase();
    }
    var first = original.charAt(0);
    if (first === first.toUpperCase() && first !== first.toLowerCase()) {
      return candidate.charAt(0).toUpperCase() + candidate.substring(1);
    }
    return candidate;
  }

  function suggest(word, limit) {
    limit = limit || MAX_SUGGESTIONS;
    if (!engine || !stems) {
      return [];
    }

    var lower = normalize(word);
    var one = edits1(lower);
    var candidates = [];

    one.forEach(function (type, candidate) {
      if (candidate === lower || candidate.length < 2) {
        return;
      }
      if (!accepted(candidate)) {
        return;
      }
      candidates.push({ word: candidate, type: type, doubled: doubles(candidate) > doubles(lower) });
    });

    // Two edits only when nothing one edit away is a word; rare, and slow
    // enough that it is kept off the common path.
    if (!candidates.length && lower.length <= 10) {
      var seen = new Set();
      one.forEach(function (type, first) {
        edits1(first).forEach(function (second, candidate) {
          if (candidate.length < 2 || seen.has(candidate) || !stems.has(candidate)) {
            return;
          }
          seen.add(candidate);
          candidates.push({ word: candidate, type: 'two', doubled: false });
        });
      });
    }

    var scored = [];
    var i;
    for (i = 0; i < candidates.length; i++) {
      var item = candidates[i];
      var score = freq.has(item.word) ? freq.get(item.word) : 25000;
      if (item.word.charAt(0) !== lower.charAt(0)) {
        score += 1200;
      }
      if (item.type === 'del' && item.word === lower.substring(1)) {
        score += 2000;
      }
      if (item.type === 'sub') {
        score += 300;
      }
      if (item.type === 'del') {
        score -= 400;
      }
      if (item.type === 'ins') {
        score -= 400;
      }
      if (item.type === 'trans') {
        score -= 400;
      }
      if (item.doubled) {
        score -= 300;
      }
      scored.push({ word: item.word, score: score });
    }

    scored.sort(function (a, b) {
      if (a.score !== b.score) {
        return a.score - b.score;
      }
      return a.word < b.word ? -1 : (a.word > b.word ? 1 : 0);
    });

    var ordered = [];
    var seenWords = new Set();
    for (i = 0; i < scored.length && ordered.length < limit; i++) {
      if (!seenWords.has(scored[i].word)) {
        seenWords.add(scored[i].word);
        ordered.push(scored[i].word);
      }
    }

    if (COMMON.hasOwnProperty(lower)) {
      var fixed = COMMON[lower];
      var at = ordered.indexOf(fixed);
      if (at >= 0) {
        ordered.splice(at, 1);
      }
      ordered.unshift(fixed);
    }

    var shown = [];
    var displayed = new Set();
    for (i = 0; i < ordered.length; i++) {
      var text = displayCase(word, ordered[i]);
      if (!displayed.has(text.toLowerCase())) {
        displayed.add(text.toLowerCase());
        shown.push(text);
      }
      if (shown.length >= limit) {
        break;
      }
    }
    return shown;
  }

  function rangesFor(line, lineStart) {
    var ranges = [];
    var match;
    var code = /(`+)([^`]*?)\1/g;
    while ((match = code.exec(line))) {
      ranges.push([lineStart + match.index, lineStart + match.index + match[0].length]);
    }
    var url = /(?:https?:\/\/|www\.)[^\s<>()]+/gi;
    while ((match = url.exec(line))) {
      ranges.push([lineStart + match.index, lineStart + match.index + match[0].length]);
    }
    var mail = /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g;
    while ((match = mail.exec(line))) {
      ranges.push([lineStart + match.index, lineStart + match.index + match[0].length]);
    }
    var link = /\]\(([^)]*)\)/g;
    while ((match = link.exec(line))) {
      ranges.push([lineStart + match.index + 2, lineStart + match.index + match[0].length - 1]);
    }
    var tag = /<[^>]*>/g;
    while ((match = tag.exec(line))) {
      ranges.push([lineStart + match.index, lineStart + match.index + match[0].length]);
    }
    return ranges;
  }

  function clearDecorations() {
    if (editor && spellIds.length) {
      spellIds = editor.deltaDecorations(spellIds, []);
    }
    issues = [];
  }

  function scanNow() {
    if (!editor || !model) {
      return;
    }
    dirtyScan = false;
    if (!engine || !enabled) {
      clearDecorations();
      return;
    }
    var readOnly = false;
    try {
      readOnly = editor.getOption(monaco.editor.EditorOption.readOnly);
    } catch (e) {
      readOnly = false;
    }
    var text = model.getValue();
    if (readOnly || text.length > MAX_TEXT) {
      clearDecorations();
      return;
    }

    var decorations = [];
    var found = [];
    var ranges = [];
    var inFence = false;
    var fenceChar = '';
    var lineStart = 0;
    var lines = text.split('\n');
    var rangeIndex = 0;

    for (var i = 0; i < lines.length; i++) {
      var line = lines[i];
      var start = lineStart;
      lineStart += line.length + 1;

      if (inFence) {
        ranges.push([start, start + line.length]);
        var close = /^\s{0,3}(```+|~~~+)\s*$/.exec(line);
        if (close && close[1].charAt(0) === fenceChar) {
          inFence = false;
        }
        continue;
      }

      var open = /^\s{0,3}(```+|~~~+)/.exec(line);
      if (open) {
        inFence = true;
        fenceChar = open[1].charAt(0);
        ranges.push([start, start + line.length]);
        continue;
      }

      var extraRanges = rangesFor(line, start);
      extraRanges.sort(function (a, b) {
        return a[0] - b[0];
      });
      for (var r = 0; r < extraRanges.length; r++) {
        ranges.push(extraRanges[r]);
      }

      WORD.lastIndex = 0;
      var match;
      while ((match = WORD.exec(line))) {
        var word = match[0];
        var absStart = start + match.index;
        var absEnd = absStart + word.length;

        while (rangeIndex < ranges.length && ranges[rangeIndex][1] <= absStart) {
          rangeIndex++;
        }
        var covered = rangeIndex < ranges.length &&
          ranges[rangeIndex][0] <= absStart && absStart < ranges[rangeIndex][1];
        if (covered || known(word)) {
          continue;
        }

        var lineNumber = i + 1;
        var column = match.index + 1;
        var range = new monaco.Range(lineNumber, column, lineNumber, column + word.length);
        found.push({
          word: word,
          start: absStart,
          line: lineNumber,
          column: column,
          range: range
        });
        decorations.push({
          range: range,
          options: { inlineClassName: 'rnotes-spell' }
        });
        if (found.length >= MAX_ISSUES) {
          break;
        }
      }
      if (found.length >= MAX_ISSUES) {
        break;
      }
    }

    issues = found;
    spellIds = editor.deltaDecorations(spellIds, decorations);
  }

  function scheduleScan() {
    dirtyScan = true;
    clearTimeout(scanTimer);
    scanTimer = setTimeout(scanNow, RESCAN_DELAY);
  }

  function wordAtPosition(position) {
    if (!model || !position) {
      return null;
    }
    var line = model.getLineContent(position.lineNumber);
    var column = position.column - 1;
    var isWord = function (ch) {
      return /[A-Za-z'\u2019]/.test(ch);
    };
    var start = column;
    var end = column;
    while (start > 0 && isWord(line.charAt(start - 1))) {
      start--;
    }
    while (end < line.length && isWord(line.charAt(end))) {
      end++;
    }
    var text = line.substring(start, end);
    // Quotes around a word are markdown furniture, not part of it.
    while (text.length && /['\u2019]/.test(text.charAt(0))) {
      text = text.substring(1);
      start++;
    }
    while (text.length && /['\u2019]/.test(text.charAt(text.length - 1))) {
      text = text.substring(0, text.length - 1);
      end--;
    }
    if (!text) {
      return null;
    }
    return {
      word: text,
      line: position.lineNumber,
      startColumn: start + 1,
      endColumn: end + 1,
      range: new monaco.Range(position.lineNumber, start + 1, position.lineNumber, end + 1)
    };
  }

  function issueAt(position) {
    if (!model) {
      return null;
    }
    var offset = model.getOffsetAt(position);
    for (var i = 0; i < issues.length; i++) {
      var issue = issues[i];
      if (offset >= issue.start && offset <= issue.start + issue.word.length) {
        return issue;
      }
    }
    return null;
  }

  function replaceWord(target, replacement) {
    var original = target.word;
    editor.pushUndoStop();
    editor.executeEdits('rnotes-spell', [{
      range: target.range,
      text: replacement,
      forceMoveMarkers: true
    }]);
    editor.pushUndoStop();

    var start = model.getOffsetAt(target.range.getStartPosition());
    var end = model.getPositionAt(start + replacement.length);
    editor.setPosition(end);
    editor.revealPositionInCenterIfOutsideViewport(end);
    post({ type: 'spellFixed', from: original, to: replacement });
    scanNow();
  }

  function fixAtCaret() {
    if (!engine) {
      post({ type: 'spellNotice', text: failed ? 'Spell checking is unavailable' : 'Spell checking is still loading' });
      return;
    }
    if (!enabled) {
      return;
    }
    if (dirtyScan) {
      scanNow();
    }

    var selection = editor.getSelection();
    var position = selection ? selection.getPosition() : editor.getPosition();
    if (!position) {
      return;
    }

    var target = issueAt(position);
    if (!target) {
      // Nothing at the caret: correct the next misspelling in the note.
      var offset = model.getOffsetAt(position);
      for (var i = 0; i < issues.length; i++) {
        if (issues[i].start > offset) {
          target = issues[i];
          break;
        }
      }
      if (!target && issues.length) {
        target = issues[0];
      }
      if (!target) {
        post({ type: 'spellNotice', text: 'No spelling errors' });
        return;
      }
      editor.setPosition(model.getPositionAt(target.start + target.word.length));
      editor.revealPositionInCenterIfOutsideViewport(
        model.getPositionAt(target.start + target.word.length));
    }

    var suggestions = suggest(target.word);
    if (!suggestions.length) {
      post({ type: 'spellNotice', text: 'No suggestion for "' + target.word + '"' });
      return;
    }
    replaceWord(target, suggestions[0]);
  }

  function clearMenuActions() {
    clearTimeout(menuTimer);
    menuTimer = 0;
    for (var i = 0; i < menuActions.length; i++) {
      menuActions[i].dispose();
    }
    menuActions = [];
  }

  function addUserWord(word) {
    var lower = normalize(word);
    userWords.add(lower);
    post({ type: 'spellAdd', word: lower });
    scanNow();
  }

  function ignoreWord(word) {
    ignoredWords.add(normalize(word));
    scanNow();
  }

  function wireContextMenu() {
    editor.onContextMenu(function (event) {
      clearMenuActions();
      if (!enabled || !engine || !event || !event.target || !event.target.position) {
        return;
      }
      var target = wordAtPosition(event.target.position);
      if (!target || known(target.word)) {
        return;
      }

      var suggestions = suggest(target.word);
      var i;
      for (i = 0; i < suggestions.length; i++) {
        menuActions.push(editor.addAction({
          id: 'rnotes.spell.' + (++actionSeq),
          label: 'Replace with "' + suggestions[i] + '"',
          contextMenuGroupId: '0_spelling',
          contextMenuOrder: 0.1 + i * 0.01,
          run: (function (choice) {
            return function () {
              replaceWord(target, choice);
            };
          })(suggestions[i])
        }));
      }

      menuActions.push(editor.addAction({
        id: 'rnotes.spell.' + (++actionSeq),
        label: 'Add "' + target.word + '" to dictionary',
        contextMenuGroupId: '0_spelling',
        contextMenuOrder: 1,
        run: function () {
          addUserWord(target.word);
        }
      }));
      menuActions.push(editor.addAction({
        id: 'rnotes.spell.' + (++actionSeq),
        label: 'Ignore "' + target.word + '"',
        contextMenuGroupId: '0_spelling',
        contextMenuOrder: 2,
        run: function () {
          ignoreWord(target.word);
        }
      }));

      // Monaco keeps no public "menu closed" event; the actions are rebuilt
      // on the next right click anyway, so this only stops them lingering.
      menuTimer = setTimeout(clearMenuActions, 15000);
    });
  }

  function create(options) {
    editor = options.editor;
    model = options.model;
    monaco = options.monaco;
    post = options.post;

    model.onDidChangeContent(scheduleScan);
    wireContextMenu();

    document.addEventListener('keydown', function (event) {
      if (event.key === 'F2' && !event.ctrlKey && !event.altKey && !event.shiftKey) {
        if (!enabled) {
          return;
        }
        event.preventDefault();
        event.stopPropagation();
        fixAtCaret();
      }
    }, true);

    loadEngine();

    return {
      setEnabled: function (value) {
        enabled = !!value;
        clearMenuActions();
        if (enabled) {
          scanNow();
        } else {
          clearDecorations();
        }
      },
      setUserWords: function (words) {
        userWords = new Set();
        if (words) {
          for (var i = 0; i < words.length; i++) {
            var word = normalize(String(words[i] || ''));
            if (word) {
              userWords.add(word);
            }
          }
        }
        scheduleScan();
      },
      rescan: function () {
        scanNow();
      }
    };
  }

  window.rnotesSpell = {
    create: create
  };
})();
