# Korean glossary

The words the Korean translation uses for the app's features and for
Apple's own controls. A term marked **Apple** is the one Apple uses in Korean
tvOS 27.2 or Safari 27 (looked up with `mise run l10n:terms -- ko "<term>"`,
which reads the strings on the Mac and in the tvOS simulator runtime). A term
marked **ours** has no Apple counterpart and was chosen for the app; keep it
everywhere it appears, in the catalogs, the phone panel and the loader.

## Address and tone

- **하십시오체** (formal polite), as Apple's Korean tvOS and Safari write:
  questions end in "-하겠습니까?" ("이 탭을 닫겠습니까?", Safari;
  "%@을(를) 제거하겠습니까?", TVSettings), instructions in "-하십시오"
  ("TV 버튼을 한 번 누르십시오.", TVSettings), statements in "-합니다" /
  "-했습니다" / "-되었습니다". Never 해요체 (-세요, -해요).
- The user is not named with a pronoun ("당신" never). Where English says
  "your", Korean drops it or says "사용자의" as Apple does only when needed.
- Button, row and menu labels: a noun or a noun + 기 form, no full stop
  ("탭 닫기", "북마크 추가", "방문 기록 지우기…"). Short status lines end
  in "-됨" ("페어링 거부됨", Safari) or a noun.
- A UI name quoted inside a sentence takes Apple's Korean single curly
  quotes: ‘나중에 보기’. A label that is only the name has none.
- **Particles after a placeholder:** phrase the sentence so no particle
  follows `%@`; where one must, use Apple's paired form: 을(를), 이(가),
  은(는), 와(과), (으)로 ("‘%@’을(를) 영구적으로 삭제하겠습니까?", Safari).
  After a number with a counter (개, 개의) no pair is needed.
- An ellipsis follows the word with no space, as in Apple's Korean
  ("방문 기록 지우기…", Safari).
- **Apple TV** for the device, where English says "the TV" or "the Apple
  TV". Written with a plain space, as in the English source. A television
  set is **TV** (Apple: "TV 스피커").
- Numbers take a counter: "탭 %lld개", "페이지 %lld개", "규칙 %lld개".
  Korean has only the plural case "other".
- Spacing follows Apple: 웹사이트 (one word), 웹 페이지 (two), 방문 기록,
  개인정보 보호, 확장 프로그램, 재생/일시 정지.

## Apple's controls

