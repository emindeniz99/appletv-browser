// The JSON and text viewer (docs/engine.md, JSON and text). BrowserTab runs this file in WebKit's
// client world after a main-frame JSON or plain text answer loads (`TextViewer` in BrowserCore
// decides which), then calls `wbTextViewer(config)`. It shares the document's DOM but none of the
// page's JavaScript, and adds no name to the page's world. WebKit has drawn the answer as one
// `<pre>`; the viewer keeps that element as the Raw view and adds the rest beside it:
//
// - JSON: Tree, Pretty, Raw and Collapse All buttons over a tree whose top level is open and whose
//   objects and arrays are folded `<details>`; an answer of at most 100 rows opens fully. Smart
//   focus reaches each row; Select on a folded row opens it. A row's children are drawn the first
//   time it opens, 100 at a time, so a large answer draws only what is open. Past
//   `config.maximum` characters, or when it does not parse, the answer stays text with a note.
// - Find on Page in Tree (`window.__wbTextViewerFind`, for `PageScripts.find`): the parsed answer is
//   searched, not the drawn rows, and a step draws and opens the way to its match.
// - Plain text: the `<pre>` wraps at a readable size, in monospace when it reads as code or a log
//   and in the system font when it reads as prose.
//
// The pure parts are on `wbTextViewer.model` for scripts/text-viewer/text-viewer.test.mts.

