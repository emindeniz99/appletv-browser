# Spanish glossary

The words the Spanish translation uses for the app's features and for
Apple's own controls. The language is `es`, the neutral Spanish of Apple's
own Spanish localization (Spain's conventions: "pulsar", "mando a
distancia", "vídeo"), not a regional variant. A term marked **Apple** is the
one Apple uses in Spanish tvOS 27.2 or Safari 27 (looked up with
`mise run l10n:terms -- es "<term>"`, which reads the strings on the Mac and
in the tvOS simulator runtime). A term marked **ours** has no Apple
counterpart and was chosen for the app; keep it everywhere it appears, in
the catalogs, the phone panel and the loader.

## Address and tone

- **tú**, never usted. Apple's Spanish tvOS and Safari say tú ("¿Seguro
  que quieres cerrar estas pestañas?", Safari; "Pulsa los botones de
  volumen y silencio en el Siri Remote", TVSettings; "¿Seguro que quieres
  eliminar %@?", TVSettings).
- Imperatives in the tú form: "Selecciona", "Pulsa", "Mantén pulsado",
  "Desliza", "Introduce", "Activa", "Ve a".
- Button, row and menu labels: infinitive or noun, sentence case, no full
  stop ("Cerrar pestaña", "Añadir marcador", "Nueva carpeta").
- Questions and exclamations open with ¿ and ¡.
- A UI name quoted inside a sentence takes curly double quotes, as Apple's
  Spanish does: “Para más tarde”, la opción “Una pantalla de inicio”. A
  label that is only the name has none. A Settings path is not quoted:
  Ajustes > General > Extensiones.
- An ellipsis follows the word with no space, as in Apple's Spanish
  ("Borrar historial…", Safari).
- **el Apple TV** (masculine) for the device, where English says "the TV"
  or "the Apple TV". A television set is **el televisor** (Apple,
  TVSettings).
- The phone: **el teléfono** (generic; Apple writes "iPhone" when it means
  one). "Móvil" names only the mobile kind of website (Request As), never
  the phone.
- Numbers keep the English digits, with no separator in four digits ("1000
  páginas"); a percent sign follows a no-break space ("100 %"). A value in
  parentheses keeps the capital it has as a choice: "Por omisión (Tras un
  clic)".

## Apple's controls

| English | Spanish | Source |
| --- | --- | --- |
| Siri Remote | Siri Remote (el) | Apple, TVSettings ("en el Siri Remote") |
| remote (generic) | mando, mando a distancia | Apple, TVSettings |
| clickpad | clickpad (el) | Apple, TVSettings ("Clickpad") |
| touch surface | superficie táctil | Apple, TVSettings |
| Select (the clickpad's press) | “Seleccionar” in a sentence; Seleccionar as the Remote Controls Guide's input | ours; Apple names no button for it |
| Hold Select | Mantén pulsado “Seleccionar”; the guide's input: Mantener pulsado Seleccionar | ours, with Apple's "mantén pulsado" |
| press, press and hold | pulsar, mantener pulsado | Apple, TVSettings |
| swipe | deslizar | Apple, TVPlayback |
| Back (the remote's button) | Atrás; "Pulsa el botón Atrás" | Apple, Siri, TVSettings |
| Menu (the old remote's name for Back) | Atrás | Apple renamed the button; "Menu closes" is "Atrás para cerrar" |
| Play/Pause | Reproducción/Pausa ("Pulsa Reproducción/Pausa"); the phone's button: el botón de reproducción/pausa | Apple, TVSystemUI ("el botón de reproducción/pausa") |
| arrows (the clickpad's ring) | flechas; Arrow Buttons: Botones de flecha | ours |
| Control Center | Centro de control | Apple, TVSystemUIService |
| TV button | botón TV | Apple, TVSettings |
| Home Screen | pantalla de inicio | Apple, TVSettings |
| Top Shelf | barra superior | Apple, TVSettings |
| Click Only | Solo hacer clic | Apple, TVSettings |
| Tap to Click | Tocar para hacer clic | Apple, macOS trackpad |
| Settings | Ajustes | Apple |
| General | General | Apple |
| Appearance | Aspecto | Apple, TVSettings |
| About | Información | Apple, TVSettings |
| Accessibility | Accesibilidad | Apple, TVSettings |
| Privacy | Privacidad | Apple |
| Advanced | Avanzado | Apple, Safari |
| Dark, Light | Oscuro, Claro | Apple, TVSettings |
| Automatic | Automático | Apple, TVSettings |
| On, Off (a row's value) | Sí, No | Apple, TVSettings |
| on, off (in a sentence) | activado, desactivado | Apple, Safari, TVSystemUIService |
| Turn On, Turn Off | Activar, Desactivar | Apple |
| Cancel | Cancelar | Apple |
| Done, OK | OK | Apple, tvOS (Safari on the Mac says Aceptar; tvOS says OK) |
| Allow, Don't Allow | Permitir, No permitir | Apple, Safari |
| Not Now | Ahora no | Apple |
| Save | Guardar | Apple, Safari |
| Delete, Remove | Eliminar | Apple uses Eliminar for both ("Eliminar de la lista de lectura") |
| Clear | Borrar | Apple, Safari |
| Reset | Restablecer | Apple, TVSettings |
| Restore | Restaurar | Apple, PineBoard |
| Default | por omisión | Apple, Safari and TVSettings ("Por omisión", "perfil por omisión") |
| Rename | Renombrar | Apple |
| Edit | Editar | Apple |
| Sign In | Iniciar sesión | Apple |
| Password | Contraseña | Apple, TVSettings |
| Picture in Picture | Imagen dentro de imagen | Apple, PineBoard |
| Keyboard, Dictation | Teclado, Dictado | Apple, TVSettings |
| Continue | Continuar | Apple |
| Retry | Reintentar | Apple, Safari |
| Learn More | Más información | Apple |
| Import, Export | Importar, Exportar | Apple |
| Pair, paired, unpair | enlazar, enlazado, desenlazar | Apple's word for Bluetooth pairing, TVSettings |
| Shortcut, Shortcuts | atajo, Atajos | Apple, iOS (the Shortcuts app is "Atajos") |
| Shortcuts actions in the recipe | “Obtener URL de la entrada”, “Codificar en Base64”, “Formatear fecha”, “Abrir URL”; Share Sheet: hoja para compartir | unsure: written from memory of iOS's Spanish Shortcuts, not looked up |
| Add to Home Screen (iPhone) | Añadir a pantalla de inicio | Apple, iOS Share sheet (no article) |
| Open as Web App (iPhone) | Abrir como app web | iOS 26; unsure, from memory |
| Trackpad | trackpad | Apple |
| Quit | Salir | Apple |
| Snapshot | instantánea | Apple |
| User Name | nombre de usuario | Apple |
| Video | vídeo | Apple, TVSettings |
| Audio | audio | Apple |

## Safari's words

| English | Spanish | Source |
| --- | --- | --- |
| Tab, Tabs, New Tab, Close Tab | pestaña, Pestañas, Nueva pestaña, Cerrar pestaña | Apple, Safari |
| Close Other Tabs | Cerrar el resto de pestañas | Apple, Safari |
| Private tab, Private Browsing | pestaña privada, Navegación privada | Apple, Safari |
| Bookmarks, Bookmark | Marcadores, marcador | Apple, Safari |
| Favorites | Favoritos | Apple, Safari |
| History | Historial | Apple, Safari |
| Start Page | Página principal | Apple, Safari |
| Home Page | página de inicio | Apple, Safari |
| Reader, Show Reader, Hide Reader | Lector, Mostrar lector, Ocultar lector | Apple, Safari |
| Sidebar | barra lateral | Apple, Safari |
| Toolbar | barra de herramientas | Apple, Safari |
| Share | Compartir | Apple |
| Website Settings | Ajustes del sitio web | Apple, Safari |
| Content Blockers | Bloqueadores de contenido | Apple, Safari |
| Extensions | Extensiones | Apple, Safari |
| Profiles, Profile | Perfiles, perfil | Apple, Safari and TVSettings |
| Pop-ups, pop-up window | ventanas emergentes, ventana emergente | Apple, Safari |
| Clear History | Borrar historial | Apple, Safari |
| Clear Website Data | Borrar datos del sitio web | Apple, Safari |
| Find on Page | Buscar en la página | Apple, Safari |
| Request Desktop Website | Solicitar sitio web de escritorio | Apple, Safari for iOS. In the page menu it measures 12.6 em in SF Pro, under German's "Ablenkende Objekte ausblenden" (13.6 em), which fits that menu |
| Hide Distracting Items | Ocultar distracciones | after Safari's "Oculta las distracciones"; unsure, the Mac's string is the only one found |
| Untitled | Sin título | Apple, Safari |
| Recently Closed | Cerradas recientemente | Apple, Safari (the tabs, feminine) |
| Reading List | lista de lectura | Apple, Safari (a different feature) |
| Search Engine | buscador | Apple, Safari |
| Prevent Cross-Site Tracking | Impedir seguimiento entre sitios | Apple, Safari |
| trackers | rastreadores | Apple, Safari |
| Cookies | cookies | Apple, Safari |
| AutoFill | Autorrelleno | Apple, Safari |
| Downloads | Descargas | Apple, Safari |
| Go Back, Go Forward | Retroceder, Avanzar | Apple, Safari |
| Reload | Volver a cargar | Apple, Safari |
| Stop | Detener | Apple, Safari |
| Copy Link | Copiar enlace | Apple, Safari |
| Mark as Read, Mark as Unread | Marcar como leído, Marcar como no leído | Apple, Safari |
| Show All | Mostrar todo | Apple |
| Address | dirección | Apple, Safari |
| Keyword | palabra clave | Apple, Safari |
| Folder, New Folder | carpeta, Nueva carpeta | Apple, Safari |

## The app's own features

| English | Spanish | Note |
| --- | --- | --- |
| Web Browser | Web Browser | the app's name: never translated |
| Smart Focus | Foco inteligente | ours; Apple translates "Smart" as "inteligente" (campo de búsqueda inteligente) |
| Pointer | Puntero | ours |
| Pointer Mode | Modo de puntero | ours. The same key names the Settings row, the toast ("Modo de puntero: Puntero") and the phone's This Site row. "Modo" (2026-12-01) was short only to fit the page menu's row beside its value; the row now puts a value that does not fit under the name (2026-12-02) |
| Use Smart Focus, Use Pointer, Use Click Only (link menu) | Usar “Foco inteligente”, Usar el puntero, Usar “Solo hacer clic” | ours |
| Read Aloud | Leer en voz alta | ours |
| Read Aloud (the Settings section of the voice) | Lectura en voz alta | ours; its own key (`settings.readAloud.header`) since 2026-12-02, so it can be the feature's name, not the command |
| Save for Later (the command: Share, the held menus) | Guardar para más tarde | ours; since 2026-12-02 the list has its own key (`savedPages.title`), so the command can read as one |
| Save for Later (the list: the sidebar, the start page, its panel) | Para más tarde | ours |
| Saved for Later | Guardado para más tarde | ours |
| Dark Pages | Páginas oscuras | ours |
| Ad Blocking | Bloqueo de anuncios | ours |
| Block Ads and Trackers | Bloquear anuncios y rastreadores | ours, with Apple's "rastreadores" |
| Block Ads on This Site (page menu) | Bloquear anuncios aquí | ours; short for the page menu row |
| Search or enter website (address field) | Buscar o ir a un sitio | ours; Safari's "Buscar o introducir sitio web" is longer than the 24 characters the field shows beside the sidebar |
| Clear Overlays (page menu) | Quitar superposiciones | ours |
| Top, Bottom (page menu) | Principio, Final | ours |
| Show Hidden Items | Mostrar elementos ocultos | ours |
| Keep Playing | Seguir reproduciendo | ours |
| Keep Blocking | Seguir bloqueando | ours |
| Default Page Zoom | Zoom de página por omisión | ours, with Apple's "por omisión" |
| Fitted (page zoom) | Ajustada | ours (la página) |
| overlay | superposición | ours |
| Forget, Forget All Phones | Omitir, Omitir todos los teléfonos | Apple's word for forget ("Omitir este mando a distancia", TVSettings) |
| Captions | Subtítulos descriptivos | Apple, PineBoard |
| Live (a stream) | En directo | ours, as Spain's TV says |
| Background (an extension's page) | segundo plano | Apple |
| Frames | marcos | ours |
| Hover (setting) | Pasar el puntero | ours |
| Back closes (extension page hint) | Atrás para cerrar | ours; the English said Menu, the old remote's name for Back, until 2026-12-02 |
| Frequently Visited | Visitados con frecuencia | Apple, Safari |
| Global Privacy Control | Control global de privacidad | ours (Apple also translates "No rastrear") |
| Malware and Scams, Annoyances, Ads | Malware y estafas, Molestias, Anuncios | ours, block list kinds |
| Built In | Integrados | ours |
| the count of add-ons on ("%lld On") | %lld en uso | ours; gender-neutral for scripts and extensions |
| block lists | listas de filtros | ours, as uBlock Origin's Spanish says |
| My Filters | Mis filtros | ours, as uBlock Origin's Spanish says |
| Userscripts, userscript | Scripts de usuario, script de usuario | ours; the words Spanish users of Tampermonkey know |
| Add-ons | Complementos | ours, as Firefox's Spanish says |
| Phone Remote | Mando en el teléfono | ours, after Apple's "App Mando" |
| This Site | Este sitio | ours |
| Native Player | Reproductor integrado | ours |
| Site's Player | Reproductor del sitio | ours |
| Hide Sticky Bars | Ocultar barras fijas | ours |
| Hide an Element | Ocultar un elemento | ours |
| Answer Cookie Banners | Responder a avisos de cookies | ours |
| cookie banner | aviso de cookies | ours |
| Continue Watching | Seguir viendo | ours |
| Recently Deleted (profiles) | Eliminados recientemente | ours, after Apple's "Recién eliminadas" (Passwords) |
| Guest | Invitado | ours |
| Library (on the phone) | Biblioteca | Apple's word for a library (TVSettings) |
| Diagnostics Log | Registro de diagnóstico | ours |
| Remote Controls Guide | Guía del mando | ours |
| Open on TV | Open on TV | the Shortcut's name: not translated |
| Skip Intro, Skip Recap, Skip Ad, Next Episode | Omitir intro, Omitir resumen, Omitir anuncio, Siguiente episodio | ours, with Apple's "Omitir" for skip |
| Strict Security | Seguridad estricta | ours |
| HTTPS-Only | Solo HTTPS | ours |
| Referrer, Origin Only | Referrer, Solo origen | ours; "Referrer" is the HTTP header's name |
| Toolbar (the phone remote's key, beside Back, Home and Select) | Herramientas | ours; "Barra de herramientas" wraps to two lines under the key's icon in the four-key row |
| TV player (the phone's Media card) | Reproductor integrado | ours; the same player as Native Player |
| Back Up (the backup sheet's button) | Crear copia | ours; the sheet's title and row say "copia de seguridad" |
| Back Up This Profile… | Hacer copia de seguridad de este perfil… | Apple's "copia de seguridad" |
| Merge, Replace (restore) | Combinar, Sustituir | ours |
| install sheet | hoja de instalación | ours |
| setup text (Open on TV) | texto de configuración | ours |
| Forget Shortcut Keys | Borrar las claves de los atajos | ours; "Omitir" is kept for devices, as Apple does |
| Unexpected Ends | Cierres inesperados | ours |
| Needs Reinstalling | Requiere reinstalación | ours, gender-neutral for scripts and extensions |
| Hold: (a button's hint) | Mantén pulsado: | ours |
| Tab History | Historial de la pestaña | ours |
| Show Unread (pages) | Mostrar no leídas | ours (las páginas) |
| Make Default | Usar por omisión | ours |
| Ask at Launch, Lock After | Preguntar al abrir, Bloquear después de | ours |
| PIN, pattern | PIN (plural los PIN), patrón | Apple writes "PIN"; patrón as Android's Spanish says for an unlock pattern |
| Who's browsing? | ¿Quién está navegando? | ours |
| Me (the first profile) | Yo | ours |
| Guest (as a subject) | Invitado, without an article: "Invitado no guarda marcadores" | ours; it is the profile's name |
| counts in the phone panel ("{0} selected", "Adds {0}") | a label and a colon: "Seleccionados: {0}", "Añade: {0}" | ours; the panel has no plural forms, so a colon keeps "1" correct |
| website, site | sitio web, sitio | Apple |
| page | página; web page: página web | Apple |
