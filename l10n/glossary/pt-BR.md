# Brazilian Portuguese glossary

The words the Brazilian Portuguese translation uses for the app's features
and for Apple's own controls. A term marked **Apple** is the one Apple uses
in Brazilian Portuguese tvOS 27.2 or Safari 27 (looked up with
`mise run l10n:terms -- pt-BR "<term>"`, which reads the strings on the Mac
and in the tvOS simulator runtime). A term marked **ours** has no Apple
counterpart and was chosen for the app; keep it everywhere it appears, in the
catalogs, the phone panel and the loader.

macOS keeps Safari's Brazilian Portuguese in `pt.lproj` (European Portuguese
is `pt_PT.lproj`); tvOS uses `pt_BR.lproj`. `apple_terms.py` looks only for
`pt_BR` and `pt-BR`, so for this language it prints tvOS's terms but none of
Safari's. The Safari terms below were read from `pt.lproj` with a wrapper that
adds that folder name.

## Address and tone

- **você**, never tu, and never the formal o senhor. Apple's Brazilian tvOS
  and Safari speak to the user with você, mostly without the pronoun: "Tem
  certeza de que deseja fechar estas abas?" (Safari), "Pressione os botões de
  Volume e Silenciar no Siri Remote para ver se a TV responde." (TVSettings).
- Imperatives in the você form: "Pressione", "Escolha", "Selecione",
  "Digite", "Toque", "Abra". "Press and hold" is "mantenha … pressionado"
  (Apple, TVSettings).
- Leave out "seu/sua" where Portuguese does not need it, as Apple does
  ("Mantenha o seu código em um local seguro" is the exception, not the rule).
