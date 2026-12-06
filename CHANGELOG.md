# Changelog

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
