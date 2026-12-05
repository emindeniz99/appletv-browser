// GitHub drops an issue form it cannot read without saying so in the repository: the form is just
// not offered. These cases are the mistakes its documentation lists, so the lint must catch each.

import { expect, test } from 'bun:test';
import { checkConfig, checkForm } from './issue-forms.mts';

const good = `name: Report
description: A problem.
labels: [bug]
body:
  - type: markdown
    attributes:
      value: Public.
  - type: textarea
    id: what-happened
    attributes:
      label: What happened?
    validations:
      required: true
  - type: input
    id: version
    attributes:
      label: App version
`;

test("the repository's own shape passes", () => {
  expect(checkForm(good, 'f.yml')).toEqual([]);
});

test('a duplicate id, a bad id character and a duplicate label are refused', () => {
  const text = good + `  - type: input
    id: version
    attributes:
      label: App version
  - type: input
    id: tv os
    attributes:
      label: tvOS
`;
  const errors = checkForm(text, 'f.yml').join('\n');
  expect(errors).toContain('id "version" is used twice');
  expect(errors).toContain('label "App version" is used twice');
  expect(errors).toContain('id "tv os" may hold only');
});

test('missing name, description or body, and a body of markdown only, are refused', () => {
  expect(checkForm('labels: [bug]\n', 'f.yml').join('\n')).toContain('"name" must be');
  const onlyMarkdown = 'name: A\ndescription: B\nbody:\n  - type: markdown\n    attributes:\n      value: x\n';
  expect(checkForm(onlyMarkdown, 'f.yml').join('\n')).toContain('at least one field');
});

test('a field without a label, an unknown type or key, and a password label are refused', () => {
  const text = `name: A
description: B
body:
  - type: input
    id: a
    attributes:
      description: no label
  - type: slider
    attributes:
      label: S
  - type: input
    id: c
    attributes:
      label: Your password
      colour: red
`;
  const errors = checkForm(text, 'f.yml').join('\n');
  expect(errors).toContain('input needs a "label"');
  expect(errors).toContain('"slider" is not an element type');
  expect(errors).toContain('"colour" is not an attribute');
  expect(errors).toContain('forbids');
});

test('a "---" separator before the body is refused', () => {
  expect(checkForm('---\n' + good, 'f.yml').join('\n')).toContain('separator');
});

test("config.yml's contact links need a name, an https url and about", () => {
  expect(checkConfig('contact_links:\n  - name: A\n    url: https://example.com\n    about: B\n', 'c.yml')).toEqual([]);
  const errors = checkConfig('contact_links:\n  - name: A\n    url: http://example.com\n', 'c.yml').join('\n');
  expect(errors).toContain('needs a "about"');
  expect(errors).toContain('must be https');
});
