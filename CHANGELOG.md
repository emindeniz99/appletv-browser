# Changelog

## [0.6.0](https://github.com/emindeniz99/appletv-browser/compare/v0.5.1...v0.6.0) (2026-12-13)


### Features

* **video:** add launch flags to probe WebKit's video full screen ([fb04ad2](https://github.com/emindeniz99/appletv-browser/commit/fb04ad2f1a8240faff8fc4a244413c3d327323a4))
* **video:** answer element full screen like an iPhone, on by default ([8686e6e](https://github.com/emindeniz99/appletv-browser/commit/8686e6e4dfb124ad222075f638fbad463a4eec5d))
* **video:** leave FairPlay videos to the page's own player ([51258b9](https://github.com/emindeniz99/appletv-browser/commit/51258b9afc8d5dc05c66d6b9c22922c46d0b4c7a))
* **video:** one recovery ladder and a stall watchdog for the player ([3c613fc](https://github.com/emindeniz99/appletv-browser/commit/3c613fc1e985d159795856ba13a8e19cd3ae4220))
* **video:** play once without the loader instead of asking the viewer ([1f89325](https://github.com/emindeniz99/appletv-browser/commit/1f89325679f9b0e3a9e4acc3aaf9ce97ac0c984e))
* **video:** wait out a dropped network and renew expired addresses ([0ebd70a](https://github.com/emindeniz99/appletv-browser/commit/0ebd70abec85df2f074e414c785c1278bec6842d))


### Bug Fixes

* **video:** ask a playlist, key or init section again before failing ([c325147](https://github.com/emindeniz99/appletv-browser/commit/c3251479f764665192a68288bd51e2959271b42e))
* **video:** ask a range again when its connection drops before a byte ([e8fdec2](https://github.com/emindeniz99/appletv-browser/commit/e8fdec23511e3843ae306baa94757999b8799899))
* **video:** drop the Referer and cookie on a hop to another host ([a79d616](https://github.com/emindeniz99/appletv-browser/commit/a79d61640d362e6cc2cb3ad5dd35c95492eee993))
* **video:** keep the format message after the try without the loader ([81d3f49](https://github.com/emindeniz99/appletv-browser/commit/81d3f49096848554ea03b39c5917cb5144355e43))
* **video:** keep WebKit's copy of a stream's subtitles out of page tracks ([b7317ca](https://github.com/emindeniz99/appletv-browser/commit/b7317caeca85e9060e62e08b68640962d5b27b5d))
* **video:** let Play Video take a video from a frame of another site ([ed17b25](https://github.com/emindeniz99/appletv-browser/commit/ed17b25cba393331fd204cd4f91b0ca96978f24e))
* **video:** play on after a lone host's 429 or 503 wait ([6c67225](https://github.com/emindeniz99/appletv-browser/commit/6c6722586675f4f57af72c3c9ceff8264ae0db77))
* **video:** play on when one of a stream's segment hosts refuses ([2cdeb47](https://github.com/emindeniz99/appletv-browser/commit/2cdeb47ec5c5afe346a90db2145115eda1cab99f))
* **video:** resume short ranges and keep the file's length honest ([9401d97](https://github.com/emindeniz99/appletv-browser/commit/9401d97e2b95d752f6751bd87970f326caaafd74))
* **video:** say in plain words when Apple TV cannot play a format ([3906c36](https://github.com/emindeniz99/appletv-browser/commit/3906c36011c623062269077c4ca1a71963bbbce9))
* **video:** send a live stream to its live edge after a long pause ([5b664a5](https://github.com/emindeniz99/appletv-browser/commit/5b664a5dd35b2070e0836d06487fd9421656f246))
* **video:** stop spending the video's address before playback ([2520488](https://github.com/emindeniz99/appletv-browser/commit/252048803e639e27372cc508c7e6f4aa593e29ef))

## [0.5.1](https://github.com/emindeniz99/appletv-browser/compare/v0.5.0...v0.5.1) (2026-12-08)


### Bug Fixes

* **addresses:** keep path case in page keys, open LAN names with ports ([63529c9](https://github.com/emindeniz99/appletv-browser/commit/63529c9a1c21f9ef051d96b1a3e62f003c7f527e))
* **ats:** allow the app's own http requests again ([16356a7](https://github.com/emindeniz99/appletv-browser/commit/16356a75a32c4f7d129fc4075f3a52b9df98d0ef))
* **dark-pages:** judge a page's own dark theme by its real colour ([df70db7](https://github.com/emindeniz99/appletv-browser/commit/df70db7c0893382204b99719f2a8b58864ba62f2))
* **history:** say the weekday or date on rows from earlier days ([634fe47](https://github.com/emindeniz99/appletv-browser/commit/634fe47b6dec2b215a7eeb64d988f3c619ec5682))
* **page-input:** keep contenteditable=false out of the editable selectors ([87e849f](https://github.com/emindeniz99/appletv-browser/commit/87e849fc9ebc9e74afdc6dc9d6616f0d2c4ad85c))
* **page-input:** prompt for date, time and every editable field ([2cd64f1](https://github.com/emindeniz99/appletv-browser/commit/2cd64f1ee5a1d82eafcdc3ce249a53908d2d60f5))
* **settings:** name Reset Everything for what it clears ([31fe313](https://github.com/emindeniz99/appletv-browser/commit/31fe3137db46eb1c654df8f4d66cfe7543c4b9dc))
* **settings:** stop calling Apple TV the default user agent ([29d2bc1](https://github.com/emindeniz99/appletv-browser/commit/29d2bc10f64d72a706c3111658354c3b19fce92a))
* **start-page:** keep the page under Home's start page quiet and still ([21ced81](https://github.com/emindeniz99/appletv-browser/commit/21ced81aa9883767230102bf834664af526a3e9c))
* **tabs:** cap the engines kept past the four at two ([1504fe7](https://github.com/emindeniz99/appletv-browser/commit/1504fe74b98a969b3abf2a30d0c0f57c3cf0bc01))
* **tabs:** count the tab shown after a relaunch as recently used ([8233307](https://github.com/emindeniz99/appletv-browser/commit/8233307bc2911075c9ed00f6cc99b9435aee56b1))
* **tabs:** keep the next tab on the closed tab's side ([cec44e1](https://github.com/emindeniz99/appletv-browser/commit/cec44e188e2c1c5e2dd1b23fc8580cf61b2cad76))
* **tabs:** leave private browsing when Close All closes the private side ([7619d7c](https://github.com/emindeniz99/appletv-browser/commit/7619d7cebf4ee70320cf87758d30a3543eb52da7))
* **tabs:** let the engine cap keep what the idle rule keeps ([1b9d195](https://github.com/emindeniz99/appletv-browser/commit/1b9d19539f0906eb26a3bf31fc62bca1d2651a29))
* **tabs:** open a new tab on the private side from a private tab ([82e3adf](https://github.com/emindeniz99/appletv-browser/commit/82e3adff45727ec3d179f94067be693dc89e80f4))
* **toolbar:** name a page's own load only once it commits ([3dc0765](https://github.com/emindeniz99/appletv-browser/commit/3dc0765dd1ed64b652d6d664859de63bf8642457))
* **top-shelf:** draw a favourite's tile again once its icon arrives ([ad42c33](https://github.com/emindeniz99/appletv-browser/commit/ad42c335b52ba7f80ef132c8f5c9ceba85f47e85))
* **user-agent:** turn Request Desktop Website off to the iPhone agent ([97e6dbe](https://github.com/emindeniz99/appletv-browser/commit/97e6dbec9e53cf66d15fbe16adfdb657027157d1))

## [0.5.0](https://github.com/emindeniz99/appletv-browser/compare/v0.4.0...v0.5.0) (2026-12-05)


### Features

* **engine:** let a link's click open only the link's window ([8cd8b2e](https://github.com/emindeniz99/appletv-browser/commit/8cd8b2e605da55beac0196b76ab2c81c43db9450))
* **engine:** show the error screen for an error status with nothing to show ([b672c63](https://github.com/emindeniz99/appletv-browser/commit/b672c6329ae42a45c5ec32ab737fd8e78af07077))
* **history:** remove history items after a chosen age ([a7604db](https://github.com/emindeniz99/appletv-browser/commit/a7604db5b41ec2d7cb59113194184a941c64de7c))
* **history:** remove old subtitle delays and files with the limit ([0d2305c](https://github.com/emindeniz99/appletv-browser/commit/0d2305cc36c4201940b3780116b4b9d1fea7c764))
* **search:** age recent searches out with remove history items ([7e16a7d](https://github.com/emindeniz99/appletv-browser/commit/7e16a7dc52034c939e06656e2510e42c7ff88642))
* **search:** show recent searches before anything is typed ([faccf9d](https://github.com/emindeniz99/appletv-browser/commit/faccf9df1628c07580b682d69e3f0d15223e83fd))
* **search:** turn suggestions on by default and add typing hints ([e33d3c5](https://github.com/emindeniz99/appletv-browser/commit/e33d3c5e75c451cfa14e72fd00678933afd5e194))
* **settings:** send feedback through GitHub from Settings &gt; About ([4df52fb](https://github.com/emindeniz99/appletv-browser/commit/4df52fb0c9638232869ce35aa75dc1ae05d998eb))
* **start-page:** suggest TV-friendly sites and seed eight of them ([7d8fb80](https://github.com/emindeniz99/appletv-browser/commit/7d8fb809f35398669f4af727c980594f6fbf49af))


### Bug Fixes

* **remote:** list no controls on the phone while a TV-only question is up ([09d2ec2](https://github.com/emindeniz99/appletv-browser/commit/09d2ec261c2ce4da5f8310fc6c13bf8f333fd532))
* **search:** drop the dictation line from the search screen ([e289d0d](https://github.com/emindeniz99/appletv-browser/commit/e289d0df462fd1308fd1260d99da0dc816591d9a))
* **settings:** keep a page's query and fragment out of feedback ([b06e93e](https://github.com/emindeniz99/appletv-browser/commit/b06e93e3f0709d47ef1122693387220180539555))
* **settings:** leave the Send Feedback row out of the phone catalog ([b3a7d33](https://github.com/emindeniz99/appletv-browser/commit/b3a7d33a31ed578361d33fdee3d7bda7a5b34b8e))
* **settings:** put Suggested Sites on Start Page on the phone ([d79599c](https://github.com/emindeniz99/appletv-browser/commit/d79599c71ff1c1d906a17225343c1473a1af035c))
* **video:** find videos in shadow roots for Play Video and starts ([4d9602a](https://github.com/emindeniz99/appletv-browser/commit/4d9602a17f511261ccddb348b324a51097e8ef86))
* **video:** open a slow film whose playing comes after the click window ([511b67b](https://github.com/emindeniz99/appletv-browser/commit/511b67b70ec5a6c51d0fb30ed220927d46bc10b0))

## [0.4.0](https://github.com/emindeniz99/appletv-browser/compare/v0.3.0...v0.4.0) (2026-12-05)


### ⚠ BREAKING CHANGES

* **remote:** Phones paired before this release must scan the TV's code once more, and the Open on TV Shortcut must be added again, because the TV's page moves from port 47801 to a port of its own.

### Bug Fixes

* **lint:** install the phone panel's packages in one task ([66bf809](https://github.com/emindeniz99/appletv-browser/commit/66bf8093c30ec8481288bfaae1c2b941b06a0331))
* **remote:** give each TV its own port so same-named TVs stay apart ([71c6c72](https://github.com/emindeniz99/appletv-browser/commit/71c6c72d9a88981e3a30bd818f0e7d5e224c228e))

## [0.3.0](https://github.com/emindeniz99/appletv-browser/compare/v0.2.0...v0.3.0) (2026-12-05)


### Features

* **video:** offer Play Without Checking when a checked video fails ([5ab1dce](https://github.com/emindeniz99/appletv-browser/commit/5ab1dce07beddc1409e8406a0e937de6f64cbd69))


### Bug Fixes

* **video:** upgrade plain http in an https playlist instead of refusing ([396feed](https://github.com/emindeniz99/appletv-browser/commit/396feed733b7ce7662753ca4341472a5178fdeb4))

## [0.2.0](https://github.com/emindeniz99/appletv-browser/compare/v0.1.1...v0.2.0) (2026-12-05)


### Features

* **cookie-banners:** leave notices that offer no choice unless asked ([2fe5b72](https://github.com/emindeniz99/appletv-browser/commit/2fe5b7277075b6f74d972bf5800eb90ab8d323e5))
* **distribution:** register the Apple TV in the distribution build ([2983a72](https://github.com/emindeniz99/appletv-browser/commit/2983a723b148b66a384baf6fcabe169ef5a08b35))
* **video:** log the stream loader's addresses behind a test flag ([d9086e3](https://github.com/emindeniz99/appletv-browser/commit/d9086e3bee7b98a21f2e0186d86810e71c1b8076))


### Bug Fixes

* **deps:** name PunycodeSwift where swift-psl names it ([9cc25dd](https://github.com/emindeniz99/appletv-browser/commit/9cc25ddc9b36e550d02edf6094e77cfdc98b4885))
* **test-server:** give a device a second name that resolves both ways ([c098eb1](https://github.com/emindeniz99/appletv-browser/commit/c098eb161e9bce7cf570b140945ca20d9dff398b))
* **video:** tell AVFoundation when the stream loader's address is a playlist ([20e6763](https://github.com/emindeniz99/appletv-browser/commit/20e676367455787646087844be8f42da9ce4c48d))

## [0.1.1](https://github.com/emindeniz99/appletv-browser/compare/v0.1.0...v0.1.1) (2026-12-04)


### Bug Fixes

* **scripts:** keep the ports test off the machine's simulator service ([277cdd8](https://github.com/emindeniz99/appletv-browser/commit/277cdd88acc27ed5174670544a4fb288a0858846))
* **scripts:** run a task's timeout on a Mac without the command ([60d1c9a](https://github.com/emindeniz99/appletv-browser/commit/60d1c9a7cb9cc6c0aaece859378e98ee1a4cd7da))
* **video:** load the native player's streams through the browser ([230115d](https://github.com/emindeniz99/appletv-browser/commit/230115dd34aeca14cd0c3dff0dc02c45425a91ec))
