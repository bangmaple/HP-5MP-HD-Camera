# HP 5MP HD virtual camera

A macOS virtual camera named "HP 5MP HD" for the built-in webcam of an HP ProBook 4 G1i running macOS (hackintosh).
Apps that list cameras (FaceTime, Zoom, browsers, ...) can pick it.

It takes the camera's 2560x1920 feed and produces 1920x1080 @ 30 fps (default; 2560x1440 and an upscaled 3840x2160 are also offered):

1. center crop to 16:9,
2. Lanczos scale (Core Image `CILanczosScaleTransform`),
3. luma sharpening (`CISharpenLuminance`, default 0.60, radius 1.2),
4. optional light noise reduction (`CINoiseReduction`, off by default).

The 3840x2160 mode is a x1.5 upscale of the 2560x1440 crop. It adds no sensor detail.

## Status: superseded by the HP Monitor app

The camera code moved into [HP Monitor](https://github.com/bangmaple/HP-Monitor-macOS) (its camera sources are in
[`src/camera/`](https://github.com/bangmaple/HP-Monitor-macOS/tree/main/src/camera)) and is developed there.
**For normal use, install HP Monitor.** This repository keeps the standalone version. It is no longer installed on the author's machine.

Differences as of HP Monitor 2.1.0:

* The bundle identifiers differ, and the menu-bar app's controls are part of HP Monitor.
* HP Monitor's extension only pulls frames from the sink stream while an app is reading the camera, and waits between retries on an
  empty queue. **This standalone extension does not have that fix.** The host app keeps the sink stream started even while the camera
  is idle, and the extension then re-requests frames without pause (a comment in HP Monitor's source puts the cost at about 50 % CPU).

The other camera source files were identical.

## Requirements

* x86_64 Mac, macOS 14 or later, Command Line Tools (no Xcode).
* The camera is matched by the name "HP 5MP Camera", with USB ID `04F2:B7E9` as the fallback. For another camera, edit
  `src/Common/CameraCapture.swift`.
* The app and extension are **ad-hoc signed, not notarized**. A stock macOS with full System Integrity Protection will not load such an
  extension. The author's machine runs with reduced protections (Kext Signing disabled in SIP, and `amfi_get_out_of_my_way=0x1`).
  Lowering these protections weakens the security of the whole system; do it only if you understand that.

## Architecture

```
HP camera --AVFoundation 2560x1920 420v--> HP5MPHD.app (menu bar, LSUIElement)
   crop / Lanczos / sharpen with Core Image into IOSurface BGRA buffers
   --CMIO sink stream--> camera extension (relay only) --source stream--> FaceTime / Zoom / Chrome ...
```

* A **CoreMediaIO Camera Extension** publishes the device "HP 5MP HD" with a source stream (apps read it) and a sink stream
  (the host app writes frames into it).
* **The host app opens the physical camera, not the extension.** Camera permission is granted per client, and Apple's own UVC extension
  relies on a private entitlement that third parties cannot use. On the author's machine, sandboxed processes also could not reach the
  custom Metal driver. The extension therefore does no GPU work and only relays IOSurface-backed frames.
* **The camera runs only while someone watches.** The extension publishes `run=<0|1>;fmt=<n>` on a custom source-stream property. The host
  app, started by a user LaunchAgent, checks it once a second and on change notifications. It starts capture when a client starts the
  virtual camera and stops 2.5 s after the last client leaves.
* **Resilience.** Capture stops on sleep and reconnects after wake. A disconnect, session error or 3 s without frames restarts capture
  with back-off. While no host frames arrive, the extension sends a dark "waiting for the HP camera feed" placeholder.
* If GPU rendering fails 5 frames in a row, the app falls back to the Core Image software renderer, which is too slow for 30 fps here.

## Timings

Measured with the offline tool on the author's machine (Intel Arc 140T with a third-party Metal driver, on AC power), one 2560x1920 frame,
1080p output. The sharpening strength was 0.30 at the time.

| path | ms/frame |
|---|---|
| crop + scale only | 2.2 |
| bilinear + sharpen | 11.1 |
| Lanczos + sharpen (default) | 22.7 |
| CPU software renderer | 85 |

The frame budget at 30 fps is 33 ms. CPU/GPU load while streaming was not measured. The menu items "Lanczos scaler" (off = bilinear) and
"Use bilinear scaler on battery" trade some scaling quality for power.

## Build

```
./build.sh
```

This creates `HP5MPHD.app`, the offline tool `hpcam-offline` and `SHA256SUMS`. Nothing is installed.

* `VERSION=1.0.1 BUILD=2 ./build.sh` bumps the version (needed when replacing an installed copy).
* `SANDBOX=0 ./build.sh` builds the extension without the App Sandbox (fallback if the sandboxed one does not start).
* `./hpcam-offline <outdir> [--input native.png] [--gpu] [--bench]` runs the processing pipeline on one frame and writes before/after PNGs.
  Without `--input` it captures that frame from the camera.

## Install

Read the script first, then:

```
./install.sh
```

It uses sudo to copy the app to `/Applications` (required to activate system extensions), then:

1. runs `HP5MPHD --activate`. Approve "HP 5MP HD" in **System Settings > General > Login Items & Extensions > Camera Extensions**
   (or Privacy & Security);
2. installs `~/Library/LaunchAgents/com.hp5mphd.vcam.plist` so the menu-bar app starts at login;
3. asks you to allow camera access for HP5MPHD. Then pick "HP 5MP HD" in your app.

`DEV_MODE=1 ./install.sh` also runs `sudo systemextensionsctl developer on`; use it only if activation is refused.

### If the camera permission prompt never appears

With `amfi_get_out_of_my_way=0x1`, macOS may deny the prompt to ad-hoc signed apps. `grant-camera.sh` works around this by
**writing a Camera permission entry for this app directly into your user TCC database**. It needs Full Disk Access for Terminal, restarts
`tccd`, and bypasses the normal consent dialog, so read it before running it. Undo with `tccutil reset Camera com.hp5mphd.vcam`.

### Check

* `/Applications/HP5MPHD.app/Contents/MacOS/HP5MPHD --status` shows `enabled=true`.
* The menu-bar status says "idle (camera off)" until an app opens the virtual camera.
* Logs: `log stream --predicate 'process == "HP5MPHD" OR process == "com.hp5mphd.vcam.camera"'`

Do not run this next to HP Monitor's camera: both publish a device with the same name and device ID.

## Uninstall

```
./uninstall.sh
```

Stops the app, removes the LaunchAgent, deactivates the extension, deletes `/Applications/HP5MPHD.app` and resets its camera permission.
A reboot may be needed for macOS to forget the extension.

## Notes

* Any local process can push frames into the sink stream. The extension only accepts frames matching the active size.
* The output resolution can be forced only through the distributed-notification interface in `src/App/RemoteControl.swift`, not from the menu.

## Credits

The design follows Apple's sample
[Creating a camera extension with Core Media I/O](https://developer.apple.com/documentation/coremediaio/creating-a-camera-extension-with-core-media-i-o)
(WWDC22 session 10022) and [ldenoue/cameraextension](https://github.com/ldenoue/cameraextension).

## License

MIT, see [LICENSE](LICENSE).
