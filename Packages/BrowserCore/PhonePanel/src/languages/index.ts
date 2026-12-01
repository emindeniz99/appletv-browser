// The phone remote's panel in each language besides English (`en` in ../strings.ts), one file each.
// scripts/l10n/l10n.py merge writes this list from the files in this folder (docs/localization.md).
import de from './de';
import es from './es';
import fr from './fr';
import it from './it';
import ptBR from './pt-BR';
import tr from './tr';

export default { de, es, fr, it, 'pt-BR': ptBR, tr };