| English | Korean | Source |
| --- | --- | --- |
| Siri Remote | Siri Remote | Apple, TVSettings (kept in Latin letters) |
| remote | 리모컨 | Apple, TVSettings |
| clickpad | 클릭패드 | Apple, TVSettings |
| touch surface | 터치 표면 | Apple, TVSettings |
| Select (the clickpad's press) | ‘선택’ | ours; Apple names no button for it |
| Back | 뒤로 | Apple |
| Play/Pause | 재생/일시 정지 | Apple, TVSettings |
| TV button | TV 버튼 | Apple, TVSettings |
| Home Screen | 홈 화면 | Apple, TVSettings |
| Top Shelf | 상단 | Apple, TVSettings ("홈 화면의 상단을 사용자화합니다") |
| Click Only | 클릭 전용 | Apple, TVSettings |
| Tap to Click | 탭하여 클릭하기 | Apple, macOS trackpad |
| Settings | 설정 | Apple |
| General | 일반 | Apple |
| Appearance (the app's Settings page) | 모양 | Apple, Safari |
| the Apple TV's Appearance (Light, Dark) | 화면 모드 | Apple, TVSettings |
| About | 정보 | Apple, TVSettings |
| Accessibility | 손쉬운 사용 | Apple, TVSettings |
| Privacy | 개인정보 보호 | Apple |
| Advanced | 고급 | Apple, Safari |
| Dark, Light | 다크, 라이트 | Apple, TVSettings |
| Automatic | 자동 | Apple, TVSettings |
| On, Off | 켬, 끔 | Apple, TVSettings |
| Turn On, Turn Off | 켜기, 끄기 | Apple, Safari and TVSettings |
| Cancel, Done, OK | 취소, 완료, 확인 | Apple |
| Allow, Don't Allow | 허용, 허용 안 함 | Apple, Safari |
| Not Now | 지금 안 함 | Apple, TVSettings |
| Save | 저장 | Apple, Safari |
| Delete, Remove | 삭제, 제거 | Apple |
| Reset | 재설정 | Apple, TVSettings |
| Default | 기본 | Apple, TVSettings |
| Rename | 이름 변경 | Apple |
| Sign In | 로그인 | Apple |
| Password | 암호 | Apple, TVSettings |
| Picture in Picture | 화면 속 화면 | Apple, PineBoard |
| Keyboard, Dictation | 키보드, 받아쓰기 | Apple, TVSettings |
| Continue | 계속 | Apple |
| Never, Always, Ask | 안 함, 항상, 묻기 | Apple |
| Unknown, None, Other | 알 수 없음, 없음, 기타 | Apple |
| Volume, Mute | 음량, 소리 끔 | Apple |
| Pair, paired | 페어링, 페어링됨 | Apple, TVSettings |
| Shortcut, Shortcuts | 단축어 | Apple, iOS |
| Library (on the phone) | 보관함 | Apple, TVSettings |
| Continue Watching | 계속 보기 | Apple, TVSettings |
| Recently Deleted | 최근 삭제된 항목 | Apple, Passwords |
| Back Up, Backup, Restore | 백업, 백업, 복원 | Apple |
| Import, Export | 가져오기, 내보내기 | Apple, Safari |
| Learn More | 더 알아보기 | Apple |
| Forget (a phone) | 지우기 | Apple, TVSettings ("이 기기 지우기", "네트워크 지우기") |
| Press and hold | 길게 누르기 | Apple, TVSettings |
| swipe | 쓸어넘기기 | Apple |
| Menu (the older remote's button) | Menu 버튼 | Apple, TVSettings keeps "Menu" in Latin letters |
| Control Center | 제어 센터 | Apple |
| Premium, Enhanced (a voice's quality) | 프리미엄, 향상됨 | ours, as iOS's voice list reads; unsure, not in the strings searched |
| Hover (pages see the pointer as a mouse) | 호버 | ours, the web's word; Apple's tvOS "Hover Text" is 텍스트 표시, a different feature |
| Frequently Visited | 자주 방문한 웹사이트 | Apple, Safari |
| Mark as Read, Mark as Unread | 읽음으로 표시, 읽지 않음으로 표시 | Apple, Safari |
| Full Screen | 전체 화면 | Apple, PineBoard |
| Show All | 모두 보기 | Apple |
| dialog | 대화상자 | Apple |
| window | 윈도우 | Apple, Safari ("새로운 개인정보 보호 윈도우") |
| Today, Yesterday, Older | 오늘, 어제, 이전 | Apple, Safari's history |

## Safari's words

| English | Korean | Source |
| --- | --- | --- |
| Tab, Tabs, New Tab, Close Tab | 탭, 탭, 새로운 탭, 탭 닫기 | Apple, Safari |
| Private tab, Private Browsing | 개인정보 보호 탭, 개인정보 보호 브라우징 | Apple, Safari ("새로운 개인정보 보호 윈도우") |
| Bookmarks, Favorites, History | 북마크, 즐겨찾기, 방문 기록 | Apple, Safari |
| Start Page | 시작 페이지 | Apple, Safari |
| Home Page | 홈페이지 | Apple, Safari |
| Reader, Show Reader, Hide Reader | 읽기 도구, 읽기 도구 보기, 읽기 도구 가리기 | Apple, Safari |
| Sidebar | 사이드바 | Apple, Safari |
| Toolbar | 도구 막대 | Apple, macOS |
| Tab Bar | 탭 막대 | Apple, Safari |
| Share | 공유 | Apple |
| Website Settings | 웹사이트 설정 | Apple, Safari |
| Content Blockers | 콘텐츠 차단기 | Apple, Safari |
| Extensions | 확장 프로그램 | Apple, Safari |
| Profiles, Profile | 프로필 | Apple, Safari |
| Pop-ups | 팝업 | ours, after Safari's "팝업 윈도우" |
| Clear History | 방문 기록 지우기 | Apple, Safari |
| Find on Page | 페이지에서 찾기 | Apple, Safari for iOS (not in the Mac's strings) |
| Request Desktop Website | 데스크탑 웹사이트 요청 | Apple, Safari for iOS (not in the Mac's strings) |
| Hide Distracting Items | 방해 요소 가리기 | Apple, Safari |
| Untitled | 무제 | Apple, Safari |
| Recently Closed | 최근에 닫은 항목 | Apple, Safari |
| Reload | 다시 로드 | Apple, Safari |
| Stop | 중단 | Apple, Safari |
| Address | 주소 | Apple, Safari |
| Search Engine | 검색 엔진 | Apple, Safari |
| Suggestions | 제안 | Apple, Safari |
| Not Secure | 보안 안 됨 | Apple, Safari |
| Privacy Report | 개인정보 보호 리포트 | Apple, Safari |
| trackers | 추적기 | Apple, Safari's privacy report |
| Cookies | 쿠키 | Apple |
| Downloads | 다운로드 | Apple |
| Certificate | 인증서 | Apple |
| Copy, Copy Link | 복사하기, 링크 복사하기 | Apple, Safari |
| Font | 서체 | Apple, Safari ("최소 서체 크기") |
| Auto-Play | 자동 재생 | Apple, Safari |
| website, site | 웹사이트, 사이트 | Apple |
| page; web page | 페이지; 웹 페이지 | Apple |

## The app's own features

| English | Korean | Note |
| --- | --- | --- |
| Web Browser | Web Browser | the app's name: never translated |
| Smart Focus | 스마트 포커스 | ours; Apple keeps "스마트" in names (스마트 스택) |
| Pointer, Pointer Mode | 포인터, 포인터 모드 | ours, after Apple's "포인터 제어" |
| Read Aloud | 소리 내어 읽기 | ours |
| Read Aloud (the Settings section of the voice) | 소리 내어 읽기 | ours; its own key (`settings.readAloud.header`) since 2026-12-02, so it can be the feature's name, not the command |
| Save for Later (the command: Share, the held menus) | 나중에 보기에 추가 | ours; since 2026-12-02 the list has its own key (`savedPages.title`), so the command can read as one |
| Save for Later (the list: the sidebar, the start page, its panel) | 나중에 보기 | ours |
| Saved for Later | 나중에 보기에 저장됨 | ours |
| Dark Pages | 다크 페이지 | ours, after Apple's "다크" |
| Ad Blocking | 광고 차단 | ours |
| Block Ads and Trackers | 광고 및 추적기 차단 | ours |
| Block Ads on This Site (page menu) | 이 사이트에서 광고 차단 | ours; 270 pt, well inside the row's 400 (2026-12-02). "이 사이트 광고 차단" (2026-12-01) was shorter than it needed to be |
| Search or enter website (address field) | 검색 또는 웹사이트 | ours; Safari's "검색 또는 웹사이트 이름 입력" is about 32 Latin letters wide, the field shows about 24 |
| block lists | 필터 목록 | ours, as uBlock Origin's Korean says |
| My Filters | 내 필터 | ours |
| Userscripts | 사용자 스크립트 | ours |
| Add-ons | 부가 기능 | ours, as Firefox's Korean says |
| Phone Remote | 휴대폰 리모컨 | ours |
| phone | 휴대폰 | ours; Apple names the iPhone, the app's phone may be any phone |
| This Site | 이 사이트 | ours |
| Native Player | 내장 플레이어 | ours |
| Site's Player | 사이트 플레이어 | ours |
| Hide Sticky Bars | 고정 막대 가리기 | ours, after Apple's "막대" for bars |
| Hide an Element | 요소 가리기 | ours |
| Answer Cookie Banners | 쿠키 배너 응답 | ours |
| Guest | 게스트 | ours, after macOS's guest user |
| Diagnostics Log | 진단 로그 | ours |
| Remote Controls Guide | 리모컨 사용법 | ours |
| Open on TV | Open on TV | the Shortcut's name: not translated |
| Skip Intro, Skip Recap, Skip Ad, Next Episode | 인트로 건너뛰기, 요약 건너뛰기, 광고 건너뛰기, 다음 에피소드 | ours |
| Strict Security | 엄격한 보안 | ours |
| HTTPS-Only | HTTPS 전용 | ours |
| Referrer, Origin Only | 리퍼러, 출처만 | ours |
| Built In (engine, list) | 기본 제공 | ours, after Apple's "기본 제공 앱" |
| redirect | 리디렉션 | ours |
| overlay | 오버레이 | ours |
| Request As, Request Websites As | 요청 형식, 웹사이트 요청 형식 | ours |
| Desktop, Mobile (requested site) | 데스크탑, 모바일 | ours, after Safari for iOS's "데스크탑 웹사이트" |
| Per Site, All Sites | 사이트별, 모든 사이트 | ours |
| Keep Playing, Pause the Media | 계속 재생, 미디어 일시 정지 | ours |
| Open the Native Player, Play in the Page | 내장 플레이어 열기, 페이지에서 재생 | ours |
| Safe Area | 안전 영역 | ours |
| Page Margins, Page Zoom | 페이지 여백, 페이지 확대/축소 | ours, after Safari's "확대/축소" |
| Tab History | 탭 방문 기록 | ours |
| Best Available (voice) | 최상의 음성 | ours |
| Live (a stream) | 실시간 | Apple, TVSystemUIService |
| Earlier, Later (subtitle delay) | 앞당기기, 늦추기 | ours |
| Captions | 캡션 | ours |
| Accent color names | 클래식, 크림슨, 에메랄드, 골드, 라벤더, 네뷸라, 오션, 로즈 | ours, transliterated as Apple names product colors (골드, 미드나이트) |
| Reader themes | 회색, 세피아 … | ours |
| Lock After | 자동 잠금 | ours, after Apple's Auto-Lock; its choices 5분, 30분, 4시간, 안 함 |
| Ask at Launch | 실행 시 묻기 | ours |
| Picture (a profile's symbol and colour) | 이미지 | ours; not 사진, it is no photo |
| Symbol, Color | 기호, 색상 | ours |
| Me (the first profile) | 나 | ours |
| Who's browsing? (profile picker) | 누가 사용 중입니까? | ours |
| PIN, pattern | PIN, 패턴 | ours |
| Merge, Replace (restore) | 병합, 대치 | 대치 is Apple's Replace (Safari, TVNowPlayingService); 병합 ours |
| Unhide | 가리기 해제 | ours, the undo of Apple's 가리기 |
| log (Diagnostics) | 로그 | ours |
| Pair a Phone, Paired Phones | 휴대폰 페어링, 페어링된 휴대폰 | ours, after Apple's 페어링 |
| Send to Phone, Sent to This Phone | 휴대폰으로 보내기, 이 휴대폰으로 보낸 항목 | ours |
| install sheet | 설치 시트 | ours |
| setup text (Open on TV) | 설정 텍스트 | ours |

## The phone (iOS) words the panel names

| English | Korean | Source |
| --- | --- | --- |
| Add to Home Screen | 홈 화면에 추가 | Apple, iOS |
| Open as Web App | 웹 앱으로 열기 | Apple, iOS 26 Safari; unsure, not in the Mac's strings |
| Copy (the pasteboard) | 복사하기 | Apple, Safari |
| Shortcuts app, Add Shortcut | 단축어 앱, 단축어 추가 | Apple, iOS |
| Share Sheet | 공유 시트 | Apple, macOS Shortcuts |
| Get URLs from Input | 입력에서 URL 가져오기 | Apple, macOS Shortcuts |
| Base64 Encode | Base64 인코딩 | Apple, macOS Shortcuts |
| Format Date | 날짜 포맷 지정 | Apple, macOS Shortcuts |
| Open URLs | URL 열기 | Apple, macOS Shortcuts |
| line breaks | 줄바꿈 | Apple, macOS Shortcuts |
| touch and hold | 길게 터치 | Apple, iOS |

## Sentences Apple writes the same way

- "This can't be undone." → "이 동작은 취소할 수 없습니다." (Safari)
- "Are you sure you want to …?" → "…하겠습니까?" (Safari, TVSettings)
- "Press … to …" → "…하려면 …을(를) 누르십시오." (TVSettings)
- A notice from the TV without a full stop ends in a noun or "-됨"
  ("Apple TV에 연결됨", "해당 탭이 없음"); one with a full stop is a
  sentence ("…했습니다.").
- "the TV" in the panel and the loader is **Apple TV**; "a TV" meaning any
  television set stays **TV** ("TV에서 잘릴 수 있는 가장자리").
- Counted things put the noun first and the number with its counter last:
  "북마크 {0}개", "휴대폰 %lld대" (대 for devices), "방문 %lld회".
  After such a count the particle is always the vowel form ("{0}가",
  "{0}를"), because every count ends in 개.
