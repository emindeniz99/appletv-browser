# French glossary

The words the French translation uses for the app's features and for
Apple's own controls. A term marked **Apple** is the one Apple uses in French
tvOS 27.2 or Safari 27 (looked up with `mise run l10n:terms -- fr "<term>"`,
which reads the strings on the Mac and in the tvOS simulator runtime). A term
marked **ours** has no Apple counterpart and was chosen for the app; keep it
everywhere it appears, in the catalogs, the phone panel and the loader.

## Address and tone

- **vous**, never tu. Apple's French tvOS and Safari say vous ("Appuyez sur
  les boutons de réglage du volume … de votre télécommande Siri Remote",
  TVSettings; "Voulez-vous vraiment fermer ces onglets ?", Safari;
  "Voulez-vous vraiment supprimer %@ ?", TVSettings).
- Imperatives in the vous form: "Choisissez", "Appuyez", "Touchez",
  "Saisissez", "Ouvrez".
- Button and row labels: infinitive or noun, sentence case (only the first
  word capitalised), no full stop ("Fermer l’onglet", "Ajouter un signet").
  English Title Case becomes French sentence case everywhere.
- A UI name quoted inside a sentence takes French quotation marks with
  no-break spaces inside: « Pour plus tard ». A label that is only the name
  has none. A path of places has none either and keeps the capitals:
  Réglages > Général > Extensions (a no-break space before each ">", as
  Apple writes "Réglages > Général").
- A no-break space (U+00A0) before ? ! : ; and before % (« 50 % »), as in
  Apple's French ("Voulez-vous vraiment quitter cette page ?").
- The ellipsis follows the word with no space, as in Apple's French
  ("Effacer l’historique…", "Ajouter un signet…", Safari).
- The apostrophe is the typographic one, ’ ("l’onglet"), as in Apple's French.
  Code, file names and examples keep their own characters.
- **l’Apple TV** (feminine: "Votre Apple TV a été mise à jour", PineBoard) for
  the device, where English says "the TV" or "the Apple TV": "sur l’Apple TV",
  "de l’Apple TV", "cette Apple TV". A television set is **le téléviseur**
  (Apple, TVSettings). "Apple TV" itself keeps a plain space, as German did.
- Plurals: French has one (0 and 1), many and other. "one" covers 0 too
  ("0 onglet"); "many" (a million and up) reads as "other".
- Units: Mo for MB, s for seconds, with a no-break space after the number.

## Apple's controls

