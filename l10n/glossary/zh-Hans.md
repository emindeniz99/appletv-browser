# Simplified Chinese glossary

The words the Simplified Chinese (`zh-Hans`) translation uses for the app's
features and for Apple's own controls. A term marked **Apple** is the one
Apple uses in Simplified Chinese tvOS 27.2 or Safari 27 (looked up with
`mise run l10n:terms -- zh-Hans "<term>"`, which reads the strings on the
Mac and in the tvOS simulator runtime; Apple's folder for the language is
`zh_CN`). A term from an iOS or macOS app the lookup cannot read is marked
"not checked": it is Apple's word as far as known, unconfirmed by the tool.
A term marked **ours** has no Apple counterpart and was chosen for the app;
keep it everywhere it appears, in the catalogs, the phone panel and the
loader.

## Address and tone

- **你**, never 您. Apple's Simplified Chinese tvOS and Safari say 你
  ("你确定要移除%@吗？", TVSettings; "你可以稍后在“设置”中更改此选择",
  PineBoard). A yes/no question often leaves the pronoun out, as Safari
  does: "确定要关闭这些标签页吗？".
- Instructions are plain imperatives ("选择", "按下", "轻点", "输入");
  请 only where a sentence asks the reader to do something before
  something else can happen, as Apple does ("请再次按下电视按钮").
- Button and row labels: verb + object or a noun, no full stop
  ("关闭标签页", "添加书签").
- Sentences end in a full-width full stop 。 A label that is a fragment
  (a row, a value, a button) has none.

## Punctuation and spacing

Apple's Simplified Chinese convention, checked against Safari and tvOS:

- **No space between Chinese and Latin text or numbers**: "%d个标签页",
  "此Safari浏览器窗口", "按住Menu（菜单）按钮". Latin phrases keep their
  own spaces ("uBlock Origin", "Open on TV", "Web Browser").
- **Apple TV** is written with a no-break space (U+00A0) between "Apple"
  and "TV", as tvOS does ("这台Apple TV", TVSettings, PineBoard,
  CompanionViewService), so a line never breaks inside the name. This
  holds in the catalogs, the phone panel and the loader; Siri phrases
  (AppShortcuts) keep a plain space. A search for the name in these
  strings has to allow for it.
- The one space kept between Chinese and Latin text is syntax: the
  search keyword example "“yt 猫”", where the space separates the keyword
  from the words.
- Full-width punctuation in Chinese text: ，。：；？！（） and the
  enumeration comma 、 for a list of words ("书签、历史记录和设置").
  Half-width inside code, addresses, file names and numbers ("TLS 1.2",
  "5 MB", "%lld%%", "||ads.example^").
- A UI name quoted inside a sentence takes Chinese curly quotes:
  “稍后再看”. A path through Settings quotes each step and joins them with
  ">" and no spaces, as Safari does: “设置”>“通用”>“扩展”. A label that
  is only the name has no quotes. A name the user gave (a profile, a
  list) is quoted in a question: "要删除“%@”吗？" (Safari:
  "确定要永久删除“%@”吗？").
- **Ellipsis**: one "…" (U+2026) straight after the text, no space, as
  Apple's "清除历史记录…" (Safari) and "正在加载…" (tvOS).
- A value in parentheses uses full-width parentheses: "默认（点按后）".
- The em dash in "%@ — Not Secure" style labels stays as " — ", and the
  middle dot " · " in the phone panel's status lines stays with its
  spaces: both separate a name from a state, not running prose.
- A question in an alert title starts with 要…吗？ as Apple's tvOS does
  ("要关闭所有标签页吗？").

## Units and counting

Chinese has no plural forms: every plural string has only the `other`
case. Numbers take a measure word with no space: "%lld个标签页",
"%lld个网站", "%lld个页面", "%lld条规则", "%lld分钟", "%@秒", "30天".

## Apple's controls

