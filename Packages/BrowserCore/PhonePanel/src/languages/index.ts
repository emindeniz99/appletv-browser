// The phone remote's panel in each language besides English (`en` in ../strings.ts), one file each.
// scripts/l10n/l10n.py merge writes this list from the files in this folder (docs/localization.md).
import de from './de';
import es from './es';
import fr from './fr';
import it from './it';
import ja from './ja';
import ko from './ko';
import nl from './nl';
import ptBR from './pt-BR';
import ru from './ru';
import tr from './tr';
import zhHans from './zh-Hans';

export default { de, es, fr, it, ja, ko, nl, 'pt-BR': ptBR, ru, tr, 'zh-Hans': zhHans };