var wbTextViewer = (function () {
  'use strict';

  /** How many of an object's or array's children one row draws at a time. */
  var CHUNK = 100;

  /** An answer of at most this many rows opens fully: about four TV screens at the default zoom,
   * and one chunk, so no Show More appears in it. Firefox goes by size, 100 KB of text, which is
   * thousands of rows: fine to scroll with a wheel, a long walk with a remote. */
  var OPEN_ROWS = 100;

  /** Levels an answer opened fully opens, as in Firefox; each is indented under the last. */
  var OPEN_LEVELS = 7;

  /** Find looks this many levels deep. WebKit lays nested boxes out recursively, so opening the
   * way to a match under thousands of brackets could end the page's process; Raw has it all. */
  var FIND_LEVELS = 200;

  /** How many siblings Find asks about at once (`lookAt`). */
  var FIND_RUN = 1000;

  /** An integer JSON.parse would round (past 2^53): kept as its source text. */
  function Exact(source) {
    this.source = source;
  }

  /** `{ ok, value }` from JSON text: a byte order mark is skipped, and an integer past 2^53 keeps
   * its digits where the engine passes a reviver the source (JSON.parse source text access). */
  function parseJSON(text) {
    if (text.charCodeAt(0) === 0xfeff) text = text.slice(1);
    try {
      var reviver = /\d{16,}/.test(text)
        ? function (key, value, context) {
            if (typeof value === 'number' && !Number.isSafeInteger(value) && context && typeof context.source === 'string' && /^-?\d+$/.test(context.source)) {
              return new Exact(context.source);
            }
            return value;
          }
        : undefined;
      return { ok: true, value: JSON.parse(text, reviver) };
    } catch (error) {
      return { ok: false, error: String(error && error.message) };
    }
  }

  function isContainer(value) {
    return value !== null && typeof value === 'object' && !(value instanceof Exact);
  }

  /** How many children an object or array has. */
  function size(value) {
    return Array.isArray(value) ? value.length : Object.keys(value).length;
  }

  /** What a folded row shows after its key: `[3]` for an array, `{2}` for an object. */
  function summary(value) {
    return Array.isArray(value) ? '[' + value.length + ']' : '{' + size(value) + '}';
  }

  /** `count` children from `from`: `{ items: [[key, value]], next, total }`, `next` -1 at the end. */
  function entries(value, from, count) {
    var keys = Array.isArray(value) ? null : Object.keys(value);
    var total = keys ? keys.length : value.length;
    var end = Math.min(total, from + count);
    var items = [];
    for (var i = from; i < end; i++) items.push(keys ? [keys[i], value[keys[i]]] : [String(i), value[i]]);
    return { items: items, next: end < total ? end : -1, total: total };
  }

  /** The texts a row shows, the key's first, null for a row without one. Drawing and Find both use
   * them, so what Find finds is what the row says. */
  function rowTexts(key, value) {
    return [key === null ? null : key + ': ', isContainer(value) ? summary(value) : leaf(value).text];
  }

  /** Whether the whole tree under `value` is at most `most` rows. Without recursion, as in `find`:
   * a short answer can still be thousands of brackets deep. */
  function hasAtMostRows(value, most) {
    var waiting = [value];
    var rows = 0;
    while (waiting.length) {
      var next = waiting.pop();
      if (!isContainer(next)) continue;
      rows += size(next);
      if (rows > most) return false;
      Object.keys(next).forEach(function (key) {
        waiting.push(next[key]);
      });
    }
    return true;
  }

  /** Whether `value` nests deeper than `FIND_LEVELS`. */
  function isDeep(value) {
    var level = [value];
    for (var depth = 0; level.length; depth++) {
      if (depth > FIND_LEVELS) return true;
      var next = [];
      level.forEach(function (tree) {
        (Array.isArray(tree) ? tree : Object.values(tree)).forEach(function (child) {
          if (isContainer(child)) next.push(child);
        });
      });
      level = next;
    }
    return false;
  }

  /** Which rows of a run of siblings `find` has to look at for `query` (in lower case): `ALL`,
   * `PLACES` (only an array's places can say it) or `NONE`. It asks the JSON text of the run in
   * one native search: the Apple TV's web content has no JIT, so a walk over a large answer's rows
   * takes many seconds. Never a no for a row that says it. */
  var NONE = 0;
  var PLACES = 1;
  var ALL = 2;
  function lookAt(query) {
    // A value reads as in the JSON. A key reads unescaped, with ": " after it in place of a quote.
    var inJSON = function (text) {
      return JSON.stringify(text).slice(1, -1).toLowerCase();
    };
    var needles = [query, inJSON(query)];
    if (/: ?$/.test(query)) needles.push(inJSON(query.replace(/: ?$/, '')) + '"');
    // Places and a folded row's count are not in the JSON. A number that holds the query's digits
    // is no smaller than they are; a count is no larger than the text is long.
    var number = /^[\d[\]{}]*:? ?$/.test(query) ? Number(query.replace(/\D/g, '')) : Infinity;
    var inPlaces = /^\d*:? ?$/.test(query);
    return function (keys, values, from) {
      var text = JSON.stringify(values).toLowerCase();
      var folds = text.indexOf('{') >= 0 || text.indexOf('[', 1) >= 0;
      if (keys) text += JSON.stringify(keys).toLowerCase();
      if (folds && text.length >= number) return ALL;
      for (var i = 0; i < needles.length; i++) if (text.indexOf(needles[i]) >= 0) return ALL;
      if (keys) return query === ' ' ? ALL : NONE;
      return inPlaces && from + values.length > number ? PLACES : NONE;
    };
  }

  /** The first `most` places the tree's rows say `query`, whatever its case, in the tree's order:
   * `{ path, part, at }`, `path` the place of each row among its siblings from the top level down,
   * `part` 0 in the key and 1 in the value, `at` the offset in that text (`rowTexts`).
   * `deep` is `isDeep(value)`: then every row is looked at, since JSON.stringify takes a minute
   * over brackets nested 100,000 deep. */
  function find(value, query, most, deep) {
    var found = [];
    query = query.toLowerCase();
    if (!query) return found;
    var rowsFor = lookAt(query);
    var path = [];
    function look(key, child) {
      var texts = rowTexts(key, child);
      for (var part = 0; part < 2; part++) {
        if (texts[part] === null) continue;
        var text = texts[part].toLowerCase();
        for (var at = text.indexOf(query); at >= 0; at = text.indexOf(query, at + query.length)) {
          found.push({ path: path.slice(), part: part, at: at });
          if (found.length >= most) return false;
        }
      }
      return true;
    }
    var levels = [];
    function enter(tree) {
      var isArray = Array.isArray(tree);
      levels.push({ keys: isArray ? null : Object.keys(tree), values: isArray ? tree : Object.values(tree), at: 0, end: 0, rows: ALL });
    }
    if (!isContainer(value)) {
      look(null, value);
      return found;
    }
    enter(value);
    while (levels.length) {
      var level = levels[levels.length - 1];
      var place = level.at;
      if (place >= level.values.length) {
        levels.pop();
        continue;
      }
      if (place === level.end) {
        level.end = Math.min(level.values.length, place + FIND_RUN);
        // Asking again at every level would read a deep answer many times over.
        if (!deep && levels.length <= 8) {
          level.rows = rowsFor(level.keys && level.keys.slice(place, level.end), level.values.slice(place, level.end), place);
          if (level.rows === NONE) {
            level.at = level.end;
            continue;
          }
        }
      }
      level.at++;
      if (level.rows === PLACES && (place + ': ').indexOf(query) < 0) continue;
      path.length = levels.length - 1;
      path.push(place);
      var child = level.values[place];
      if (!look(level.keys ? level.keys[place] : String(place), child)) return found;
      if (level.rows === ALL && isContainer(child) && levels.length < FIND_LEVELS) enter(child);
    }
    return found;
  }

  /** The chunk of the undrawn rows `[from, to)` that holds `index`, and what stays undrawn on each
   * side of it: `{ before, rows, after }`, each `[from, to]`, null for an empty side. */
  function split(from, to, index) {
    var start = from + Math.floor((index - from) / CHUNK) * CHUNK;
    var end = Math.min(to, start + CHUNK);
    return { before: start > from ? [from, start] : null, rows: [start, end], after: end < to ? [end, to] : null };
  }

  /** A leaf's text and its kind (for its colour): strings quoted as JSON writes them. */
  function leaf(value) {
    if (value instanceof Exact) return { text: value.source, kind: 'number' };
    if (value === null) return { text: 'null', kind: 'null' };
    if (typeof value === 'string') return { text: JSON.stringify(value), kind: 'string' };
    if (typeof value === 'number') return { text: String(value), kind: 'number' };
    return { text: String(value), kind: 'boolean' };
  }

  /** The value written out with two spaces a level, keeping an Exact integer's digits. */
  function pretty(value) {
    var out = [];
    (function write(v, indent) {
      if (!isContainer(v)) return out.push(leaf(v).text);
      var inner = indent + '  ';
      var list = entries(v, 0, Infinity).items;
      var array = Array.isArray(v);
      if (!list.length) return out.push(array ? '[]' : '{}');
      out.push(array ? '[\n' : '{\n');
      list.forEach(function (item, index) {
        out.push(inner);
        if (!array) out.push(JSON.stringify(item[0]), ': ');
        write(item[1], inner);
        out.push(index < list.length - 1 ? ',\n' : '\n');
      });
      out.push(indent, array ? ']' : '}');
    })(value, '');
    return out.join('');
  }

  var CODE_EXTENSIONS = /\.(log|out|err|js|mjs|cjs|ts|tsx|jsx|json|py|rb|sh|bash|zsh|c|h|cc|cpp|hpp|m|mm|swift|kt|java|go|rs|php|pl|lua|sql|css|scss|xml|ya?ml|toml|ini|conf|cfg|diff|patch|csv|tsv|mk|cmake|gradle)$/i;
  var STAMP = /^\s*\[?(\d{4}-\d\d-\d\d|\d\d:\d\d:\d\d|[A-Z][a-z]{2} [ \d]\d \d\d:\d\d)/;

  /** True when plain text reads as code or a log, and so keeps monospace: its address names such a
   * file, or of its first 200 lines a third are indented or start with a time, or one character in
   * 25 is a bracket or an operator. Prose (a letter, a README in sentences) gets the system font. */
  function looksLikeCode(text, path) {
    if (CODE_EXTENSIONS.test(path || '')) return true;
    var sample = text.slice(0, 20000);
    var lines = sample.split('\n').slice(0, 200).filter(function (line) {
      return line.trim().length > 0;
    });
    if (!lines.length) return false;
    var indented = 0;
    var stamped = 0;
    lines.forEach(function (line) {
      if (/^(\t| {2,})/.test(line)) indented++;
      if (STAMP.test(line)) stamped++;
    });
    if (indented / lines.length >= 1 / 3 || stamped / lines.length >= 1 / 3) return true;
    var symbols = (sample.match(/[{}[\]();=<>|\\]/g) || []).length;
    return symbols / sample.length >= 1 / 25;
  }

  // The document.

  function element(tag, className, text) {
    var made = document.createElement(tag);
    if (className) made.className = className;
    if (text !== undefined) made.textContent = text;
    return made;
  }

  // A branch is an object's or array's drawn children: `{ value, box, rows, gaps, node }`. `rows` holds
  // each drawn child by its place, `{ parts, branch }` (the elements of `rowTexts`, and the
  // child's own branch), `gaps` the runs not drawn yet, `{ from, to, button }`, each a Show More
  // button in the run's place, and `node` its `<details>`, null for the top level.

  function branch(value, node, box) {
    return { value: value, node: node, box: box, rows: [], gaps: [{ from: 0, to: size(value), button: null }] };
  }

  /** Draws one row into `box`, before `before`. */
  function drawRow(box, before, key, value, labels) {
    var texts = rowTexts(key, value);
    var folds = isContainer(value);
    var keyPart = key === null ? null : element('span', 'jv-key', texts[0]);
    var valuePart = element('span', folds ? 'jv-sum' : 'jv-' + leaf(value).kind, texts[1]);
    var line = element(folds ? 'summary' : 'div', folds ? '' : 'jv-leaf');
    if (keyPart) line.appendChild(keyPart);
    line.appendChild(valuePart);
    var made = { parts: [keyPart, valuePart], branch: null };
    if (!folds) {
      line.tabIndex = 0;
      box.insertBefore(line, before);
      return made;
    }
    var node = element('details', 'jv-node');
    var kids = element('div', 'jv-kids');
    node.appendChild(line);
    node.appendChild(kids);
    made.branch = branch(value, node, kids);
    node.addEventListener('toggle', function () {
      if (node.open) drawFirst(made.branch, labels);
    });
    box.insertBefore(node, before);
    return made;
  }

  /** Draws the chunk that holds the child at `index`, unless it is drawn. Rows between it and the
   * ones drawn before stay a Show More button, so a match far down a long list draws 100 rows and
   * not the thousands above it. */
  function draw(tree, index, labels) {
    var place = tree.gaps.findIndex(function (gap) {
      return index >= gap.from && index < gap.to;
    });
    if (place < 0) return false;
    var gap = tree.gaps[place];
    var parts = split(gap.from, gap.to, index);
    var after = gap.button ? gap.button.nextSibling : null;
    if (gap.button) gap.button.remove();
    var left = [];
    function leave(run) {
      if (!run) return;
      var total = size(tree.value);
      // At the end of the list, how many are drawn; between drawn rows, which ones are missing.
      var which = run[1] === total ? String(run[0]) : run[0] + '\u2013' + (run[1] - 1);
      var more = element('button', 'jv-more', labels.more + ' (' + which + ' / ' + total + ')');
      more.type = 'button';
      more.addEventListener('click', function () {
        draw(tree, run[0], labels);
      });
      tree.box.insertBefore(more, after);
      left.push({ from: run[0], to: run[1], button: more });
    }
    leave(parts.before);
    entries(tree.value, parts.rows[0], parts.rows[1] - parts.rows[0]).items.forEach(function (item, i) {
      tree.rows[parts.rows[0] + i] = drawRow(tree.box, after, item[0], item[1], labels);
    });
    leave(parts.after);
    tree.gaps.splice.apply(tree.gaps, [place, 1].concat(left));
    return true;
  }

  function drawFirst(tree, labels) {
    return draw(tree, 0, labels);
  }

  /** Opens every row under `tree`, `levels` deep. */
  function openAll(tree, levels, labels) {
    if (levels <= 0) return;
    tree.rows.forEach(function (row) {
      if (!row.branch) return;
      drawFirst(row.branch, labels);
      row.branch.node.open = true;
      openAll(row.branch, levels - 1, labels);
    });
  }

  /** Draws and opens the way to a match of `find`: `{ range, changed }`, the match's text and
   * whether the tree drew or opened anything for it. */
  function reveal(top, match, length, labels) {
    var tree = top;
    var row = null;
    var changed = false;
    match.path.forEach(function (index) {
      if (row) tree = row.branch;
      if (drawFirst(tree, labels)) changed = true;
      if (draw(tree, index, labels)) changed = true;
      if (tree.node && !tree.node.open) {
        tree.node.open = true;
        changed = true;
      }
      row = tree.rows[index];
    });
    var text = (row || top.rows[0]).parts[match.part].firstChild;
    var range = document.createRange();
    // Lower case can be longer than the text it came from (a dotted capital I).
    range.setStart(text, Math.min(match.at, text.length));
    range.setEnd(text, Math.min(match.at + length, text.length));
    return { range: range, changed: changed };
  }

  /** The text document WebKit made of the answer: a body holding one `<pre>`, else null. */
  function answerText() {
    var body = document.body;
    if (!body || body.children.length !== 1 || body.firstElementChild.tagName !== 'PRE') return null;
    return body.firstElementChild;
  }

  function showText(root, pre, path) {
    root.classList.add('jv-text', looksLikeCode(pre.textContent, path) ? 'jv-mono' : 'jv-prose');
  }

  /** Starts the viewer and returns what it did: `tree`, `text`, `too-large`, `not-json`, or
   * `left` for a document that is not the text one WebKit makes (an HTML page). */
  function start(config) {
    var root = document.documentElement;
    if (root.classList.contains('jv-on')) return 'again';
    var type = (document.contentType || '').toLowerCase();
    var isJSONType = /^(application|text)\/(x-)?json$/.test(type) || /\+json$/.test(type);
    if (!(isJSONType || type === 'text/plain')) return 'left';
    var pre = answerText();
    if (!pre) return 'left';
    root.classList.add('jv-on');
    var path = config.path || '';
    var labels = config.labels;
    if (config.kind === 'text') {
      showText(root, pre, path);
      return 'text';
    }
    var text = pre.textContent;
    var note = null;
    var parsed = null;
    if (text.length > config.maximum) note = labels.tooLarge;
    else {
      parsed = parseJSON(text);
      if (!parsed.ok) note = config.kind === 'json' ? labels.notJSON : '';
    }
    if (note !== null) {
      if (note) document.body.insertBefore(element('p', 'jv-note', note), pre);
      showText(root, pre, '.json');
      return parsed ? 'not-json' : 'too-large';
    }

    var bar = element('div', 'jv-bar');
    var tree = element('div', 'jv-tree');
    var top = branch(parsed.value, null, tree);
    var collapse = null;
    var formatted = element('pre', 'jv-pretty');
    var views = { tree: tree, pretty: formatted, raw: pre };
    var buttons = {};
    function show(mode) {
      if (mode === 'pretty' && !formatted.firstChild) formatted.textContent = pretty(parsed.value);
      Object.keys(views).forEach(function (name) {
        views[name].hidden = name !== mode;
        buttons[name].setAttribute('aria-pressed', String(name === mode));
      });
      if (collapse) collapse.hidden = mode !== 'tree';
      root.setAttribute('data-jv-mode', mode);
    }
    ['tree', 'pretty', 'raw'].forEach(function (mode) {
      var button = element('button', 'jv-mode', labels[mode]);
      button.type = 'button';
      button.addEventListener('click', function () {
        show(mode);
      });
      buttons[mode] = button;
      bar.appendChild(button);
    });
    pre.classList.add('jv-raw');
    document.body.insertBefore(bar, pre);
    document.body.insertBefore(tree, pre);
    document.body.insertBefore(formatted, pre);
    if (isContainer(parsed.value)) {
      drawFirst(top, labels);
      if (hasAtMostRows(parsed.value, OPEN_ROWS)) openAll(top, OPEN_LEVELS, labels);
      if (Object.keys(parsed.value).some(function (key) { return isContainer(parsed.value[key]); })) {
        collapse = element('button', 'jv-collapse', labels.collapse);
        collapse.type = 'button';
        // Dimmed while every row on screen is folded, rather than taken away: it keeps its place,
        // and smart focus keeps its ring there after it was pressed.
        var dimWhenFolded = function () {
          collapse.disabled = !top.rows.some(function (row) { return row.branch && row.branch.node.open; });
        };
        collapse.addEventListener('click', function () {
          tree.querySelectorAll('details[open]').forEach(function (node) {
            node.open = false;
          });
          dimWhenFolded();
        });
        // `toggle` does not bubble, so it is caught on its way down.
        tree.addEventListener('toggle', dimWhenFolded, true);
        dimWhenFolded();
        bar.appendChild(collapse);
      }
    } else top.rows[0] = drawRow(tree, null, null, parsed.value, labels);
    // Find on Page's scripts run in this same world (`PageScripts.find`). Null outside Tree: Pretty
    // and Raw hold the whole answer as text on the page.
    var deep = null;
    window.__wbTextViewerFind = function (query, most) {
      if (tree.hidden) return null;
      if (deep === null) deep = isContainer(parsed.value) && isDeep(parsed.value);
      var matches = find(parsed.value, query, most, deep);
      return {
        count: matches.length,
        reveal: function (index) {
          return reveal(top, matches[index], query.length, labels);
        },
      };
    };
    show('tree');
    return 'tree';
  }

  start.model = {
    CHUNK: CHUNK,
    OPEN_ROWS: OPEN_ROWS,
    OPEN_LEVELS: OPEN_LEVELS,
    FIND_LEVELS: FIND_LEVELS,
    Exact: Exact,
    parseJSON: parseJSON,
    isContainer: isContainer,
    summary: summary,
    entries: entries,
    leaf: leaf,
    hasAtMostRows: hasAtMostRows,
    find: find,
    isDeep: isDeep,
    split: split,
    pretty: pretty,
    looksLikeCode: looksLikeCode,
  };
  return start;
})();