| English | French | Source |
| --- | --- | --- |
| Siri Remote | Siri Remote (la télécommande Siri Remote, votre Siri Remote) | Apple, TVSettings |
| remote | télécommande | Apple, TVSettings |
| clickpad | clickpad (le) | Apple, TVSettings ("Clickpad") |
| touch surface | surface tactile | Apple, TVSettings |
| Select (the clickpad's press) | appuyer sur le clickpad; hold Select: maintenir le clickpad enfoncé | ours; Apple names no button for it and says "maintenez enfoncé" for press and hold |
| Back | Retour (le bouton Retour) | Apple, Siri, TVSettings |
| Play/Pause | Lecture/Pause | Apple, TVSettings ("appuyez sur Lecture/Pause") |
| TV button | bouton TV | Apple, TVSettings |
| Home Screen | écran d’accueil | Apple, TVSettings |
| Top Shelf | À ne pas manquer | Apple, TVSettings ("Personnalisez la catégorie « À ne pas manquer » de votre écran d’accueil") |
| Click Only | Appuyer uniquement | Apple, TVSettings (Clickpad) |
| Click and Touch | Appuyer et toucher | Apple, TVSettings (Clickpad) |
| Tap to Click | Toucher pour cliquer | Apple, macOS trackpad |
| press, tap, swipe, hold | appuyer, toucher, balayer, maintenir enfoncé | Apple, TVSettings |
| Settings | Réglages | Apple |
| General | Général | Apple |
| Appearance | Aspect | Apple, TVSettings |
| About | À propos | Apple, TVSettings |
| Accessibility | Accessibilité | Apple, TVSettings |
| Privacy | Confidentialité | Apple |
| Advanced | Avancé | Apple, Safari ("Avancés" as its pane, plural) |
| Dark, Light | Sombre, Clair | Apple, TVSettings |
| Automatic | Automatique | Apple, TVSettings |
| On, Off (a setting's value) | Oui, Non | Apple, TVSettings (Safari says Activé, Désactivé) |
| Turn On, Turn Off | Activer, Désactiver | Apple, TVSettings and Safari |
| Cancel, Done, OK | Annuler, OK, OK | Apple, TVSettings (Done is "OK" in tvOS's Settings; Safari's "Terminé" where OK would clash) |
| Allow, Don't Allow | Autoriser, Ne pas autoriser | Apple, Safari and TVSettings |
| Not Now | Plus tard | Apple, TVSettings |
| Save | Enregistrer | Apple, Safari |
| Delete | Supprimer | Apple |
| Remove (from a list, nothing deleted) | Retirer | ours; Apple says Supprimer for both, but DESIGN.md keeps "remove from a list" apart from deleting |
| Reset | Réinitialiser | Apple, TVSettings |
| Default | Par défaut | Apple, TVSettings |
| Rename | Renommer | Apple |
| Sign In | Se connecter | Apple |
| Password | Mot de passe | Apple, TVSettings |
| Picture in Picture | Image dans l’image | Apple, PineBoard |
| Keyboard, Dictation | Clavier, Dictée | Apple, TVSettings |
| Manage | Gérer | Apple |
| Learn More | En savoir plus | Apple |
| Retry | Réessayer | Apple, Safari |
| Loading… | Chargement… | Apple, TVKit |
| Back Up, backup, Restore | Sauvegarder, sauvegarde, Restaurer | Apple, TVSettings and PineBoard |
| Import, Export | Importer, Exporter | Apple, Safari |
| Connected, Not Connected | Connecté, Non connecté | Apple, TVSettings |
| Remotes and Devices | Télécommandes et appareils | Apple, TVSettings |
| Mute | Couper le son | Apple |
| Volume | Volume | Apple |
| Bluetooth pairing: pair, paired, unpair | jumeler, jumelé, déjumeler | Apple, TVSettings and Safari |

## Safari's words

| English | French | Source |
| --- | --- | --- |
| Tab, Tabs, New Tab, Close Tab | Onglet, Onglets, Nouvel onglet, Fermer l’onglet | Apple, Safari |
| Private tab, Private Browsing | Onglet privé, Navigation privée | Apple, Safari |
| Bookmarks, Add Bookmark | Signets, Ajouter un signet | Apple, Safari |
| Favorites, Add to Favorites | Favoris, Ajouter aux Favoris | Apple, Safari |
| History, Clear History | Historique, Effacer l’historique | Apple, Safari |
| Start Page | Page de démarrage | Apple, Safari |
| Home Page | Page d’accueil | Apple, Safari |
| Reader, Show Reader, Hide Reader | Lecteur, Afficher le lecteur, Masquer le lecteur | Apple, Safari |
| Reading List (Safari's, for contrast) | Liste de lecture | Apple, Safari: not used by the app |
| Sidebar | Barre latérale | Apple, Safari |
| Toolbar | Barre d’outils | Apple, macOS |
| Share | Partager | Apple, Safari |
| Website Settings | Réglages du site web | Apple, Safari |
| Content Blockers | Bloqueurs de contenu | Apple, Safari |
| Extensions | Extensions | Apple, Safari |
| Profiles, Profile | Profils, Profil | Apple, Safari and TVSettings |
| Pop-ups | Pop-up (label); fenêtres pop-up (prose) | Apple, Safari |
| Find on Page | Rechercher dans la page | Apple, Safari ("Rechercher dans la page…") |
| Request Desktop Website | Demander le site pour ordinateur | Safari for iOS, from memory: not in the Mac's strings; unsure |
| Hide Distracting Items | Masquer les éléments gênants | Apple, Safari |
| Untitled | Sans titre | Apple, Safari |
| Recently Closed | Récemment fermés | Apple, Safari |
| Recently Deleted | Suppressions récentes | Apple, Passwords (SafariCore) |
| Search or enter website (address field) | Recherche ou site web | ours, after Safari's "Recherche ou nom d’un site", which is 26 characters, over the field's 24 beside the sidebar |
| Open in New Tab | Ouvrir dans un nouvel onglet | Apple, Safari |
| Reload, Stop | Recharger, Arrêter | Apple, Safari |
| Copy Link | Copier le lien | Apple, Safari |
| Zoom In, Zoom Out | Zoom avant, Zoom arrière | Apple, Safari |
| trackers | traqueurs | Apple, Safari |
| Prevent Cross-Site Tracking | Empêcher le suivi intersite | Apple, Safari |
| Hide IP Address | Masquer l’adresse IP | Apple, Safari |
| Downloads | Téléchargements | Apple, Safari |

## The app's own features

| English | French | Note |
| --- | --- | --- |
| Web Browser | Web Browser | the app's name: never translated |
| Smart Focus | Focus intelligent | ours, as Apple says "intelligent" for Smart (Pile intelligente, Inversion intelligente) |
| Pointer (the mode) | Pointeur | ours |
| Pointer Mode | Mode pointeur | ours. "Pointeur" (2026-12-01) was short only to fit the page menu's row beside its value; the row now puts a value that does not fit under the name (2026-12-02) |
| Use Smart Focus, Use Pointer, Use Click Only (link menu) | Utiliser le focus intelligent, Utiliser le pointeur, Utiliser « Appuyer uniquement » | ours |
| Read Aloud | Lire à voix haute (the row); lecture à voix haute (the feature in prose) | ours |
| Read Aloud (the Settings section of the voice) | Lecture à voix haute | ours; its own key (`settings.readAloud.header`) since 2026-12-02, so it can be the feature's name, not the command |
| Pause Reading, Resume Reading | Suspendre la lecture, Reprendre la lecture | ours |
| Save for Later (the command: Share, the held menus) | Enregistrer pour plus tard | ours; since 2026-12-02 the list has its own key (`savedPages.title`), so the command can read as one |
| Save for Later (the list: the sidebar, the start page, its panel) | Pour plus tard | ours |
| Saved for Later | Enregistré pour plus tard | ours |
| Dark Pages | Pages sombres | ours |
| Ad Blocking | Blocage des publicités | ours |
| Ads (a block list kind) | Publicités | ours |
| Block Ads and Trackers | Bloquer les publicités et les traqueurs | ours |
| Block Ads on This Site (page menu) | Bloquer les publicités ici | ours; measured narrower than German's "Werbung hier blockieren", which fits |
| block lists | listes de filtres | ours, as uBlock Origin's French says |
| My Filters | Mes filtres | ours, as uBlock Origin's French says |
| Userscripts, userscript | Scripts utilisateur, script utilisateur | ours; the words French Greasy Fork and Tampermonkey use |
| Add-ons | Modules complémentaires | ours, as Firefox's French says |
| Phone Remote | Télécommande mobile | ours |
| This Site | Ce site | ours |
| Native Player | Lecteur intégré | ours |
| Site's Player | Lecteur du site | ours |
| Hide Sticky Bars | Masquer les barres fixes | ours |
| Hide an Element | Masquer un élément | ours |
| Answer Cookie Banners | Répondre aux bannières de cookies | ours |
| Continue Watching | Continuer à regarder | ours; not "Reprendre la lecture", which is Read Aloud's Resume Reading |
| Guest | Invité (le profil Invité) | ours |
| Library (on the phone) | Bibliothèque | ours, as Firefox's French says |
| Diagnostics Log | Journal de diagnostic | ours |
| Remote Controls Guide | Guide de la télécommande | ours |
| Request As | Se présenter comme | ours |
| Open on TV | Open on TV | the Shortcut's name: not translated |
| Shortcut, Shortcuts | Raccourci, Raccourcis | Apple, iOS (the Shortcuts app is Raccourcis) |
| Skip Intro, Skip Recap, Skip Ad, Next Episode | Passer l’intro, Passer le récap, Passer la pub, Épisode suivant | ours |
| Strict Security | Sécurité stricte | ours |
| HTTPS-Only | HTTPS uniquement | ours |
| Referrer, Origin Only | Référent, Origine uniquement | ours |
| keyword (of a search engine) | mot-clé | ours |
| search engine | moteur de recherche | Apple |
| website, site | site web, site (le) | Apple |
| page | page; web page: page web | Apple |
| Allow Redirects on This Site (page menu) | Autoriser les redirections ici | ours; "… sur ce site" measured 455 pt, between German's 417 (fits) and 501 (cut) |
| Clear Overlays, overlay | Retirer les surcouches, surcouche | ours |
| an invisible layer over the page | calque | ours |
| Top, Bottom (page menu) | En haut, En bas | ours |
| Arrow Buttons, the arrows | Touches fléchées, les flèches | ours |
| Request As, Request Websites As | Se présenter comme, Se présenter aux sites comme | ours |
| Desktop, Mobile (Request As) | Ordinateur, Mobile | ours, after Safari for iOS's "site pour ordinateur" |
| Use Reader Automatically | Utiliser le lecteur automatiquement | Safari for iOS, from memory |
| Native Player in prose next to Reader | lecteur intégré; other video players: lecteurs vidéo | ours: Reader is "lecteur" too, so a video player in prose says "vidéo" |
| Fit to Width, Fitted | Ajuster à la largeur, Ajusté | ours |
| Page Zoom, Default Page Zoom | Zoom de la page, Zoom par défaut des pages | ours |
| Text Size, Minimum Font Size, Bolder Text | Taille du texte, Taille de police minimale, Texte plus gras | ours |
| Snap to Links | Aimanter aux liens | ours |
| Safe Area (page margins) | Zone de sécurité | ours |
| Accent Color | Couleur d’accentuation | Apple, macOS |
| App Language, Website Language | Langue de l’app, Langue des sites web | ours |
| Captions | Sous-titres codés | Apple, tvOS (from memory: not in the looked-up strings) |
| Subtitle Delay, Earlier, Later | Décalage des sous-titres, Plus tôt, Plus tard | ours |
| Start Over (player) | Lire depuis le début | ours, after the TV app |
| Keep Playing, Pause the Media | Continuer la lecture, Mettre le média en pause | ours |
| Best Available, Enhanced, Premium (voices) | Meilleure voix disponible, Améliorée, Premium | ours; Améliorée as iOS's voice list |
| Read Aloud Speed, Read Aloud Voices | Vitesse de lecture à voix haute, Voix pour la lecture à voix haute | ours |
| Check for Updates (app), Check for Update (one add-on) | Rechercher des mises à jour, Rechercher une mise à jour | ours |
| install sheet | écran d’installation | ours |
| block list kinds: Ads, Annoyances, Privacy, Malware and Scams, Social Widgets, Regional, Other | Publicités, Nuisances, Confidentialité, Logiciels malveillants et arnaques, Widgets sociaux, Régionales, Autres | ours |
| trusted rules, Trusted Clicks | règles de confiance, Clics de confiance | ours |
| fetch, refresh, convert, compile (lists) | récupérer, actualiser, convertir, compiler | ours |
| pattern (a URL match pattern) | motif | ours |
| pattern (a profile's direction lock) | schéma | ours, as Android's French lock screen says; kept apart from "motif" |
| PIN | code PIN | ours |
| Lock After, Ask at Launch | Verrouiller après, Demander au lancement | ours |
| Recently Deleted (profiles) | Suppressions récentes | Apple, as above |
| frames | cadres | ours |
| Select (the phone remote's key) | Sélectionner | ours |
| Select, Hold Select (Remote Controls Guide inputs) | Appui sur le clickpad, Appui prolongé sur le clickpad | ours |
| Add to Home Screen (iOS share sheet) | Sur l’écran d’accueil | Apple, iOS |
| Open as Web App (iOS) | Ouvrir en tant qu’app web | iOS 26, from memory; unsure |
| Shortcuts actions: Get URLs from Input, Base64 Encode, Format Date, Open URLs, Text | Obtenir les URL de l’entrée, Encoder en Base64, Formater la date, Ouvrir les URL, Texte | Shortcuts, from memory; unsure |
| Diagnostics | Diagnostic | ours |
| Build (a build number) | Build | ours; the word French developers use |
| Global Privacy Control | Global Privacy Control | the standard's name: not translated |
