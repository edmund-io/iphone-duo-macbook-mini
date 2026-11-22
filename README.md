# iPhone Duo MacBook Remote

Duo Remote puts your MacBook’s live desktop above the fold and a keyboard and trackpad below it. Close the Duo while the app is open and the outer display becomes a silver MacBook lid. The Mac keeps running your apps and playing their sound.

The project contains two native Swift apps. **Duo Remote** runs on the phone. **Mac Companion** lives in the Mac menu bar and captures the built-in display, including its cursor. They use a private pairing key, an encrypted connection, and hardware-encoded H.264. At home they connect over Wi-Fi. Away, they can use your own Tailscale network.

<img src="Docs/open-keyboard.jpg" width="235" alt="Open Duo with the Mac connection screen above the MacBook keyboard and trackpad"> <img src="Docs/closed-lid.jpg" width="315" alt="Closed Duo showing the illuminated Apple logo on a silver lid">

## Run on your devices

You need Xcode 27.2, an iPhone Duo with iOS 27.1 or later, and an Apple silicon MacBook running macOS 26 or later. This project was developed with macOS 26.6.2 and iOS 27.2. Keep the Mac awake, signed in, and its display active.

1. Clone the repository and open the project.

   ```sh
   git clone https://github.com/edmund-io/iphone-duo-macbook-emulator.git
   cd iphone-duo-macbook-emulator
   open DuoRemote.xcodeproj
   ```

