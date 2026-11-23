# iPhone Duo MacBook Remote

Open the Duo like a laptop to put your MacBook’s live desktop above the keyboard and trackpad. Tap a Mac text field on the upper screen and type on the lower deck. Turn the Duo like a book to use the entire inner display as a touch desktop. Closing the Duo shows a silver MacBook lid with a glowing Apple logo. The Mac keeps running your apps and playing their sound.

The project contains two native Swift apps. **Duo Remote** runs on the phone. **Mac Companion** lives in the Mac menu bar and captures the built-in display when active, or the main display when docked with the lid closed. The stream includes the Mac cursor. The apps use a private pairing key, an encrypted connection, and hardware-encoded H.264. At home they connect over Wi-Fi. Away, they can use your own Tailscale network.

<img src="Docs/open-keyboard.jpg" width="215" alt="Touch desktop above the replica MacBook keyboard and trackpad"> <img src="Docs/book-desktop.jpg" width="275" alt="Full-screen touch desktop in book pose"> <img src="Docs/closed-lid.jpg" width="225" alt="Landscape silver lid with an illuminated Apple logo and the camera at bottom right">

The open views show a sample desktop streamed to the simulator. On the paired phone, this area shows the selected Mac’s live display.

## Run on your devices

You need Xcode 27.2, an iPhone Duo with iOS 27.1 or later, and an Apple silicon MacBook running macOS 26 or later. This project was developed with macOS 26.6.2 and iOS 27.2. The companion runs in your signed-in Mac user session. Desktop viewing and input require that session to be unlocked.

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
6. Subsequent sessions use the remembered pairing. Open settings using the laptop button on the Mobile deck, the round top-right key on the MacBook deck, or the sliders button in book view. From there you can **Reconnect**, enter an address, or **Forget Mac**. **Stop sharing** on the Mac immediately closes the connection. Replacing the key invalidates the previous pairing.

To keep the Mac companion running after quitting Xcode, copy the signed Mac app from Xcode’s Products folder to a stable Applications folder and launch that copy. Run one copy at a time. Its **Show app in Finder** action helps identify the exact copy to allow in Privacy & Security.

## Connect away from home