- **Capitals as Apple's Brazilian Portuguese writes them**: button, row, menu,
  title and section labels in title case, with articles, prepositions and
  conjunctions in lower case ("Nova Aba", "Limpar Histórico…", "Ajustes do
  Site", "Agora Não", "Remover da Lista de Leitura"); sentences in sentence
  case. A feature's name keeps its capitals inside a sentence only when it is
  quoted as a UI name.
- A UI name quoted inside a sentence takes curly double quotes, as Apple's
  Brazilian strings do: “Ver Depois”. A label that is only the name has
  none. A reference to a menu path keeps Apple's form, Ajustes > Geral.
- The ellipsis is one character, "…", straight after the word with no space
  ("Limpar Histórico…", Safari).
- **a Apple TV** (feminine) for the device, where English says "the TV" or
  "the Apple TV": "desta Apple TV", "na Apple TV" (Apple, TVSettings). A
  television set is **a TV** or **o televisor** (Apple: "para ver se a TV
  responde").
- **o Siri Remote** (masculine), as Apple writes it. A remote in general is
  **o controle remoto** (Apple: "Controles Remotos e Dispositivos").
- A phone is **o celular** (ours; what Brazilians call any phone). The
  panel runs on any phone, so "iPhone" only where the English says iPhone.
- Apple keeps "Apple TV" and "Siri Remote" together with a no-break space;
  the English strings here use a plain space, and so does this translation.

## Apple's controls

| English | Brazilian Portuguese | Source |
| --- | --- | --- |
| Siri Remote | Siri Remote (o) | Apple, TVSettings |
| clickpad | clickpad (o) | Apple, TVSettings ("Clickpad") |
| touch surface | superfície de toque | Apple, TVSettings |
| Select (the clickpad's press) | pressionar o clickpad; Hold Select: manter o clickpad pressionado | ours; Apple names no button for it and its Brazilian help text says "pressione … e mantenha-a pressionada" for the touch surface. The Remote Controls Guide's inputs are "Pressionar o Clickpad" and "Manter o Clickpad Pressionado"; the phone's on-screen key is "Selecionar" |
| Back | Voltar (botão Voltar) | Apple |
| Play/Pause | Reproduzir/Pausar | Apple, TVSettings ("pressione Reproduzir/Pausar") |
| TV button | botão TV | Apple, TVSettings |
| Home Screen | Tela de Início | Apple, TVSettings |
| Top Shelf | Prateleira Superior | Apple, TVSettings |
| Click Only | Apenas Clicar | Apple, TVSettings |
| Tap to Click | Tocar para Clicar | ours, after the Mac trackpad's "Tocar para clicar" (not in the strings read) |
| Settings | Ajustes | Apple |
| General | Geral | Apple, TVSettings |
| Appearance | Aparência | Apple, TVSettings |
| About | Sobre | Apple, TVSettings |
| Accessibility | Acessibilidade | Apple, TVSettings |
| Privacy | Privacidade | Apple |
| Advanced | Avançado | Apple, Safari |
| Dark, Light (appearance) | Escura, Clara (a aparência) | Apple, TVSettings |
| Automatic | Automático; Automática for a feminine noun (a aparência) | Apple, TVSettings |
| On, Off | Ativado, Desativado (Ativada, Desativada after a feminine noun) | Apple, TVSettings |
| Turn On, Turn Off | Ativar, Desativar | Apple, TVSettings |
| Cancel, Done, OK | Cancelar, OK, OK | Apple (Done is "OK" in Apple's Brazilian Portuguese) |
| Allow, Don't Allow | Permitir, Não Permitir | Apple, TVSettings and iOS |
| Not Now | Agora Não | Apple |
| Save | Salvar | Apple, Safari |
| Delete, Remove | Apagar, Remover | Apple, TVSettings |
| Reset | Redefinir | Apple, TVSettings |
| Default | Padrão | Apple, TVSettings |
| Rename | Renomear | Apple, TVSettings |
| Sign In | Iniciar Sessão | Apple, TVSettings |
| Password | Senha | Apple, TVSettings |
| Picture in Picture | PIP | Apple, PineBoard and Safari ("Entrar em PIP") |
| Keyboard, Dictation | Teclado, Ditado | Apple, TVSettings |
| Search (verb, button) | Buscar | Apple, Safari and tvOS |
| Continue | Continuar | Apple |
| Close, Open, Edit | Fechar, Abrir, Editar | Apple |
| Show All, Show More, Show Less | Mostrar Tudo, Mostrar Mais, Mostrar Menos | Apple, Safari |
| Forget This Device | Esquecer Este Dispositivo | Apple, TVSettings |
| Pair, paired, unpair | emparelhar, emparelhado, desemparelhar | Apple, TVSettings |
| player (video) | reprodutor | Apple, PineBoard ("Para abrir o reprodutor") |
| Mute | Silenciar | Apple |
| Learn More | Saiba Mais | Apple |
| passcode | código | Apple, TVSettings |

## Safari's words

| English | Brazilian Portuguese | Source |
| --- | --- | --- |
| Tab, Tabs, New Tab, Close Tab | Aba, Abas, Nova Aba, Fechar Aba | Apple, Safari |
| Private tab, Private Browsing | aba privada, Navegação Privada | Apple, Safari |
| Bookmarks | Favoritos | Apple, Safari (Apple's Brazilian Safari calls bookmarks Favoritos) |
| Favorites | Preferidos | Apple, Safari (and so Favorites never become Favoritos) |
| History | Histórico | Apple, Safari |
| Start Page | Página de Entrada | Apple, Safari |
| Home Page | Página Inicial | Apple, Safari |
| Reader, Show Reader, Hide Reader | Leitor, Mostrar Leitor, Ocultar Leitor | Apple, Safari |
| Reading List | Lista de Leitura | Apple, Safari (a different feature from Save for Later) |
| Sidebar | Barra Lateral | Apple, Safari |
| Toolbar | Barra de Ferramentas | Apple, Safari |
| Share | Compartilhar | Apple |
| Website Settings | Ajustes do Site | Apple, Safari |
| Content Blockers | Bloqueadores de Conteúdo | Apple, Safari |
| Extensions | Extensões | Apple, Safari |
| Profiles, Profile | Perfis, Perfil | Apple, Safari and TVSettings |
| Pop-ups | Pop-ups | ours (Safari's "Janelas Pop-up" is longer than a row needs) |
| Clear History | Limpar Histórico | Apple, Safari ("Limpar Histórico…") |
| Clear Website Data | Limpar Dados de Sites | Apple, Safari |
| Find on Page | Buscar na Página | Apple, Safari ("Buscar na Página…") |
| Request Desktop Website | Solicitar Site para Computador | Apple, Safari for iOS (not in the Mac's strings) |
| Hide Distracting Items | Ocultar Itens que Distraem | Safari 18 for iOS, unsure: not in the Mac's strings |
| Untitled | Sem Título | Apple, Safari |
| Search Engine | Buscador | Apple, Safari |
| Page Zoom | Zoom da Página | Apple, Safari |
| Zoom In, Zoom Out | Ampliar, Reduzir | Apple, Safari |
| Auto-Play | Reprodução Automática | Apple, Safari |
| Copy Link | Copiar Link | Apple, Safari |
| Reload, Reload Page | Recarregar, Recarregar Página | Apple, Safari |
| Go Back, Go Forward | Voltar, Avançar | Apple, Safari |
| Mark as Read, Mark as Unread | Marcar como Lida, Marcar como Não Lida | Apple, Safari (a página) |
| Unread | Não Lidas (the filter); Não lida (one page) | Apple, Safari |
| Recently Closed | Fechadas Recentemente (as abas) | Apple, Safari |
| trackers | rastreadores | Apple, Safari |
| Ask, Allow, Deny | Perguntar, Permitir, Negar | Apple, Safari |
| Downloads | Downloads | Apple, Safari |

## The app's own features

| English | Brazilian Portuguese | Note |
| --- | --- | --- |
| Web Browser | Web Browser | the app's name: never translated |
| Smart Focus | Foco Inteligente | ours, after Apple's "Inteligente" for Smart (Pilha Inteligente, Inversão Inteligente) |
| Pointer | Ponteiro | ours, as the Mac calls the mouse pointer |
| Pointer Mode | Ponteiro | ours. The page menu's row holds the label and its value on one line: "Modo do Ponteiro" with "Foco Inteligente" measures 391 pt in the system font at the menu's sizes (Core Text on the Mac, body 29 pt and caption 25 pt), above the 362 pt of the German pair that was cut, and even "Modo do Ponteiro" with "Apenas Clicar" (369 pt) would be cut. "Ponteiro" with "Foco Inteligente" measures 273 pt, below the 306 pt German pair that fit. The toast says "Ponteiro: %@" to match. Measured, not yet seen on screen |
| Read Aloud | Ler em Voz Alta | ours |
| Save for Later | Ver Depois | ours, for the action and the list: one English key names both (Share and the sidebar), as YouTube's Brazilian "Assistir mais tarde" names a button and a list. "Salvar para Depois" would read as an action in the sidebar; "Para Depois" reads oddly after a preposition ("Remover de Para Depois"). Safari's Lista de Leitura is a different feature. Quoted inside a sentence: “Ver Depois” |
| Saved for Later | Adicionado a “Ver Depois” | ours |
| Dark Pages | Páginas Escuras | ours |
| Ad Blocking | Bloqueio de Anúncios | ours |
| Block Ads and Trackers | Bloquear Anúncios e Rastreadores | ours, with Apple's "rastreadores" |
| Block Ads on This Site (page menu) | Bloquear Anúncios no Site | ours; 326 pt, below the German rows that fit in the page menu. "Bloquear Anúncios Neste Site" (369 pt) is longer than it needs to be |
| Search or enter website (address field) | Buscar ou digitar site | ours; Safari's "Busque ou digite o nome do site" (31 characters) is longer than the 24 the field shows beside the sidebar |
| ads | anúncios | Apple's word in Brazilian Portuguese |
| block lists | listas de filtros | ours, as uBlock Origin's Brazilian Portuguese says |
| My Filters | Meus Filtros | ours |
| Userscripts | Userscripts | ours; the word Brazilian users of Tampermonkey and Greasemonkey know, and it matches `.user.js`. One is "um userscript" |
| Add-ons | Complementos | ours, as Firefox's Brazilian Portuguese says |
| Phone Remote | Controle pelo Celular | ours |
| This Site | Este Site | ours |
| Native Player | Reprodutor Integrado | ours, with Apple's "reprodutor" |
| Site's Player | Reprodutor do Site | ours |
| Hide Sticky Bars | Ocultar Barras Fixas | ours |
| Hide an Element | Ocultar um Elemento | ours |
| Answer Cookie Banners | Responder Banners de Cookies | ours; "banner de cookies" is the common Brazilian name |
| Continue Watching | Continue Assistindo | Apple, TV app ("lista Continue Assistindo", TVSettings) |
| Recently Deleted (profiles) | Apagados Recentemente | ours; Apple's Passwords calls its section "Apagadas" (SafariCore) |
| Guest | Convidado | ours, after the Mac's "Usuário Convidado" (from memory, not in the strings read) |
| Library (on the phone) | Biblioteca | ours, as Firefox's Brazilian Portuguese says |
| Diagnostics Log, log | Registro de Diagnóstico, registro | ours |
| Remote Controls Guide | Guia do Controle Remoto | ours |
| pattern (a profile's lock) | sequência | ours; "padrão", the word Android uses, is already Default here ("Padrão"), so "Remover Padrão" would be ambiguous |
| PIN pad | teclado do PIN | ours |
| Lock After | Bloquear Após | ours, after Apple's "Entrar em Repouso Após" |
| install sheet | tela de instalação | ours |
| Back Up, backup, Restore, Merge, Replace | Fazer Backup, backup, Restaurar, Mesclar, Substituir | ours, with Apple's "backup" and "Restaurar" |
| digest | hash | ours; the word Brazilian developers use |
| Pop-up (an extension's popup page) | Pop-up | ours |
| block list kinds: Ads, Privacy, Annoyances, Social Widgets, Malware and Scams, Regional, Other | Anúncios, Privacidade, Incômodos, Widgets Sociais, Malware e Golpes, Regionais, Outras | ours (listas, feminine) |
| accent colours | Clássico, Carmim, Esmeralda, Dourado, Lavanda, Nebulosa, Oceano, Rosa, Céu, Pôr do Sol | ours, as nouns, after the Mac's colour names (Azul, Grafite) |
| Hover | Passar o Ponteiro | ours |
| Snap to Links | Encaixar nos Links | ours |
| Arrow Buttons | Botões Direcionais | ours |
| Request As: Desktop, Mobile | Computador, Celular | ours, after Safari for iOS's "Solicitar Site para Computador" |
| Frames (a userscript's) | quadros | ours |
| Runs In, Runs On | Executado Em, Executado nas Páginas | ours |
| Who's browsing? | Quem está navegando? | ours |
| TV player (phone panel, Media) | No reprodutor (beside "Na página") | ours; short, as the line is a single small label |
| Open on TV | Open on TV | the Shortcut's name: not translated |
| Shortcut, Shortcuts | atalho, Atalhos (the app) | Apple, iOS |
| Shortcuts actions (the phone panel's recipe) | Planilha de Compartilhamento, Obter URLs da Entrada, Codificar em Base64, Formatar Data, Abrir URLs | unsure: from memory of iOS's Brazilian Shortcuts, not in the strings read; check in the Shortcuts app |
| Add to Home Screen, Open as Web App (iOS) | Adicionar à Tela de Início, Abrir como App Web | Apple, iOS; "Abrir como App Web" is unsure (iOS 26 wording, not in the strings read) |
| Control Center | Central de Controle | Apple |
| Skip Intro, Skip Recap, Skip Ad, Next Episode | Pular Abertura, Pular Recapitulação, Pular Anúncio, Próximo Episódio | ours, as Brazilian streaming services say |
| Strict Security | Segurança Rigorosa | ours |
| HTTPS-Only | Apenas HTTPS | ours, with Apple's "Apenas" (Apenas Clicar) |
| Referrer, Origin Only | Referrer, Apenas Origem | ours |
| website, site | site (o) | Apple |
| page | página; web page: página web | Apple |
