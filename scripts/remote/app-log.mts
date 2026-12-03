// Reading the app's diagnostics log (Library/Caches/Diagnostics/wb.log) by line count, as the e2e
// scripts do to see what the TV logged after a step: a mark is the number of lines before it.

/** The log's lines, without the empty string after the last newline. Counted as a line, it made a
 *  mark one too high, and the first line written after the mark was never read: every refusal the
 *  TV logged once read as missing (2026-12-04, docs/bugs/2026-11-21-e2e-refusal-checks-pass-under-load.md). */
export const logLines = (text: string): string[] => text.split('\n').filter((line) => line);

/** The lines after `mark` (a count of `logLines`) that contain `text`. */
export const linesSince = (lines: string[], mark: number, text: string): string[] =>
  lines.slice(mark).filter((line) => line.includes(text));