| English | Chinese | Source |
| --- | --- | --- |
| Siri Remote | Siri Remote | Apple, TVSettings ("通过Siri Remote提出的请求") |
| remote (any) | 遥控器 | Apple, TVSettings |
| clickpad | 点按板 | Apple, TVSettings |
| touch surface | 触控表面 | Apple, TVSettings |
| press, press and hold | 按下, 按住 | Apple, TVSettings |
| tap, swipe | 轻点, 轻扫 | Apple, TVSettings |
| Select (the clickpad's press), Hold Select | 按下点按板, 按住点按板 | ours; Apple names no button for it, so the text says what the thumb does. The phone panel's on-screen Select button is 选择 |
| Back | 返回 | Apple, Siri |
| Play/Pause | 播放/暂停 | ours, after the TV app's player |
| TV button | 电视按钮 | Apple, TVSettings |
| Home Screen | 主屏幕 | Apple, TVSettings |
| Top Shelf | 推荐项目 | Apple, TVSettings |
| Click Only | 仅点按 | Apple, TVSettings |
| Tap to Click | 轻点来点按 | Apple, macOS trackpad, not checked |
| Settings | 设置 | Apple |
| General | 通用 | Apple |
| Appearance | 外观 | Apple, TVSettings |
| About | 关于 | Apple, TVSettings |
| Accessibility | 无障碍 | Apple, TVSettings |
| Privacy | 隐私 | Apple |
| Advanced | 高级 | Apple, Safari |
| Dark, Light | 深色, 浅色 | Apple, TVSettings |
| Automatic | 自动 | Apple, TVSettings |
| On, Off (a value) | 打开, 关闭 | Apple, TVSettings |
| Turn On, Turn Off | 打开, 关闭 | Apple, Safari and TVSettings |
| Cancel, Done, OK | 取消, 完成, 好 | Apple |
| Allow, Don't Allow | 允许, 不允许 | Apple, Safari |
| Not Now | 以后 | Apple |
| Save | 保存 | Apple, Safari |
| Delete, Remove | 删除, 移除 | Apple |
| Reset (a setting) | 还原 | Apple, TVSettings |
| Default | 默认 | Apple |
| Rename | 重新命名 | Apple |
| Edit | 编辑 | Apple |
| Copy | 拷贝 | Apple, Safari |
| Sign In, Sign Out | 登录, 退出登录 | Apple |
| Password | 密码 | Apple, TVSettings |
| Picture in Picture | 画中画 | Apple, PineBoard |
| Keyboard, Dictation | 键盘, 听写 | Apple, TVSettings |
| Control Center | 控制中心 | Apple, tvOS |
| Profiles, Profile | 个人资料 | Apple, TVSettings ("个人资料和账户", "移除个人资料"); Safari's 用户场景 is a different feature |
| Full screen | 全屏幕 | Apple, PineBoard |
| Mute, Unmute | 静音, 取消静音 | Apple, Safari |
| Auto-Play | 自动播放 | Apple, Safari |
| Loading… | 正在加载… | Apple, tvOS |
| Never, Always, Ask | 永不, 始终, 询问 | Apple |
| Learn More | 进一步了解 | Apple |

## Safari's words

| English | Chinese | Source |
| --- | --- | --- |
| Tab, Tabs | 标签页 | Apple, Safari |
| New Tab, Close Tab | 新建标签页, 关闭标签页 | Apple, Safari |
| Private Browsing, private | 无痕浏览 | Apple, Safari |
| Private tab | 无痕浏览标签页 | Apple, after Safari's "无痕浏览标签页组" |
| Bookmarks, Favorites, History | 书签, 个人收藏, 历史记录 | Apple, Safari |
| Add Bookmark, Add to Favorites | 添加书签, 添加到个人收藏 | Apple, Safari |
| Start Page | 起始页 | Apple, Safari |
| Home Page | 主页 | Apple, Safari |
| Reader, Show Reader, Hide Reader | 阅读器, 显示阅读器, 隐藏阅读器 | Apple, Safari |
| Sidebar | 边栏 | Apple, Safari |
| Toolbar | 工具栏 | Apple, macOS |
| Share | 共享 | Apple |
| Tab Overview | 标签页概览 | Apple, Safari |
| Recently Closed | 最近关闭 | Apple, Safari |
| Website Settings | 网站设置 | Apple, Safari |
| Content Blockers | 内容拦截器 | Apple, Safari |
| Extensions | 扩展 | Apple, Safari |
| Pop-ups | 弹出式窗口 | Apple, Safari |
| Trackers | 追踪器 | Apple, Safari |
| Clear History… | 清除历史记录… | Apple, Safari |
| Find on Page | 在页面上查找 | Apple, Safari for iOS, not checked |
| Request Desktop Website | 请求桌面网站 | Apple, Safari for iOS, not checked |
| Hide Distracting Items | 隐藏干扰项目 | Apple, Safari |
| Untitled | 未命名 | Apple, Safari |
| Not Secure | 不安全 | Apple, Safari |
| Reload, Reload Page | 重新加载, 重新加载页面 | Apple, Safari |
| Search, Search Engine | 搜索, 搜索引擎 | Apple, Safari |
| Search or enter website (address field) | 搜索或输入网站名称 | Apple, Safari's "Search or enter website name"; 9 characters, about 18 Latin letters wide, under the field's 24 |
| Suggestions | 建议 | Apple, Safari |
| Mark as Read, Mark as Unread | 标记为已读, 标记为未读 | Apple, Safari |
| Show All | 全部显示 | Apple |
| Minimum Font Size | 最小字体大小 | Apple, Safari |
| Page Zoom | 页面缩放 | Apple, Safari |
| Import, Export | 导入, 导出 | Apple, Safari |
| Cookie | Cookie | Apple, Safari |
| website, site | 网站 | Apple |
| page; web page | 页面; 网页 | Apple |

## The app's own features

| English | Chinese | Note |
| --- | --- | --- |
| Web Browser | Web Browser | the app's name: never translated |
| Apple TV, the TV | Apple TV (no-break space) | "the TV" in the panel and the loader is the Apple TV; a television set is 电视 (Apple: "检查电视是否响应") |
| phone | 手机 | ours |
| Smart Focus | 智能聚焦 | ours; the page menu's row "指针模式" with "智能聚焦" is 8 characters, about 16 Latin letters wide, where English takes 23 |
| Use Smart Focus, Use Pointer, Use Click Only (link menu) | 切换到智能聚焦, 切换到指针, 切换到仅点按 | ours |
| Block Ads on This Site (page menu) | 拦截此网站的广告 | ours; 8 characters, about 16 Latin letters wide, where English takes 22 |
| Pointer, Pointer Mode | 指针, 指针模式 | ours |
| Read Aloud | 朗读 | ours, after Apple's 朗读屏幕 (Speak Screen) |
| Read Aloud (the Settings section of the voice) | 朗读 | ours; its own key (`settings.readAloud.header`) since 2026-12-02, so it can be the feature's name, not the command |
| Save for Later (the command: Share, the held menus) | 添加到稍后再看 | ours; since 2026-12-02 the list has its own key (`savedPages.title`), so the command can read as one |
| Save for Later (the list: the sidebar, the start page, its panel) | 稍后再看 | ours |
| Dark Pages | 深色页面 | ours |
| Ad Blocking | 广告拦截 | ours, after Apple's 内容拦截器 |
| Block Ads and Trackers | 拦截广告和追踪器 | ours |
| block lists | 过滤列表 | ours, after uBlock Origin's Chinese 过滤规则列表 |
| Userscripts | 用户脚本 | ours, the word Chinese users of Tampermonkey know |
| Add-ons | 附加组件 | ours, as Firefox's Chinese says |
| Phone Remote | 手机遥控器 | ours |
| Pair, paired | 配对, 已配对 | Apple's word for Bluetooth pairing |
| This Site | 此网站 | ours, after Safari's 此网站 |
| Guest | 访客 | ours |
| Library (on the phone) | 资料库 | Apple, TVSettings |
| Recently Deleted | 最近删除 | Apple, Photos, not checked |
| Continue Watching | 继续观看 | ours, after the TV app |
| Diagnostics Log | 诊断日志 | ours |
| Open on TV | Open on TV | the Shortcut's name: not translated |
| Shortcut, Shortcuts | 快捷指令 | Apple, iOS, not checked |
| HTTPS-Only | 仅HTTPS | ours |
| subdomain | 子域名 | ours |
| block (ads, trackers, a list's rules) | 拦截 | ours, after Apple's 内容拦截器 |
| Block (pop-ups, autoplay, cookies, redirects) | 阻止 | Apple, Safari ("阻止弹出式窗口", "阻止所有Cookie") |
| My Filters | 我的过滤规则 | ours, as uBlock Origin's Chinese says |
| Annoyances (block list kind) | 干扰内容 | ours, after Safari's 隐藏干扰项目 |
| Reset This Site | 还原此网站设置 | ours; Apple's Reset is 还原, and "还原此网站" alone reads as restoring the site |
| Answer Cookie Banners | 回应Cookie横幅 | ours |
| Referrer, Origin Only | 引荐来源, 仅域名 | ours; 引荐来源 as Firefox's Chinese says |
| Strict Security | 严格安全 | ours |
| tracking parameters | 追踪参数 | ours, after Apple's 追踪器 |
| text field; field | 文本栏; 输入栏 | Apple, Safari ("文本栏和弹出式菜单"); 输入栏 ours |
| QR code, the code (to scan) | 二维码 | ours, the everyday word |
| Arrow Buttons | 方向键 | ours |
| Captions | 字幕 | ours |
| Hide Sticky Bars | 隐藏悬浮栏 | ours |
| Hide an Element | 隐藏元素 | ours |
| overlay | 覆盖层 | ours |
| Native Player | 内置播放器 | ours |
| Site's Player | 网站播放器 | ours |
| Keep Playing, Pause the Media | 继续播放, 暂停媒体 | ours |
| Request As, Desktop, Mobile | 请求版本, 桌面版, 移动版 | ours, after Safari for iOS's 请求桌面网站 |
| Remote Controls Guide | 遥控器使用指南 | ours |
| Forget (a phone) | 忽略 | Apple, TVSettings ("忽略此遥控器", "忽略此设备") |
| Copy (a profile, data) | 拷贝 | Apple's word for copy everywhere |
| pattern (match pattern) | 匹配模式 | ours |
| keyword (search engine) | 关键词 | ours |
| Global Privacy Control | 全球隐私控制 | ours |
| run among the page's scripts; own space | 与页面脚本在同一环境中运行; 独立环境 | ours |
| Subtitle delay: Earlier, Later | 提前, 推迟 | ours |
| Voice quality: Enhanced, Premium | 增强音质, 高音质 | ours, unsure: not in the Mac's or tvOS's strings |
| VoiceOver | 旁白 | Apple, TVSettings |
| Frequently Visited | 经常访问的网站 | Apple, Safari |
| Privacy & Security | 隐私与安全性 | Apple |
| Last Session (On Launch) | 上次会话 | ours |
| Top Shelf choices: Carousel, Rows | 轮播, 多行 | ours |
| Bolder Text | 加粗文本 | ours (Apple's Bold Text is 粗体文本) |
| Accent Color | 强调色 | Apple, iOS and macOS, not checked |
| Private %lld (All Tabs' switch) | 无痕浏览（%lld） | ours |
| web address | 网址 | ours; an address in general is 地址 (Apple, Safari) |
| build (of the app) | 构建版本 | ours |
| install sheet | 安装界面 | ours |
| PIN, pattern | PIN码, 图案 | ours |
| Lock After | 自动锁定 | ours, after iOS's Auto-Lock (自动锁定, not checked) |
| Ask at Launch | 启动时询问 | ours |
| Who's browsing? | 谁在浏览？ | ours |
| Back Up, Restore | 备份, 恢复 | Apple, TVSettings and PineBoard |
| Merge, Replace (restore modes) | 合并, 替换 | ours |
| pairing code (the 7 characters) | 配对码 | ours; the code to scan is 二维码 |
| Menu (the old remote's button) | Menu键 | after Apple's "Menu（菜单）按钮" |
| Send to Phone, Sent to This Phone | 发送到手机, 已发送到此手机 | ours |
| Unexpected Ends | 意外终止 | ours |
| Shortcuts app actions | 共享表单, 从输入中获取URL, Base64编码, 格式化日期, 打开URL | iOS Shortcuts, unsure: not in the Mac's or tvOS's strings |
| Open as Web App (iOS 26 Add to Home Screen) | 作为网页App打开 | unsure: iOS's own label was not available to check |
| Add to Home Screen | 添加到主屏幕 | Apple, iOS, not checked |
