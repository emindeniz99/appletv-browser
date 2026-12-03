// A refusal check reads the TV's `Refused:` line written after its mark. The first line after the
// mark must count: the TV writes most refusals once.
import { expect, test } from 'bun:test';
import { linesSince, logLines } from './app-log.mts';

const before = '2026-12-04T01:00:00Z launch Launch\n2026-12-04T01:00:01Z remote Server listening\n';
const after = `${before}2026-12-04T01:00:02Z remote Refused: message refused: replay\n`;

test('the first line written after a mark is read', () => {
  const mark = logLines(before).length;
  expect(linesSince(logLines(after), mark, 'Refused: message refused: replay')).toHaveLength(1);
});

test('a mark counted with the empty string after the last newline skips that line (the old reading)', () => {
  const mark = before.split('\n').length;
  expect(after.split('\n').slice(mark).filter((line) => line.includes('Refused:'))).toHaveLength(0);
});

test('lines from before the mark do not count', () => {
  const mark = logLines(after).length;
  expect(linesSince(logLines(`${after}2026-12-04T01:00:03Z remote Phone paired\n`), mark, 'Refused:')).toHaveLength(0);
});
