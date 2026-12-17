// A prototype, for the measurement only (docs/research/2026-12-17-injected-script-size.md); nothing
// in the app uses it. Line-keeping stripper: drops comments and each line's indentation and trailing
// blanks, keeps every line break, so line N of the output is line N of the input.
export function stripKeepingLines(src: string): string {
  let out = '';
  let i = 0;
  const n = src.length;
  // The last significant token, to tell a regex literal from a division.
  let prev: { kind: 'none' | 'punct' | 'word' | 'value'; text: string } = { kind: 'none', text: '' };
  const templateDepth: number[] = []; // brace depth at each `${` that opened from a template
  let braces = 0;
  let atLineStart = true;
  let pendingSpace = '';
  const keywordsBeforeRegex = new Set([
    'return', 'typeof', 'instanceof', 'in', 'of', 'new', 'delete', 'void', 'throw', 'case', 'do', 'else',
    'yield', 'await',
  ]);
  const isIdStart = (c: string) => /[A-Za-z_$\u0080-￿]/.test(c);
  const isIdPart = (c: string) => /[A-Za-z0-9_$\u0080-￿]/.test(c);
  function emit(text: string) {
    if (!atLineStart) out += pendingSpace;
    pendingSpace = '';
    out += text;
    atLineStart = false;
  }
  function newline() {
    out += '\n';
    atLineStart = true;
    pendingSpace = '';
  }
  function regexAllowed(): boolean {
    if (prev.kind === 'none') return true;
    if (prev.kind === 'value') return false;
    if (prev.kind === 'word') return keywordsBeforeRegex.has(prev.text);
    return !(prev.text === ')' || prev.text === ']' || prev.text === '}');
  }
  function readTemplateChunk() {
    // at a backtick or a `}` that closes `${`; copies through to the closing backtick or `${`.
    let s = src[i++];
    while (i < n) {
      const c = src[i];
      if (c === '\\') { s += src.slice(i, i + 2); i += 2; continue; }
      if (c === '`') { s += c; i++; emit(s); prev = { kind: 'value', text: '`' }; return; }
      if (c === '$' && src[i + 1] === '{') {
        s += '${'; i += 2; emit(s); templateDepth.push(braces); braces++; prev = { kind: 'punct', text: '${' }; return;
      }
      s += c; i++;
    }
    throw new Error('unterminated template literal');
  }
  while (i < n) {
    const c = src[i];
    if (c === '\n') { newline(); i++; continue; }
    if (c === ' ' || c === '\t' || c === '\r' || c === '\f' || c === '\v' || c === ' ' || c === '﻿') {
      pendingSpace += c; i++; continue;
    }
    if (c === '/' && src[i + 1] === '/') {
      const end = src.indexOf('\n', i);
      const text = src.slice(i, end < 0 ? n : end);
      if (/^\/\/[#@] source(Mapping)?URL=/.test(text)) emit(text);
      i = end < 0 ? n : end;
      continue;
    }
    if (c === '/' && src[i + 1] === '*') {
      const end = src.indexOf('*/', i + 2);
      if (end < 0) throw new Error('unterminated comment');
      const text = src.slice(i, end + 2);
      i = end + 2;
      if (text.startsWith('/*!') || /@license|@preserve/.test(text)) { emit(text); continue; }
      const breaks = text.split('\n').length - 1;
      if (breaks === 0) { if (!pendingSpace) pendingSpace = ' '; continue; }
      for (let k = 0; k < breaks; k++) newline();
      continue;
    }
    if (c === '\'' || c === '"') {
      let j = i + 1;
      while (j < n && src[j] !== c) { if (src[j] === '\\') j++; else if (src[j] === '\n') throw new Error('newline in string'); j++; }
      emit(src.slice(i, j + 1)); i = j + 1; prev = { kind: 'value', text: c }; continue;
    }
    if (c === '`') { readTemplateChunk(); continue; }
    if (c === '}' && templateDepth.length && templateDepth[templateDepth.length - 1] === braces - 1) {
      templateDepth.pop(); braces--; readTemplateChunk(); continue;
    }
    if (c === '/' && regexAllowed()) {
      let j = i + 1, inClass = false;
      while (j < n) {
        const d = src[j];
        if (d === '\\') { j += 2; continue; }
        if (d === '\n') throw new Error('newline in regex at ' + i);
        if (inClass) { if (d === ']') inClass = false; }
        else if (d === '[') inClass = true;
        else if (d === '/') break;
        j++;
      }
      j++;
      while (j < n && isIdPart(src[j])) j++;
      emit(src.slice(i, j)); i = j; prev = { kind: 'value', text: '/' }; continue;
    }
    if (isIdStart(c) || c === '\\') {
      let j = i + 1;
      while (j < n && (isIdPart(src[j]) || src[j] === '\\')) j++;
      const word = src.slice(i, j);
      emit(word); i = j;
      prev = keywordsBeforeRegex.has(word) ? { kind: 'word', text: word } : { kind: 'value', text: word };
      continue;
    }
    if (/[0-9]/.test(c) || (c === '.' && /[0-9]/.test(src[i + 1] ?? ''))) {
      let j = i + 1;
      while (j < n && /[0-9A-Za-z_.]/.test(src[j])) {
        if ((src[j] === 'e' || src[j] === 'E') && (src[j + 1] === '+' || src[j + 1] === '-')) j++;
        j++;
      }
      emit(src.slice(i, j)); i = j; prev = { kind: 'value', text: '0' }; continue;
    }
    if (c === '{') braces++;
    if (c === '}') braces--;
    emit(c);
    i++;
    prev = { kind: 'punct', text: c };
  }
  return out;
}
