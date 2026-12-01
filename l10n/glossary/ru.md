# Russian glossary

The words the Russian translation uses for the app's features and for
Apple's own controls. A term marked **Apple** is the one Apple uses in
Russian tvOS 27.2 or Safari 27 (looked up with `mise run l10n:terms -- ru
"<term>"`, which reads the strings on the Mac and in the tvOS simulator
runtime). A term marked **ours** has no Apple counterpart and was chosen for
the app; keep it everywhere it appears, in the catalogs, the phone panel and
the loader.

## Address and tone

- **Вы**, capitalised, as Apple's Russian writes it: "Вы", "Ваш", "Вам"
  ("Теперь Ваш пульт можно использовать с этим Apple TV", TVSettings;
  "Вы действительно хотите закрыть эту вкладку?", Safari).
- Imperatives in the Вы form: "Выберите", "Нажмите", "Введите", "Откройте".
- Button and row labels: infinitive or noun, no full stop ("Закрыть
  вкладку", "Добавить в закладки").
- A UI name quoted inside a sentence takes «ёлочки»: «На потом». A quote
  inside a quote takes “…”, as Apple writes «Один экран “Домой”». A label
  that is only the name has none.
- An ellipsis follows the word with no space, as in Apple's Russian
  ("Очистить историю…", Safari).
- **е, not ё**, as Apple's Russian writes it ("Темное", "сохраненные").
- A dash between clauses is an em dash with spaces: " — ".
- **Apple TV**, masculine, for the device, where English says "the TV" or
  "the Apple TV" ("Apple TV больше не подключен", TVSettings; "на этом
  Apple TV"). It does not decline. A television set is **телевизор**.
- A name or number inserted with a placeholder is not declined: the
  sentence is built so it stands in the nominative or after a noun
  ("сайт %@", "профиль «%@»", "Удалить «%@»?"), as Apple does
  ("Вы действительно хотите удалить «%@»?").
- Plurals have four cases: one (1, 21, 31…), few (2–4, 22–24…), many (5–20,
  25–30…, and 11–14) and other (fractions). Every case keeps the number.
- A count in a string with no plural cases goes after a colon, so the noun
  never has to agree with it: "Правил: %lld", "Строк: {0}", "Введено цифр:
  {0} из 4". The panel's count pairs ("1 bookmark" / "{0} bookmarks") are
  "1 закладка" / "закладки ({0})", and the sentences that take them put the
  count after a colon ("С Apple TV будет удалено, включая Избранное: {0}.").
- A path in Settings follows Apple: the first step declined, the rest as
  named, no quotes ("в Настройках > Основные > Расширения"). A path standing
  alone is "Настройки > Пульт на телефоне".
- A number and a percent sign take a no-break space, as Apple's Russian
  writes it ("%ld %%", TVSettings): "Масштаб %lld %%".
- Site names stay in Latin letters, as the brief says: "Yandex", not
  "Яндекс".

## Apple's controls

| English | Russian | Source |
| --- | --- | --- |
| Siri Remote | пульт Siri Remote | Apple, TVSettings |
| clickpad | сенсорная панель | Apple, TVSettings |
| touch surface | сенсорная поверхность | Apple, TVSettings |
| Select (the clickpad's press) | нажатие; Hold Select: нажмите и удерживайте | ours; Apple names no button for it and its Russian says "нажмите и удерживайте сенсорную поверхность". In the Remote Controls Guide the inputs are nouns: "Нажатие", "Удержание нажатия", "Удержание Play/Pause", "Смахивание или стрелки" |
| Back | «Назад» | Apple |
| Play/Pause | Play/Pause | Apple, TVSettings ("нажмите Play/Pause") |
| TV button | кнопка TV | Apple, TVSettings |
| Home Screen | экран «Домой» | Apple, TVSettings |
| Top Shelf | Верхняя строка | Apple, TVSettings |
| Click Only | Только нажатия | Apple, TVSettings (Clickpad) |
| Click and Touch | Нажатия и касания | Apple, TVSettings |
| Tap to Click | Имитация нажатия касанием | macOS trackpad, from memory: not in the strings the tool reads |
| Control Center | Пункт управления | Apple, TVSystemUIService |
| Settings | Настройки | Apple |
| General | Основные | Apple |
| Appearance | Оформление | Apple, TVSettings |
| About (the app's page) | О приложении; About %@ for a userscript: О скрипте «%@» | Apple, Safari ("О приложении «%@»") |
| Accessibility | Универсальный доступ | Apple, TVSettings |
| Privacy | Конфиденциальность | Apple |
| Advanced | Дополнения | Apple, Safari |
| Dark, Light (Appearance) | Темное, Светлое | Apple, TVSettings |
| Automatic | Авто | Apple, TVSettings |
| On, Off | Вкл., Выкл. | Apple, TVSettings |
| Turn On, Turn Off | Включить, Выключить | Apple |
| Cancel, Done, OK | Отменить, Готово, ОК (Cyrillic) | Apple |
| Allow, Don't Allow | Разрешить, Не разрешать | Apple, Safari and TVSettings |
| Not Now | Не сейчас | Apple |
| Save | Сохранить | Apple, Safari |
| Delete, Remove | Удалить | Apple uses one word for both |
| Reset | Сбросить | Apple, TVSettings |
| Default | По умолчанию | Apple, TVSettings |
| Rename | Переименовать | Apple |
| Sign In | Войти | Apple, TVSettings |
| Password | Пароль | Apple, TVSettings |
| Picture in Picture | «Картинка в картинке» | Apple, PineBoard |
| Keyboard, Dictation | Клавиатура, Диктовка | Apple, TVSettings |
| Remote (any) | пульт | Apple, TVSettings |
| Pair | создать пару, объединить в пару | Apple, TVSettings and Safari |
| Location | Геопозиция | Apple |
| Camera, Microphone | Камера, Микрофон | Apple |
| Library (Apple's media) | Медиатека | Apple, TVSettings; not used for our Library |

## Safari's words

| English | Russian | Source |
| --- | --- | --- |
| Tab, Tabs, New Tab, Close Tab | вкладка, Вкладки, Новая вкладка, Закрыть вкладку | Apple, Safari |
| Close Other Tabs | Закрыть остальные вкладки | Apple, Safari |
| Tab Overview | Обзор вкладок | Apple, Safari |
| Private tab, Private Browsing | частная вкладка, Частный доступ | Apple, Safari |
| Bookmarks, Favorites, History | Закладки, Избранное, История | Apple, Safari |
| Add Bookmark | Добавить в закладки | Apple, Safari |
| Start Page | Начальная страница | Apple, Safari |
| Home Page | Домашняя страница | Apple, Safari |
| Reader, Show Reader, Hide Reader | режим «Для чтения», Показать режим «Для чтения», Скрыть режим «Для чтения» | Apple, Safari |
| Sidebar | Боковое меню | Apple, Safari |
| Toolbar | панель инструментов | Apple, Safari |
| Share | Поделиться | Apple |
| Website Settings | Настройки сайта | Apple, Safari |
| Content Blockers | блокировщики контента | Apple, Safari (sentences); Safari's "Правила блокирования контента" is too long for a row |
| Extensions | Расширения | Apple, Safari |
| Profiles, Profile | Профили, Профиль | Apple, Safari |
| Pop-ups | Всплывающие окна | Apple, Safari |
| Clear History | Очистить историю | Apple, Safari |
| Find on Page | Искать на странице | Apple, Safari |
| Request Desktop Website | Полная версия сайта | ours, after Safari for iOS's menu |
| Hide Distracting Items | Скрыть отвлекающие объекты | Apple, Safari ("Скрытие отвлекающих объектов") |
| Untitled | Без названия | Apple, Safari |
| Recently Closed | Недавно закрытые | Apple, Safari |
| Reload | Перезагрузить | Apple, Safari |
| Downloads | Загрузки | Apple, Safari |
| Copy Link | Скопировать ссылку | Apple, Safari |
| Open in New Tab | Открыть в новой вкладке | Apple, Safari |
| Mark as Read, Mark as Unread | Отметить как прочитанное, Отметить как непрочитанное | Apple, Safari |
| Show All | Показать все | Apple, Safari |
| Search Engine | Поисковая система | Apple, Safari |
| Suggestions | Предложения | Apple, Safari |
| Page Zoom | Масштаб страницы | Apple, Safari |
| Mute, Unmute | Выключить звук, Включить звук | Apple, Safari |
| Search or enter website (address field) | Поиск или имя сайта | Apple, Safari; 284 pt, as wide as the German that fits |
| Reader (alone, a value) | Для чтения | Apple, Safari |
| Private (the badge) | Частный доступ | Apple, Safari |
| Not Secure | Небезопасно | Apple, Safari |
| Cookies | файлы cookie; "cookie" alone only in a tight name ("Баннеры cookie") | Apple, Safari |
| Block All Cookies | Блокировать все файлы cookie | Apple, Safari |
| redirect | переадресация | Apple, Safari |
| tracker | трекер | Apple, Safari |
| Add to Home Screen (iOS) | На экран «Домой» | iOS share sheet, from memory |
| Open as Web App (iOS) | Открыть как веб-приложение | iOS 26, from memory |
| Shortcuts app; Add Shortcut | «Быстрые команды»; «Добавить быструю команду» | Apple, iOS |
| Shortcuts actions in the recipe | «Получить URL-адреса из входных данных», «Кодировать в Base64», «Форматировать дату», «Открыть URL-адреса» | unsure: from memory of the Russian Shortcuts app, not looked up |

## The app's own features

| English | Russian | Note |
| --- | --- | --- |
| Web Browser | Web Browser | the app's name: never translated |
| Pointer Mode | Режим указателя | ours. "Навигация" (2026-12-01) was short only to fit the page menu's row beside its value; the row now puts a value that does not fit under the name (2026-12-02) |
| Smart Focus | Смарт-фокус | ours, after Apple's "смарт-поиск" (Smart Search field) |
| Pointer | Указатель | ours, Apple's word for a pointer on macOS |
| Read Aloud | Читать вслух | ours |
| Read Aloud (the Settings section of the voice) | Чтение вслух | ours; its own key (`settings.readAloud.header`) since 2026-12-02, so it can be the feature's name, not the command |
| Save for Later (the command: Share, the held menus) | Сохранить на потом | ours; since 2026-12-02 the list has its own key (`savedPages.title`), so the command can read as one |
| Save for Later (the list: the sidebar, the start page, its panel) | На потом | ours |
| Saved for Later | Сохранено на потом | ours |
| Dark Pages | Темные страницы | ours |
| Dark (the page menu row, `pageMenu.dark`) | Темные страницы | ours, as Settings' Dark Pages; its own key since 2026-12-02 |
| Dark, Light (Reader themes) | Темная, Светлая | ours; they agree with тема |
| Theme; Light, Sepia, Gray, Dark | Тема; Светлая, Сепия, Серая, Темная | Тема is Apple's; values agree with it |
| Ad Blocking | Блокировка рекламы | ours |
| Block Ads and Trackers | Блокировать рекламу и трекеры | ours |
| Block Ads on This Site (page menu) | Блокировать рекламу здесь | ours; 383 pt, between the German that fits (313) and the cut one (502) |
| Allow Redirects on This Site (page menu) | Разрешить переадресацию здесь | ours; "… на этом сайте" measures 569 pt, where the row holds 500 (the lint's width check, 2026-12-02) |
| block lists | списки фильтров | ours, as uBlock Origin's Russian says |
| My Filters | Мои фильтры | ours, as uBlock Origin's Russian says |
| Userscripts, userscript | Пользовательские скрипты, пользовательский скрипт | ours |
| Add-ons | Надстройки | ours; Apple's "Дополнения" is already Advanced |
| Phone Remote | Пульт на телефоне | ours |
| Library (on the phone) | Библиотека | ours, as Firefox's Russian says; Apple's Медиатека is for media |
| This Site | Этот сайт | ours |
| Native Player | Встроенный плеер | ours |
| Site's Player | Плеер сайта | ours |
| Hide Sticky Bars | Скрыть закрепленные панели | ours |
| Hide an Element | Скрыть элемент | ours |
| Answer Cookie Banners | Отвечать на баннеры cookie | ours |
| Continue Watching | Продолжить просмотр | ours |
| Recently Deleted | Недавно удаленные | Apple, Photos |
| Guest | Гость | ours |
| Diagnostics Log | Журнал диагностики | ours |
| Remote Controls Guide | Справка по пульту | ours |
| Open on TV | Open on TV | the Shortcut's name: not translated |
| Shortcut, Shortcuts | быстрая команда, «Быстрые команды» | Apple, iOS |
| Skip Intro, Skip Recap, Skip Ad, Next Episode | Пропустить заставку, Пропустить пересказ, Пропустить рекламу, Следующая серия | ours |
| Strict Security | Строгая безопасность | ours |
| HTTPS-Only | Только HTTPS | ours |
| Referrer, Origin Only | Referrer, Только источник | ours |
| website, site | сайт | Apple |
| page | страница; web page: веб-страница | Apple |
| Pattern (profile lock) | комбинация | ours; "графический ключ" means Android's 3×3 grid, and this is a run of directions |
| PIN | PIN-код | Apple |
| Who's browsing? | Кто смотрит? | ours, as tvOS profile pickers say it |
| Me (first profile) | Я | ours |
| Request As: Apple TV, Desktop, Mobile | Apple TV, Компьютер, Телефон | ours |
| Pointer or scroll speed: Slow, Normal, Fast, Very Fast | Медленная, Обычная, Быстрая, Очень быстрая | ours; feminine, after скорость |
| Captions, Subtitles | Скрытые субтитры, Субтитры | Apple, TV app |
| Live (stream position) | Прямой эфир; LIVE badge: ЭФИР | ours |
| Engine (WebKit) | движок | ours |
| Engine (search) | поисковая система | Apple, Safari |
| Toolbar (the phone's small button) | Панель | ours; the full "Панель инструментов" does not fit a phone button |
| Library > Diagnostics, log | Диагностика, журнал | ours |
| Back Up, Restore | Создать копию / резервная копия, Восстановить | Apple |
| overlays (Clear Overlays) | наложения ("Убрать наложения") | ours |
| Paired, pair | в паре, создать пару (buttons), объединить в пару (sentences) | Apple |
| Add Bookmark (phone Library sheet) | Добавить закладку | ours; the Share action stays "Добавить в закладки" |
