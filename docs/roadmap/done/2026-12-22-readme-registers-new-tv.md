# The README's build registers a new Apple TV

Done on 2026-12-22. The README's Steps, item 7, built with
`-allowProvisioningUpdates` only. That flag creates App IDs, certificates
and profiles, not devices. `build.sh --device` had already needed
`-allowProvisioningDeviceRegistration` for a TV the team had never had.

Checked by reading:

- `man xcodebuild` (Xcode 27.2): `-allowProvisioningDeviceRegistration`
  lets xcodebuild "register your destination device" and needs
  `-allowProvisioningUpdates`. So the destination must be the TV
  (`id=<apple-tv-udid>`), as the README has it, not any tvOS device.
- [Apple's signing page for Xcode](https://help.apple.com/xcode/mac/current/en.lproj/dev60b6fbbc7.html):
  with automatic signing the Xcode app registers the device you select. The
  README's other path, Run in Xcode, was right and now says so.

`scripts/device/install.sh` and the merge gate still build for any tvOS
device and register nothing. They are for a TV the team already has.

Not run: no device was registered or touched for this.