Pair on home Wi-Fi first. Install and sign in to Tailscale on the Mac and Duo so they belong to the same private network. Leave sharing enabled in the companion. On the Duo, open **Connect to Mac → Address**, enter the Mac’s Tailscale IP or full MagicDNS name, and tap **Connect** with the saved key. The same key works on either route. The companion listens on TCP port `49732` and home discovery uses Bonjour service `_duomac._tcp`. If you have tailnet access rules, allow the Duo to reach that port. Keep the port private to your LAN or tailnet. [Tailscale quickstart](https://tailscale.com/docs/how-to/quickstart) · [MagicDNS](https://tailscale.com/docs/features/magicdns)

### Leave a Wi-Fi MacBook ready for cellular access

1. Leave the MacBook on power. For closed-lid use, connect a supported external display, keyboard and mouse or trackpad. Check once at home that Duo Remote shows that external desktop with the lid closed. A power-only dock can leave the Mac without an active display. [Apple’s closed-display guidance](https://support.apple.com/en-us/102501)
2. In **System Settings → Battery → Options**, enable **Prevent automatic sleeping on power adapter when the display is off**. Keep your usual display sleep and lock timers. Leave Tailscale running and the companion sharing. To start the companion automatically after signing in, add the installed copy to **General → Login Items & Extensions → Open at Login**. [Mac sleep settings](https://support.apple.com/guide/mac-help/mchle41a6ccd/mac) · [Login items](https://support.apple.com/guide/mac-help/mh15189/mac)
3. From cellular, connect to the saved Tailscale address. If the Mac is reachable and its screen is dark, tap **Wake display** on the Duo. The companion asks macOS to wake the display and resumes capture when the desktop is available. Both apps need this update for the button. [Apple’s display-wake API](https://developer.apple.com/documentation/iokit/1557127-iopmassertiondeclareuseractivity)
4. If the Duo reports that the Mac is locked, macOS requires an unlock. The pairing key authorizes Duo Remote and cannot unlock the Mac. If you need to sign in from away, one option is to set up macOS **Screen Sharing** for your user and test an iPhone client such as **Screens** over your tailnet before leaving. In Screens, use **Standard** screen sharing and **Mac User** authentication to access the existing desktop. Unlock it there, then return to Duo Remote. [Mac Screen Sharing setup](https://support.apple.com/en-sg/guide/mac-help/mh14066/mac) · [Screens authentication](https://help.edovia.com/en/screens-5/getting-started/authentication) · [Standard screen sharing](https://help.edovia.com/en-GB/screens-5/troubleshooting/high-performance-black-display)

**If the whole Mac sleeps**, the companion and Tailscale on that Mac cannot process the phone’s request. For true remote wake, a reachable device at home must send the wake request on the Mac’s local network. A router can fill that role if its firmware supports private remote access and local Wake-on-LAN. A supported, wake-capable Ethernet connection is the more predictable setup. Mac wake over Wi-Fi depends on the hardware and network. Turning on **Wake for network access** alone does not establish a cellular wake path. [Tailscale’s Wake-on-LAN guide](https://tailscale.com/blog/wake-on-lan-tailscale-upsnap) · [Apple’s network wake settings](https://support.apple.com/en-sg/guide/mac-help/mh27905/mac)

### Cellular display-wake checklist

Try this once while you’re beside the MacBook so you can see the monitor and unlock it if needed.

1. Leave the MacBook plugged in with its external display connected, Mac Companion sharing, and Tailscale on both devices. Keep the computer awake on power.
2. Turn off Wi-Fi **on the Duo only**. In Duo Remote, connect to the Mac’s Tailscale address and confirm you can see and control the desktop over cellular.
3. Fold the Duo. On the Mac, run `pmset displaysleepnow` in Terminal to put just the display to sleep. Once it goes dark, leave the Mac keyboard and mouse alone.
4. Unfold the Duo. When it reconnects, tap **Wake display** and give the monitor about ten seconds to wake. If the Duo reports that the Mac is locked, unlock it through macOS. Once the desktop returns, scroll a window from the Duo to confirm control. You can now turn phone Wi-Fi back on.

If the phone cannot reconnect, check the Mac’s power and Tailscale connection. **Wake display** requires a reachable companion. A Mac put to sleep from the Apple menu requires a separate network-wake setup.

## Controls

**Tablet** is the default in both open layouts. Swipe a document to scroll it, or rest your finger on a title bar for about half a second, then move to drag the window. Choose **Desktop touch → Pointer** in connection settings for immediate one-finger dragging. The app remembers your choice.

| On the desktop image | Tablet | Pointer |
| --- | --- | --- |
| Tap or double-tap | Click or double-click at your finger | Same |
| One-finger swipe | Scroll the Mac content where the swipe began | Drag a window or select text |
| Hold still, then move | Drag a window or select text | Drag a window or select text |
| Tap with two fingers | Right-click | Same |
| Slide two fingers together | At Fit, scroll the Mac. When zoomed, pan the phone’s view | Scroll the Mac at either zoom level |
| Pinch | Zoom around your fingers and reposition the view, up to 4× | Same |
| Tap **Fit** | Show the whole desktop | Same |

Touches starting in a black margin are ignored. In laptop pose, zoom affects only the desktop pane. The lower trackpad moves the pointer relative to its current position. Tap to click, double-tap to double-click, use two fingers to right-click or scroll, and hold a finger still before moving to drag. Changing layout, folding the phone or leaving the app releases held input.

**Three-finger navigation** works on the desktop image in either touch mode and on the lower trackpad with either keyboard. Place three fingertips together on one surface, then swipe. Lift all three before the next swipe.

| Swipe | What opens on the Mac |
| --- | --- |
| Left | The next Space or full-screen app to the right |
| Right | The previous Space or full-screen app to the left |
| Up | Mission Control |
| Down | App Exposé, showing windows of the current app |

Each swipe triggers one macOS keyboard shortcut. To try horizontal swipes, open a second Space or put an app in full screen. If a swipe has no effect, check **System Settings → Keyboard → Keyboard Shortcuts → Mission Control**. The companion uses the standard **Control–arrow** bindings. Update both apps for navigation. [Apple’s guide to Spaces](https://support.apple.com/guide/mac-help/work-in-multiple-spaces-mh14112/mac) · [Mac gestures](https://support.apple.com/en-us/102482)

**Mobile** is the default keyboard. Tap **123** for numbers and symbols. **MacBook** provides a US ANSI layout with dual legends, six staggered rows, hardware controls and inverted-T arrows. Tap **fn** to switch between hardware controls and F1–F12. Use the round key at the top right for connection and layout settings. The keyboard choice persists. Tap a modifier followed by a letter for shortcuts such as ⌘C. A plain printable key sends once on finger-down. A shortcut or hardware action fires when you lift inside the key.

In full-screen book view, tap a text field on the Mac, then use the keyboard button on the Duo to bring up the iPhone system keyboard. Return, Backspace, and committed composed text go to the Mac. The sliders button opens connection settings. Direct touch requires the updated companion. Existing pairings work across this update.

For this personal build, the Mac companion checks for macOS’s private DisplayServices brightness functions at runtime and uses them on an adjustable built-in panel. It falls back to sending ordinary brightness keys when the API is unavailable. Future macOS updates can change this behavior. The native key events alone did not adjust the test MacBook’s panel.

The hinge determines the layout on the inner screen, including when open flat. A horizontal crease gives you the laptop layout. A vertical crease gives you the full-screen desktop. Switching between them keeps the stream connected. Folding pauses the stream. The app requests an orientation lock while closed and draws the lid relative to the outer panel, with the camera at bottom right. On unfolding, the root window draws black, releases its orientation lock and resumes the session. The desktop and keyboard appear once the hinge settles and the system’s reported rotation duration has elapsed. [Apple’s Duo guide](https://developer.apple.com/iphone-duo/prepare/)

## Troubleshooting

- **No nearby Mac:** Check that sharing is on, both devices allow Local Network, and the network permits peer traffic. Try **Address** with an address from the companion. For cellular, connect Tailscale on both devices and use the Tailscale address.
- **Connected with a blank desktop:** Follow the message on the phone. Use **Wake display** for a sleeping display or unlock a locked Mac through macOS. If the desktop is available, check Screen Recording permission for the running copy of Mac Companion and use **Retry screen capture** in its menu.
- **Video works but input doesn’t:** Check Accessibility for the same app copy. If System Settings shows the grant enabled and the companion still shows **Allow…**, quit and reopen the companion from the same location. This was necessary on the test Mac after the first grant. The host accepts controls while actively sharing the signed-in session.
- **Pairing fails:** Copy the current key again. After replacing the key on the Mac, use **Forget Mac** on the Duo and pair again.
- **Video pauses on a weak connection:** Capture targets up to 60 fps with a 1,600-pixel longest edge. The host reserves capacity before encoding and retains the newest raw image while all four frame slots are occupied. A decoder recovery request produces one fresh keyframe. Tailscale routes and cellular latency vary. [Tailscale connection types](https://tailscale.com/docs/reference/connection-types)

## Verify a build

```sh
xcodebuild -project DuoRemote.xcodeproj -scheme 'Mac Companion' -destination 'platform=macOS,arch=arm64' build
xcodebuild -project DuoRemote.xcodeproj -scheme 'Duo Remote' -destination 'platform=iOS Simulator,name=iPhone Duo' build
./Scripts/test.sh
```

The checks exercise keyboard timing, Tablet and Pointer gestures, zoomed coordinates, Mac input, hardware H.264 and the encrypted session under backpressure. Wake checks cover older app versions, rejection before pairing, ordered wake replies, and capture and input gating for display sleep, system sleep and lock. They use synthetic video and an isolated pairing key. The input test inspects generated events without sending keystrokes or changing the test Mac’s brightness or volume.

### Three-finger navigation — November 23, 2026

On the physical Duo and paired MacBook, a three-finger swipe up on the live desktop opened Mission Control. A sideways three-finger swipe on the lower trackpad switched Spaces. Automated checks covered all four directions, staggered contacts, cancellation, and delivery over the encrypted connection. The Mac input tests checked the generated Control–arrow events. App Exposé was verified at the event level.

### Tablet gestures and display wake — November 23, 2026

The signed Release builds installed on the MacBook and physical Duo and reconnected with the existing pairing. In the Duo simulator, tapping **Wake display** sent the request over the paired connection. The app showed the test host’s waking, locked and unavailable states and displayed its next H.264 frame. An immediate one-finger swipe sent scroll events and a hold-then-swipe sent a drag. Switching to Pointer, relaunching and making the same quick swipe produced a drag. Switching back to Tablet and relaunching restored scrolling. Both relaunches reconnected automatically.

An isolated companion test simulated display sleep, wake, lock and unlock to verify that the listener stayed reachable, held input was released and desktop sharing resumed after unlock. The physical Mac display stayed on during testing.

The test MacBook connected to its router over Wi-Fi. Its Wi-Fi adapter reported wireless wake support. Automatic system sleep on power was already disabled, network wake was off, and a local Bonjour check saw no advertised sleep proxy. Waking a dark monitor over cellular and waking the computer from full sleep remain unverified on this setup.

### Touch and fold update

The Release simulator build exercised closed cold launch, a book-style unfold into the full-width desktop, a laptop-style unfold into the split view, and closing from either layout. In both open layouts, taps, double-clicks, dragging, pinch and **Fit** reached the streaming test fixture. UIKit keyboard tests verified that a printable key sends once on first contact, a shortcut can be cancelled by sliding off, and overlapping letter presses both register. System keyboard checks covered Return, Backspace, emoji, and committed marked text.

During development, two inner-display recordings checked the opening transition on the simulator. Across 61 frames from a laptop-style unfold and 108 frames from a book-style unfold followed by a quarter-turn, the first visible keyboard was already upright. A wired recording on the physical Duo with Rotation Lock off caught the closed lid turning through 180°. UIKit called its completion handler about 4 ms into an advertised 600 ms rotation. The updated window tracks that duration across the fold. A simulator upgrade from the previous SwiftUI release also verified reopening the deck, dismissing settings on fold and resuming the app. The installed phone update retained its pairing.

With the updated app on the physical Duo and system Rotation Lock **off**, the owner closed and reopened it twice at their normal pace. The desktop and keyboard appeared upright both times. The USB recording covered one of those handoffs and showed a black inner display followed by the upright desktop and deck.

On the physical Duo in laptop pose, all four calibration targets landed within 1.63 Mac points at **Fit** and 0.72 points after zooming. Both endpoints of a diagonal drag after zooming landed within 0.66 points.

The physical book-view accuracy check requires turning the Duo by hand. Asking XCTest to rotate it left the actual hinge in laptop pose. To check the opening animation on hardware, close and reopen it directly into laptop pose once with system Rotation Lock on and once with it off. Watch the first frame containing keys.

On the physical Duo, tapping the editor on the upper display and typing on the lower keyboard edited the Mac document. For a repeatable timing check, XCTest tapped the G key on the Duo while the disposable Mac editor changed a visible character. The phone sampled its renderer every 8.3 ms. All 12 taps matched on each route. During the cellular test the Duo reported a cellular connection with Wi-Fi off and connected to the Mac’s Tailscale address. The earlier baseline used hand-operated taps. These measurements end at the changed image in the renderer and exclude physical panel scanout.

| Route | Earlier finger-down median | Updated finger-down median (range) | Updated activation-to-image median |
| --- | ---: | ---: | ---: |
| Locally discovered Mac on home Wi-Fi | 158 ms | **72.7 ms** (61.4–98.0) | 50.7 ms |
| Tailscale over cellular | 221 ms | **124.2 ms** (95.9–213.7) | 104.7 ms |

To measure the effect of encoder backpressure alone, a loopback test supplied 120 moving images over two seconds with a 90 ms delayed acknowledgement and 28 ms delayed callback. Across two runs per build, the old pipeline encoded 103–104 frames and delivered 64, including 31 keyframes. The updated pipeline encoded and delivered 63 frames, including three keyframes. The 95th-percentile gap between received frames went from **97–98 ms to 60–63 ms**. With no injected delay it was 19–20 ms on both builds. This test used a synthetic 320 × 180 image over local TLS.

On the physical Duo, a three-second contact replay for each gesture exercised the production touch and trackpad handlers against a real Mac window and scroll view. Both motion runs used the saved Tailscale address. The phone sampled changes in the displayed desktop. Median frame gaps were 16.7–16.8 ms.

| Gesture | Wi-Fi gaps | Wi-Fi 95th percentile | Cellular gaps | Cellular 95th percentile |
| --- | ---: | ---: | ---: | ---: |
| Direct window drag | 131 | 49.7 ms | 120 | 83.2 ms |
| Trackpad window drag | 136 | 33.4 ms | 108 | 83.3 ms |
| Direct two-finger scroll | 134 | 41.7 ms | 115 | 83.3 ms |
| Trackpad two-finger scroll | 127 | 74.3 ms | 118 | 83.3 ms |

A separate hand-operated Wi-Fi run recorded 255 changed-image intervals during trackpad drags and 143 during trackpad scrolling. Median gaps were 16.7 ms for both, with 95th-percentile gaps of 83.3 ms and 50.0 ms respectively. A pause in finger or content movement can contribute to the gap between visibly different frames.

On cellular, 19% of offered capture frames arrived while all four encoder or network slots were occupied. Repeating the motion test with a 3 Mbps encoder target gave 83–100 ms 95th-percentile frame gaps and 22% occupancy at capacity. Both runs used about 1 Mbps for this desktop. The lower-target run had a faster typing median (102.5 ms for 12 taps), but it did not improve motion consistently. The shipped encoder keeps the original target of up to 8 Mbps.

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