2. Under **Signing & Capabilities**, select your development team for both app targets. If you are using a different team, give each target a unique bundle identifier. For a personal install, a free Xcode Personal Team works, with provisioning renewed by rebuilding after seven days. [Apple account comparison](https://developer.apple.com/help/account/basics/about-your-developer-account/)
3. Choose the **Mac Companion** scheme, select **My Mac**, and press **Run**. Open its laptop icon in the menu bar. Allow **Screen Recording** for video and **Accessibility** for input. If macOS offers **Quit & Reopen**, use it. Allow **Local Network** if prompted. The companion has its own streaming service, so macOS Screen Sharing can stay off.
4. Choose **Duo Remote**, select your unlocked Duo, and press **Run**. Enable **Developer Mode** on the phone if Xcode asks. You can also run the iPhone Duo simulator to explore the layout and simulated poses.
5. Put the devices on the same Wi-Fi and unfold the phone. Tap **Choose Mac**, select the nearby Mac, and enter the key from **Show pairing key** or **Copy key** in the companion. Allow Local Network on the Duo. Tap **Connect**. The desktop appears above the controls.
6. Subsequent sessions use the remembered pairing. Use the laptop button next to the keyboard picker to **Reconnect**, enter an address, or **Forget Mac**. **Stop sharing** on the Mac immediately closes the connection. Replacing the key invalidates the previous pairing.

To keep the Mac companion running after quitting Xcode, copy the signed Mac app from Xcode’s Products folder to a stable Applications folder and launch that copy. Run one copy at a time. Its **Show app in Finder** action helps identify the exact copy to allow in Privacy & Security.

## Connect away from home

Pair on home Wi-Fi first. Install and sign in to Tailscale on the Mac and Duo so they belong to the same private network. Leave the Mac plugged in, awake, unlocked, and sharing. On the Duo, open **Connect to Mac → Address**, enter the Mac’s Tailscale IP or full MagicDNS name, and tap **Connect** with the saved key. The same key works on either route. The companion listens on TCP port `49732` and home discovery uses Bonjour service `_duomac._tcp`. If you have tailnet access rules, allow the Duo to reach that port. Keep the port private to your LAN or tailnet. [Tailscale quickstart](https://tailscale.com/docs/how-to/quickstart) · [MagicDNS](https://tailscale.com/docs/features/magicdns)

## Controls

| On the Duo | On the Mac |
| --- | --- |
| Slide one finger | Move the pointer |
| Tap or double-tap | Click or double-click |
| Tap with two fingers | Right-click |
| Slide with two fingers | Scroll |
| Hold one finger still, then move it | Drag until you lift |
| Tap a modifier, then a key | Send a shortcut, such as ⌘C or ⌘V |
| Close the Duo | Release held input and pause video |
| Unfold the Duo | Restore the desktop or reconnect |

**Mobile** is the default keyboard. **123** opens numbers and symbols. **MacBook** provides a US ANSI layout with a number row, arrow cluster, and hardware keys. Its **fn** key switches between hardware controls and F1–F12. Brightness, playback and volume act on the Mac and follow the active player and audio output. The keyboard choice persists between launches.

For this personal build, the Mac companion checks for macOS’s private DisplayServices brightness functions at runtime and uses them on an adjustable built-in panel. It falls back to sending ordinary brightness keys when the API is unavailable. Future macOS updates can change this behavior. The native key events alone did not adjust the test MacBook’s panel.

In laptop pose the two panes follow the hinge. When flat, the desktop stays above the controls. Rotating a partially folded Duo into book pose puts one pane on each side of the crease. The silver lid and **“Unfold to use your Mac”** appear while the app is in the foreground. [Apple’s Duo guide](https://developer.apple.com/iphone-duo/prepare/)

## Troubleshooting

- **No nearby Mac:** Check that sharing is on, both devices allow Local Network, and the network permits peer traffic. Try **Address** with an address from the companion. For cellular, connect Tailscale on both devices and use the Tailscale address.
- **Connected with a blank desktop:** Check the Screen Recording permission for the running copy of Mac Companion and wake or unlock the Mac. Use **Retry screen capture** in the menu if shown.
- **Video works but input doesn’t:** Check Accessibility for the same app copy. If System Settings shows the grant enabled and the companion still shows **Allow…**, quit and reopen the companion from the same location. This was necessary on the test Mac after the first grant. The host accepts controls while actively sharing the signed-in session.
- **Pairing fails:** Copy the current key again. After replacing the key on the Mac, use **Forget Mac** on the Duo and pair again.
- **Video pauses on a weak connection:** Capture targets up to 60 fps with a 1,600-pixel longest edge. The host skips stale frames when the link fills and requests a fresh keyframe when needed. Tailscale routes and cellular latency vary. [Tailscale connection types](https://tailscale.com/docs/reference/connection-types)

## Verify a build

```sh
xcodebuild -project DuoRemote.xcodeproj -scheme 'Mac Companion' -destination 'platform=macOS,arch=arm64' build
xcodebuild -project DuoRemote.xcodeproj -scheme 'Duo Remote' -destination 'platform=iOS Simulator,name=iPhone Duo' build
./Scripts/test.sh
```

The checks exercise gesture recognition, ANSI key mappings, Mac input events, hardware H.264 encoding and decoding, and the encrypted session on loopback. They use synthetic video and an isolated pairing key. The input test inspects generated events without sending keystrokes or changing the test Mac’s brightness or volume.

### Device checks on November 22, 2026

Both schemes built in Debug and Release with Xcode 27.2. The signed phone app installed and launched on a physical iPhone Duo over Wi-Fi. The signed Mac companion launched on the MacBook. The iOS 27.2 Duo simulator exercised closed cold launch, the partial fold, both keyboard modes, rotation, flat layout, and the pairing sheet. The production simulator app paired to a temporary companion, displayed a decoded synthetic frame, sent a click and ⌘C, paused and resumed across a fold, and forgot the pairing.

The physical Duo also connected to the signed Mac companion and streamed its real desktop. With a disposable Mac window in focus, a touch on the Duo’s G key changed a large A/B character. The instrumented build timestamped the touch, the normal key activation, and the first changed image reported by the Duo’s display renderer. The display was sampled about every 8.4 ms; physical panel scanout is outside the measurement.

| Physical typing route | Matched taps | Finger down → changed character, median (range) | Key activation → changed character, median (range) |
| --- | ---: | ---: | ---: |
| Home Wi-Fi | 14 | 158 ms (138–221) | 65 ms (56–140) |
| Tailscale over cellular, Wi-Fi off | 10 | 221 ms (151–342) | 144 ms (82–257) |

The Mac independently recorded all 24 matched character changes. Three additional activations lacked a matched visual change before the next tap or timeout and were excluded. Finger-down includes the time spent touching the key before SwiftUI activates it. These results reflect one MacBook, one Duo and the network conditions during these runs.

A temporary device probe also verified the encrypted transport and H.264 renderer on the physical Duo. It sent a generated input event, encoded a changed 1280 × 720 test image on the Mac, and timed its submission to the Duo renderer. All 14 alternating color frames were checked against the rendered pixels on each route.

| Physical Duo route | Samples after warm-up | Median | Range |
| --- | ---: | ---: | ---: |
| Tailscale over Wi-Fi | 12 | 17.9 ms | 15.5–82.7 ms |
| Tailscale over cellular, Wi-Fi off | 12 | 36.5 ms | 24.1–234.3 ms |

These timings cover generated input, transport, encoding and frame submission. Finger contact, a Mac application’s response, ScreenCaptureKit capture and panel scanout add time to a typing interaction.

The physical keyboard path typed `Duo42` into a disposable Mac editor. Selecting, copying, moving the caret and pasting with the MacBook layout produced exactly `Duo42Duo42`. The test used a private pasteboard to preserve the user’s clipboard. A replay of the phone’s trackpad contacts moved a Mac window by 48 × 24 points and scrolled the document by 54 points. Pausing the session during a held drag released the Mac mouse button, and the desktop resumed afterward. Volume moved from 75% to 69% and back to 75% while preserving the original mute state. The MacBook’s effective built-in panel brightness moved from 100% to 93.75% and back to 100%. On an isolated Mac audio player, the playback key paused and resumed the current track. Next advanced from track 2 to 3 and Previous returned to track 2. After testing, the ordinary signed Release build reconnected with the saved pairing and displayed real Mac frames on the Duo.

To repeat the live checks, open a blank TextEdit document on the Mac, type from the Duo, try ⌘C and ⌘V, drag the window, scroll, and check brightness and playback. Fold during a drag, reopen, and verify the mouse button is released. Repeat after interrupting Wi-Fi and on cellular with Tailscale connected.

For a tap-to-visible-character measurement, film the Duo at a known high frame rate while typing into that blank document. Count from first finger contact to the first frame showing the new character in the streamed Mac desktop, and multiply by 1,000 divided by the recording fps. Repeat at least ten times per route and report the median with Wi-Fi or cellular conditions. A network ping measures a different interval.
