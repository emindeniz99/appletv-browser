# Changelog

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
