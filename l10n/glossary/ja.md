# Japanese glossary

The words the Japanese translation uses for the app's features and for
Apple's own controls. A term marked **Apple** is the one Apple uses in
Japanese tvOS 27.2 or Safari 27 (looked up with `mise run l10n:terms -- ja
"<term>"`, which reads the strings on the Mac and in the tvOS simulator
runtime). A term marked **ours** has no Apple counterpart and was chosen for
the app; keep it everywhere it appears, in the catalogs, the phone panel and
the loader.

## Address and tone

- **です・ます** (polite form) in every sentence, as Apple's tvOS and Safari
  write it. No 尊敬語 or 謙譲語 beyond Apple's own set phrase "お使いの":
  Apple says "確認してください", not "ご確認ください".
- Instructions end in **〜してください** ("別のリモコンで“%@”ボタンを押して
  ください。", TVSettings). A description of a setting ends in **〜します。**
  or **〜できます。** ("リモコンを使用してテレビを制御します。", TVSettings).
- A question asked before an action: **〜しますか?** ("%@を削除しますか?");
  "Are you sure" is **〜してもよろしいですか?** ("このタブを閉じてもよろしい
  ですか?", Safari; "%@を削除してもよろしいですか?", TVSettings).
- Button and row labels: a noun or a verb's plain form, no full stop
  ("タブを閉じる", "ブックマークに追加", "削除", "オンにする").
- A status after an action: **〜しました** ("履歴を消去しました").
- "Your" is left out, or **お使いの** for a device ("お使いのApple TV",
  TVSettings). "You" (あなた) is left out.
- **Apple TV** for the device, where English says "the TV" or "the Apple
  TV" (the panel and the loader included). A television set is **テレビ**
  (Apple).

## Punctuation and spacing

Apple's Japanese strings, counted in the strings `l10n:terms` reads (5,584
pairs): “” 978 times and 「」 never; `?` 227 times and `？` once; `（）` 106
times and `()` 8; `:` 172 times and `：` never; `＞` in menu paths.

- Full-width **、。** and **（）**: "デフォルト（オン）". A value in parentheses
  keeps the word it has as a choice.
- **Half-width `?` and `!`**, as Apple writes them. A sentence after `?`
  follows a half-width space ("終了してもよろしいですか? 進行中の…", Safari).
- **Half-width `:`** in a label and its value ("キーワード: %@").
- A UI name quoted inside a sentence takes **“”** ("“設定”で…"). A label that
  is only the name has none.
- A menu path: **“設定”＞“一般”＞“機能拡張”**, each name quoted, full-width
  `＞`, no spaces (TVSettings).
- The ellipsis follows the word with **no space**: "履歴を消去…" (Safari).
- **No space** between Japanese and Latin letters or digits: "このApple TV
  で", "iCloud写真", "過去30日間", "5MB" (TVSettings, Safari). A URL or an
  example host keeps a space after it before Japanese
  ("support.apple.com/appletv/home-theater にアクセス", TVSettings), and a
  placeholder that stands for one (`%@` as a host) does too only where the
  text would otherwise run into it.
- Numbers with units: "10秒", "30分", "4時間", "%lld%%".

## Katakana loanwords

Apple keeps the older JIS style without the final long vowel for most
technical words: ユーザ, サーバ, フォルダ, フィルタ, コンピュータ, ブラウザ,
ライブラリ, カテゴリ, ヘッダ, マネージャ, コントローラ, アクセサリ, ポインタ.
Newer words keep it: トラッカー, プレーヤー, メモリ (Safari) or メモリー
(Photos), バナー, エラー. Follow the list below; a word not in it follows
the nearest one here.

## Apple's controls

| English | Japanese | Source |
| --- | --- | --- |
| Siri Remote | Siri Remote | Apple, TVSettings |
| remote (any) | リモコン | Apple, TVSettings |
| clickpad | クリックパッド | Apple, TVSettings |
| touch surface | タッチサーフェス | Apple, TVSettings |
| Select (the clickpad's press) | “選択” | ours; Apple names no button for it, and quotes button names in prose |
| Back | 戻る | Apple |
| Play/Pause | 再生/一時停止 | Apple, TVSettings |
| TV button | TVボタン | Apple, TVSettings |
| press, hold | 押す, 長押し | Apple, TVSettings ("%@を長押しします") |
| Home Screen | ホーム画面 | Apple, TVSettings |
| Top Shelf | トップシェルフ | Apple, TVSettings |
| Click Only | クリックのみ | Apple, TVSettings |
| Tap to Click | タップでクリック | Apple, macOS trackpad |
| Settings | 設定 | Apple |
| General | 一般 | Apple |
| Appearance | 外観モード | Apple, TVSettings |
| About | 情報 | Apple, TVSettings |
| Accessibility | アクセシビリティ | Apple, TVSettings |
| Privacy, Privacy & Security | プライバシー, プライバシーとセキュリティ | Apple |
| Advanced | 詳細 | Apple, Safari |
| Dark, Light | ダーク, ライト | Apple, TVSettings |
| Automatic | 自動 | Apple, TVSettings |
| On, Off | オン, オフ | Apple |
| Turn On, Turn Off | オンにする, オフにする | Apple |
| Cancel, Done, OK | キャンセル, 完了, OK | Apple |
| Allow, Don't Allow, Deny | 許可, 許可しない, 拒否 | Apple |
| Not Now, Later | 今はしない, あとで | Apple |
| Continue | 続ける | Apple |
| Save | 保存 | Apple, Safari |
| Delete, Remove | 削除, 削除 | Apple (Apple uses 削除 for both) |
| Clear | 消去 | Apple, Safari |
| Reset | リセット | Apple, TVSettings |
| Default | デフォルト | Apple |
| Rename | 名称変更 | Apple |
| Edit | 編集 | Apple |
| Sign In | サインイン | Apple |
| Password | パスワード | Apple, TVSettings |
| Picture in Picture | ピクチャインピクチャ | Apple, PineBoard |
| Keyboard, Dictation | キーボード, 音声入力 | Apple, TVSettings |
| Backup, Restore | バックアップ, 復元 | Apple, TVSettings, PineBoard |
| Update | アップデート | Apple |
| Export, Import | 書き出す, 読み込む | Apple, Safari |
| Name and Picture | 名前と画像 | Apple, TVSettings ("名前と画像の変更") |
| Video, Audio | ビデオ, オーディオ | Apple, TVSettings |
| Connected, Connecting… | 接続済み, 接続中… | Apple, TVSettings |
| Loading…, Checking… | 読み込み中…, 確認中… | Apple, tvOS |
| Unavailable | 使用できません | Apple, TVSettings |
| Unknown | 不明 | Apple |
| Pair, paired | ペアリング, ペアリング済み | Apple, TVSettings |
| Forget (a device) | 登録を解除 | Apple, TVSettings ("このリモコンの登録を解除") |
| Shortcut, Shortcuts | ショートカット | Apple, iOS |
| player | プレーヤー | Apple, TVSettings |
| Continue Watching | 続きを観る | Apple, tvOS (TVSettings quotes the TV app's row) |
| Profiles, Profile | プロフィール | Apple, tvOS ("新規プロフィールを追加"). Safari on the Mac says プロファイル; the app's profiles have a name, a picture and a picker at launch, as tvOS's do |

## Safari's words

| English | Japanese | Source |
| --- | --- | --- |
| Tab, Tabs, New Tab, Close Tab | タブ, タブ, 新規タブ, タブを閉じる | Apple, Safari |
| Private tab, New Private Tab, Private Browsing | プライベートタブ, 新規プライベートタブ, プライベートブラウズ | Apple, Safari |
| Bookmarks, Favorites, History | ブックマーク, お気に入り, 履歴 | Apple, Safari |
| Add Bookmark, Add to Favorites | ブックマークに追加, お気に入りに追加 | Apple, Safari |
| Start Page | スタートページ | Apple, Safari |
| Home Page | ホームページ | Apple, Safari |
| Reader, Show Reader, Hide Reader | リーダー, リーダーを表示, リーダーを非表示 | Apple, Safari |
| Sidebar | サイドバー | Apple, Safari |
| Toolbar | ツールバー | Apple, macOS |
| Share | 共有 | Apple |
| Website Settings | ウェブサイトの設定 | Apple, Safari |
| Content Blockers | コンテンツブロッカー | Apple, Safari |
| Extensions | 機能拡張 | Apple, Safari |
| Pop-ups | ポップアップ | ours (Safari's "ポップアップウインドウ" is too long for a row) |
| Clear History | 履歴を消去 | Apple, Safari ("履歴を消去…") |
| Find on Page | ページを検索 | Apple, Safari ("ページを検索…") |
| Request Desktop Website | デスクトップ用サイト | after Safari for iOS's "デスクトップ用Webサイトを表示", shortened for the page menu (see the app's own features) |
| Hide Distracting Items | 気をそらす項目を非表示 | Apple, Safari |
| Untitled | 名称未設定 | Apple, Safari |
| Recently Closed (tabs) | 最近閉じたタブ | Apple, Safari |
| Reopen Last Closed Tab | 最後に閉じたタブを開く | Apple, Safari |
| Mark as Read, Mark as Unread | 既読にする, 未読にする | Apple, Safari |
| Copy Link | リンクをコピー | Apple, Safari |
| Open in New Tab | 新規タブで開く | Apple, Safari |
| Reload | 再読み込み | Apple, Safari |
| Page Zoom | ページの拡大/縮小 | Apple, Safari |
| Zoom In, Zoom Out | 拡大, 縮小 | Apple, Safari |
| Not Secure | 安全ではありません | Apple, Safari |
| Can't Open the Page | ページを開けません | Apple, Safari |
| Can't Connect to the Server, Can't Find the Server | サーバに接続できません, サーバが見つかりません | Apple, Safari |
| Search Engine, Suggestions | 検索エンジン, 検索候補 | Apple, Safari ("%@の検索候補") |
| Cookies, website data | Cookie, ウェブサイトデータ | Apple, Safari |
| trackers | トラッカー | Apple, Safari |
| Auto-Play | 自動再生 | Apple, Safari |
| Minimum Font Size | 最小フォントサイズ | Apple, Safari |
| website | ウェブサイト | Apple, Safari |
| site | サイト | Apple, Safari ("サイト越えトラッキング"); where English says "site" |
| page, web page | ページ, ウェブページ | Apple, Safari |
| Search or enter website (address field) | 検索/ウェブサイト名 | Apple's "検索/ウェブサイト名を入力" (Safari) without "を入力", so it fits the 24 Latin characters beside the sidebar |

## The app's own features

| English | Japanese | Note |
| --- | --- | --- |
| Web Browser | Web Browser | the app's name: never translated |
| Smart Focus | スマートフォーカス | ours; Apple keeps スマート in names (スマート検索フィールド) |
| Pointer | ポインタ | Apple's katakana (macOS, iPadOS) |
| Pointer Mode | ポインタモード | ours. "操作方法" (2026-12-01) was short only to fit the page menu's row beside its value; the row now puts a value that does not fit under the name (2026-12-02) |
| Read Aloud | 読み上げ | ours, after Apple's "画面の読み上げ" |
| Read Aloud (the Settings section of the voice) | 読み上げ | ours; its own key (`settings.readAloud.header`) since 2026-12-02, so it can be the feature's name, not the command |
| Save for Later (the command: Share, the held menus) | あとで見るに追加 | ours; since 2026-12-02 the list has its own key (`savedPages.title`), so the command can read as one |
| Save for Later (the list: the sidebar, the start page, its panel) | あとで見る | ours |
| Saved for Later | “あとで見る”に追加しました | ours |
| Dark Pages | ダークページ | ours |
| Ad Blocking | 広告ブロック | ours |
| Block Ads and Trackers | 広告とトラッカーをブロック | ours |
| Block Ads on This Site (page menu) | このサイトで広告ブロック | ours; 12 characters fit the page menu's row, "このサイトで広告をブロックする" does not |
| block lists | フィルタリスト | ours, after uBlock Origin's Japanese (フィルターリスト) in Apple's katakana |
| My Filters | マイフィルタ | ours |
| Userscripts | ユーザスクリプト | ours; the word Tampermonkey's Japanese users know, in Apple's katakana |
| Add-ons | アドオン | ours |
| phone | スマートフォン | ours; 電話 means a call in Japanese |
| Phone Remote | スマートフォンリモコン | ours |
| This Site | このサイト | ours |
| Native Player | 内蔵プレーヤー | ours |
| Site's Player | サイトのプレーヤー | ours |
| Hide Sticky Bars | 固定バーを非表示 | ours |
| Hide an Element | 要素を非表示 | ours |
| Answer Cookie Banners | Cookieバナーに応答 | ours |
| Recently Deleted | 最近削除した項目 | Apple, Photos |
| Guest | ゲスト | ours, after macOS's ゲストユーザ |
| Library (on the phone) | ライブラリ | Apple, TVSettings |
| Diagnostics Log | 診断ログ | ours |
| Remote Controls Guide | リモコン操作ガイド | ours |
| Open on TV | Open on TV | the Shortcut's name: not translated |
| Skip Intro, Skip Recap, Skip Ad, Next Episode | イントロをスキップ, あらすじをスキップ, 広告をスキップ, 次のエピソード | ours |
| Strict Security | 厳格なセキュリティ | ours |
| HTTPS-Only | HTTPSのみ | ours |
| Referrer, Origin Only | リファラ, オリジンのみ | ours |
| Tab History | タブの履歴 | ours |
| All Tabs | すべてのタブ | ours, after Safari's "すべてのタブを表示" |
| %lld Tabs, Private %lld (the tab switch) | %lld個のタブ, プライベート%lld | ours; no parentheses on the private side: "プライベート（3）" with the hand symbol is wider than a segment of the sidebar's switch (about 250 pt at callout size) |
| Reading (Settings page, This Site group) | 読みやすさ | ours; the page holds text size, bolder text, sticky bars and Read Aloud, the This Site group the first three |
| Request As, Request Websites As | 表示するサイトの種類, 表示するウェブサイトの種類 | ours, after Safari for iOS's 表示 for "Request" |
| Request Desktop Website (page menu) | デスクトップ用サイト | ours; Safari for iOS's "デスクトップ用Webサイトを表示" is 15 characters, the page menu row holds about 13 |
| Requesting %@ sites | %@用のサイトを表示します | ours |
| Search or enter website | 検索/ウェブサイト名 | see Safari's words |
| Recent (address search) | 最近閲覧したサイト | ours; the section lists matching sites from history |
| Native Player's Earlier, Later | 早める, 遅らせる | ours (subtitle delay) |
| Start Over | 最初から再生 | ours, after the TV app |
| Remember Speed, Remember Audio Language, Remember Subtitle Language | 再生速度を記憶, オーディオの言語を記憶, 字幕の言語を記憶 | ours |
| Subtitles, Captions, Subtitle Delay | 字幕, キャプション, 字幕の遅延 | Apple (字幕とキャプション, クローズドキャプション); 遅延 ours |
| Keep Playing, Pause the Media | 再生を続ける, メディアを一時停止 | ours |
| When You Switch Tabs, When You Start a Video | タブを切り替えたとき, ビデオを開始したとき | ours |
| Open the Native Player, Play in the Page | 内蔵プレーヤーを開く, ページ内で再生 | ours |
| Full-Screen Player | フルスクリーンプレーヤー | ours, with Apple's フルスクリーン |
| Page Margins, Safe Area | ページの余白, セーフエリア | ours |
| Default Page Zoom | デフォルトのページ拡大/縮小 | ours, with Safari's ページの拡大/縮小 |
| Fit to Width, Fitted | 幅に合わせる, 幅に合わせ済み | ours |
| Minimum Font Size, Text Size, Bolder Text | 最小フォントサイズ, テキストサイズ, 太めのテキスト | Apple, Safari; 太めのテキスト ours (Apple's Bold Text is 文字を太くする) |
| Arrow Buttons, Move Pointer, Scroll Page | 矢印ボタン, ポインタを移動, ページをスクロール | ours |
| Pointer Speed, Scroll Speed | ポインタの速度, スクロールの速度 | ours |
| Scroll at Screen Edges, Snap to Links, Hover | 画面の端でスクロール, リンクにスナップ, ホバー | ours |
| Trusted Clicks, Text in Pictures | 信頼されたクリック, 画像内のテキスト | ours |
| Clear Overlays, overlay | オーバーレイを消去, オーバーレイ | ours |
| Let Clicks Through | クリックを通す | ours |
| Automatic Redirects, Block Automatic Redirects | 自動リダイレクト, 自動リダイレクトをブロック | ours |
| tracking parameters, Remove Tracking Parameters | トラッキングパラメータ, トラッキングパラメータを削除 | ours, with Safari's トラッキング |
| Block All Cookies | すべてのCookieをブロック | Apple, Safari |
| Global Privacy Control | Global Privacy Control | the standard's name: not translated |
| block list kinds: Ads, Privacy, Annoyances, Malware and Scams, Social Widgets, Regional, Other | 広告, プライバシー, 迷惑要素, マルウェアと詐欺, ソーシャルウィジェット, 地域, その他 | ours; 迷惑要素 as uBlock Origin's Japanese |
| Compiled Lists, compile, convert | コンパイル済みのリスト, コンパイル, 変換 | ours |
| Added by Address, Add a List by Address | アドレスで追加, アドレスでリストを追加 | ours |
| trusted rules | 信頼されたルール | ours |
| Extension Commands, Script Commands | 機能拡張のコマンド, スクリプトのコマンド | ours |
| install sheet | インストール画面 | ours |
| userscript header | ユーザスクリプトのヘッダ | ours |
| Runs On, Runs In, When (install sheet) | 実行するページ, 実行環境, 実行タイミング | ours |
| the page's own scripts, its own space | ページ自体のスクリプト, 独自の環境 | ours |
| Check for Updates, Check for Update | アップデートを確認 | Apple, macOS |
| Up to Date, Update Available, Skip This Version | 最新の状態, アップデートがあります, このバージョンをスキップ | ours, after Apple's アップデート |
| Diagnostics, Unexpected Ends | 診断, 予期しない終了 | ours |
| Pair a Phone, Paired Phones, Forget All Phones | スマートフォンをペアリング, ペアリング済みのスマートフォン, すべてのスマートフォンの登録を解除 | ours, with Apple's ペアリング and 登録を解除 |
| Accept Once, Accept for a Day | 今回のみ承認, 1日間承認 | ours, with Apple's 承認 (PineBoard) |
| This Network, Home (private network), Shared or public network | このネットワーク, 自宅（プライベートネットワーク）, 共有またはパブリックネットワーク | ours |
| Protected connection | 保護された接続 | ours |
| Send to Phone, Sent to This Phone, Open on Your Phone | スマートフォンに送信, このスマートフォンに送信済み, スマートフォンで開く | ours |
| Library (phone) sections | ライブラリ: ブックマーク, 履歴, あとで見る, ウェブサイト, アドオン, マイフィルタ, 設定, 診断 | as in this table |
| Back Up, Restore, Merge, Replace | バックアップ, 復元, 結合, 置き換え | Apple (バックアップ, 復元); 結合 and 置き換え ours |
| Copy Into | コピー先 | ours |
| Shortcut, Shortcuts app, setup text, Share Sheet | ショートカット, ショートカットApp, 設定用テキスト, 共有シート | Apple, iOS; 設定用テキスト ours |
| Add Open on TV Shortcut | Open on TVショートカットを追加 | ours, unquoted so the loader can quote it inside a path |
| Add to Home Screen, Open as Web App | ホーム画面に追加, Webアプリとして開く | Apple, iOS: the iPhone's own labels, quoted as the iPhone shows them |
| PIN, pattern | PIN, パターン | ours (パターン as Android's lock pattern) |
| Lock After, Ask at Launch | ロックまでの時間, 起動時に確認 | ours |
| Who's browsing? | 誰が閲覧しますか? | ours |
| Me (first profile's name) | 自分 | ours |
| Name and Picture, Picture, Symbol, Color | 名前と画像, 画像, シンボル, カラー | Apple, TVSettings (名前と画像); the rest ours |
| Accent Color and its names | アクセントカラー: クラシック, クリムゾン, エメラルド, ゴールド, ラベンダー, ネビュラ, オーシャン, ローズ, スカイ, サンセット | ours, in katakana |
| Reader themes | セピア, グレイ | ours, with Apple's グレイ (スペースグレイ) |
| Top Shelf: Automatic, Carousel, Rows | 自動, カルーセル, 行表示 | ours |
| Control Center | コントロールセンター | Apple, tvOS |
| phone counts, items, rules | %lld台のスマートフォン, %lld件, %lld件のルール | ours: 台 for devices, 件 for items and rules, 個 for tabs, lists and profiles |
