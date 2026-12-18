// The JSON and text viewer (docs/engine.md, JSON and text). BrowserTab runs this file in WebKit's
// client world after a main-frame JSON or plain text answer loads (`TextViewer` in BrowserCore
// decides which), then calls `wbTextViewer(config)`. It shares the document's DOM but none of the
// page's JavaScript, and adds no name to the page's world. WebKit has drawn the answer as one
// `<pre>`; the viewer keeps that element as the Raw view and adds the rest beside it:
//
// - JSON: Tree, Pretty and Raw buttons over a tree whose top level is open and whose objects and
//   arrays are folded `<details>`. Smart focus reaches each row; Select on a folded row opens it.
//   A row's children are drawn the first time it opens, 100 at a time, so a large answer draws
//   only what is open. Past `config.maximum` characters, or when it does not parse, the answer
//   stays text with a note.
// - Plain text: the `<pre>` wraps at a readable size, in monospace when it reads as code or a log
//   and in the system font when it reads as prose.
//
// The pure parts are on `wbTextViewer.model` for scripts/text-viewer/text-viewer.test.mts.

var wbTextViewer = (function () {
  'use strict';

  /** How many of an object's or array's children one row draws at a time. */
  var CHUNK = 100;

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

  function keyLabel(key) {
    return element('span', 'jv-key', key + ': ');
  }

  function row(key, value, labels) {
    if (!isContainer(value)) {
      var line = element('div', 'jv-leaf');
      line.tabIndex = 0;
      if (key !== null) line.appendChild(keyLabel(key));
      var shown = leaf(value);
      line.appendChild(element('span', 'jv-' + shown.kind, shown.text));
      return line;
    }
    var node = element('details', 'jv-node');
    var head = element('summary');
    if (key !== null) head.appendChild(keyLabel(key));
    head.appendChild(element('span', 'jv-sum', summary(value)));
    node.appendChild(head);
    var kids = element('div', 'jv-kids');
    node.appendChild(kids);
    var drawn = false;
    node.addEventListener('toggle', function () {
      if (!node.open || drawn) return;
      drawn = true;
      fill(kids, value, 0, labels);
    });
    return node;
  }

  function fill(box, value, from, labels) {
    var part = entries(value, from, CHUNK);
    part.items.forEach(function (item) {
      box.appendChild(row(item[0], item[1], labels));
    });
    if (part.next < 0) return;
    var more = element('button', 'jv-more', labels.more + ' (' + part.next + ' / ' + part.total + ')');
    more.type = 'button';
    more.addEventListener('click', function () {
      more.remove();
      fill(box, value, part.next, labels);
    });
    box.appendChild(more);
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
    var formatted = element('pre', 'jv-pretty');
    var views = { tree: tree, pretty: formatted, raw: pre };
    var buttons = {};
    function show(mode) {
      if (mode === 'pretty' && !formatted.firstChild) formatted.textContent = pretty(parsed.value);
      Object.keys(views).forEach(function (name) {
        views[name].hidden = name !== mode;
        buttons[name].setAttribute('aria-pressed', String(name === mode));
      });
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
    if (isContainer(parsed.value)) fill(tree, parsed.value, 0, labels);
    else tree.appendChild(row(null, parsed.value, labels));
    show('tree');
    return 'tree';
  }

  start.model = {
    CHUNK: CHUNK,
    Exact: Exact,
    parseJSON: parseJSON,
    isContainer: isContainer,
    summary: summary,
    entries: entries,
    leaf: leaf,
    pretty: pretty,
    looksLikeCode: looksLikeCode,
  };
  return start;
})();
