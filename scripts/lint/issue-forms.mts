// Checks the issue forms in .github/ISSUE_TEMPLATE against GitHub's rules for them, offline: a form
// GitHub rejects is not offered at all, and nothing in this repository would show it until someone
// opens a new issue on GitHub. The rules are GitHub's "Syntax for GitHub's form schema" and "Common
// validation errors when creating issue forms" (read 2026-12-05). Settings > About > Send Feedback
// opens these forms (docs/privacy.md, Send Feedback); BrowserCore's FeedbackLinkTests check that
// they carry the fields the app fills in.

const TOP_KEYS = new Set(['name', 'description', 'title', 'labels', 'assignees', 'projects', 'type', 'body']);
const BLOCK_KEYS = new Set(['type', 'id', 'attributes', 'validations']);
const ATTRIBUTES: Record<string, string[]> = {
  markdown: ['value'],
  textarea: ['label', 'description', 'placeholder', 'value', 'render'],
  input: ['label', 'description', 'placeholder', 'value'],
  dropdown: ['label', 'description', 'multiple', 'options', 'default'],
  checkboxes: ['label', 'description', 'options'],
  upload: ['label', 'description'],
};

const isText = (value: unknown): value is string => typeof value === 'string' && value.trim() !== '';

/// The problems with one form, `file` naming it in each line; none means GitHub would take it.
export function checkForm(text: string, file: string): string[] {
  const errors: string[] = [];
  const fail = (message: string) => errors.push(`${file}: ${message}`);
  if (/^---\s*$/m.test(text)) fail('a "---" separator: GitHub then finds no body');
  let form: Record<string, unknown>;
  try {
    form = Bun.YAML.parse(text) as Record<string, unknown>;
  } catch (error) {
    return [`${file}: not YAML: ${(error as Error).message}`];
  }
  if (form === null || typeof form !== 'object' || Array.isArray(form)) return [`${file}: not a mapping`];
  for (const key of Object.keys(form)) if (!TOP_KEYS.has(key)) fail(`"${key}" is not a permitted key`);
  for (const key of ['name', 'description']) if (!isText(form[key])) fail(`"${key}" must be a non-empty string`);
  const body = form.body;
  if (!Array.isArray(body) || body.length === 0) {
    fail('"body" must be a non-empty list');
    return errors;
  }
  const ids = new Set<string>();
  const labels = new Set<string>();
  body.forEach((block: Record<string, unknown>, index: number) => {
    const at = (message: string) => fail(`body[${index}]: ${message}`);
    if (block === null || typeof block !== 'object') return at('not a mapping');
    for (const key of Object.keys(block)) if (!BLOCK_KEYS.has(key)) at(`"${key}" is not a permitted key`);
    const type = block.type as string;
    const allowed = ATTRIBUTES[type];
    if (!allowed) return at(`"${String(type)}" is not an element type`);
    const attributes = (block.attributes ?? {}) as Record<string, unknown>;
    if (typeof attributes !== 'object') return at('"attributes" must be a mapping');
    for (const key of Object.keys(attributes)) if (!allowed.includes(key)) at(`"${key}" is not an attribute of ${type}`);
    if (block.id !== undefined) {
      const id = String(block.id);
      if (!/^[A-Za-z0-9_-]+$/.test(id)) at(`id "${id}" may hold only letters, digits, "-" and "_"`);
      if (ids.has(id)) at(`id "${id}" is used twice`);
      ids.add(id);
    }
    if (type === 'markdown') {
      if (!isText(attributes.value)) at('markdown needs a "value"');
      if (block.validations !== undefined) at('markdown takes no validations');
      return;
    }
    if (!isText(attributes.label)) return at(`${type} needs a "label" string`);
    const label = attributes.label.trim().toLowerCase();
    if (labels.has(label)) at(`label "${attributes.label}" is used twice`);
    labels.add(label);
    if (/password/i.test(attributes.label)) at(`label "${attributes.label}" holds a word GitHub forbids`);
    const validations = block.validations as Record<string, unknown> | undefined;
    if (validations !== undefined) {
      for (const [key, value] of Object.entries(validations)) {
        if (key !== 'required' || typeof value !== 'boolean') at(`validation "${key}: ${String(value)}" is not permitted`);
      }
    }
    if (type === 'dropdown' || type === 'checkboxes') {
      const options = attributes.options;
      if (!Array.isArray(options) || options.length === 0) return at('"options" must be a non-empty list');
      const names = options.map((option) => (type === 'checkboxes' ? (option as { label?: unknown }).label : option));
      if (!names.every(isText)) at('every option must be a non-empty string');
      if (new Set(names).size !== names.length) at('options must be distinct');
      if (type === 'dropdown' && names.some((name) => String(name).toLowerCase() === 'none')) at('"None" is reserved');
    }
  });
  if (![...body].some((block: Record<string, unknown>) => block?.type !== 'markdown')) {
    fail('"body" needs at least one field that takes input');
  }
  return errors;
}

/// The problems with config.yml's contact links.
export function checkConfig(text: string, file: string): string[] {
  const errors: string[] = [];
  const config = Bun.YAML.parse(text) as Record<string, unknown>;
  for (const key of Object.keys(config ?? {})) {
    if (key !== 'blank_issues_enabled' && key !== 'contact_links') errors.push(`${file}: "${key}" is not a permitted key`);
  }
  if ('blank_issues_enabled' in config && typeof config.blank_issues_enabled !== 'boolean') {
    errors.push(`${file}: "blank_issues_enabled" must be true or false`);
  }
  for (const [index, link] of ((config.contact_links ?? []) as Record<string, unknown>[]).entries()) {
    for (const key of ['name', 'url', 'about']) {
      if (!isText(link[key])) errors.push(`${file}: contact_links[${index}] needs a "${key}"`);
    }
    if (isText(link.url) && !link.url.startsWith('https://')) {
      errors.push(`${file}: contact_links[${index}] url must be https`);
    }
  }
  return errors;
}

if (import.meta.main) {
  const folder = new URL('../../.github/ISSUE_TEMPLATE/', import.meta.url).pathname;
  const errors: string[] = [];
  const names = new Map<string, string>();
  let forms = 0;
  for (const file of [...new Bun.Glob('*.{yml,yaml}').scanSync(folder)].sort()) {
    const text = await Bun.file(folder + file).text();
    if (file === 'config.yml') {
      errors.push(...checkConfig(text, file));
      continue;
    }
    forms += 1;
    const found = checkForm(text, file);
    errors.push(...found);
    if (found.length === 0) {
      const name = String((Bun.YAML.parse(text) as { name: string }).name);
      if (names.has(name)) errors.push(`${file}: name "${name}" is also ${names.get(name)}'s`);
      names.set(name, file);
    }
  }
  for (const error of errors) console.error(error);
  console.log(`issue forms: ${forms} forms, ${errors.length} errors`);
  process.exit(errors.length > 0 ? 1 : 0);
}
