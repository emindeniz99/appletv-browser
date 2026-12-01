// Which of its languages the loader and the panel show for the phone's language (docs/remote.md,
// The panel; docs/localization.md). The panel imports this file too, so the two always agree.
//
// The same match the system makes for the app, for the tags a phone's browser gives: the tag
// itself ("pt-BR"), else a language with the same base ("de-AT" reads German, "pt-PT" Brazilian
// Portuguese). Chinese is told apart by script: Traditional (zh-Hant, or a region that writes it)
// never reads Simplified. Anything else reads English.

const TRADITIONAL_REGIONS = ['tw', 'hk', 'mo'];

export function pickLanguage(tag: string, available: readonly string[]): string {
  const wanted = tag.toLowerCase().replace(/_/g, '-');
  const exact = available.find((code) => code.toLowerCase() === wanted);
  if (exact) return exact;
  const [base, ...rest] = wanted.split('-');
  if (base === 'zh') {
    const traditional = rest.includes('hant') || rest.some((part) => TRADITIONAL_REGIONS.includes(part));
    return available.find((code) => code.toLowerCase() === (traditional ? 'zh-hant' : 'zh-hans')) ?? 'en';
  }
  return available.find((code) => code.toLowerCase().split('-')[0] === base) ?? 'en';
}
