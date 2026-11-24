# iPhone Duo MacBook Remote

<img src="Phone/Assets.xcassets/AppIcon.appiconset/duo-remote.png" width="96" alt="Half-open silver Duo with a MacBook keyboard and trackpad on the lower screen">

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
3. Choose the **Mac Companion** scheme, select **My Mac**, and press **Run**. Open its laptop icon in the menu bar. Allow **Screen Recording** for video and **Accessibility** for input. If macOS offers **Quit & Reopen**, use it. Allow **Local Network** if prompted. The companion streams the unlocked desktop. For remote unlock, also set up macOS Screen Sharing as described below.
4. Choose **Duo Remote**, select your unlocked Duo, and press **Run**. Enable **Developer Mode** on the phone if Xcode asks. You can also run the iPhone Duo simulator to explore the layout and simulated poses.
5. Put the devices on the same Wi-Fi and unfold the phone. Tap **Choose Mac**, select the nearby Mac, and enter the key from **Show pairing key** or **Copy key** in the companion. Allow Local Network on the Duo. Tap **Connect**. The desktop appears above the controls.
6. Subsequent sessions use the remembered pairing. Open settings using the laptop button on the Mobile deck, the round top-right key on the MacBook deck, or the sliders button in book view. From there you can **Reconnect**, enter an address, or **Forget Mac**. **Stop sharing** on the Mac immediately closes the connection. Replacing the key invalidates the previous pairing.

To keep the Mac companion running after quitting Xcode, copy the signed Mac app from Xcode’s Products folder to a stable Applications folder and launch that copy. Run one copy at a time. Its **Show app in Finder** action helps identify the exact copy to allow in Privacy & Security. To launch it after each sign-in, add that copy to **General → Login Items & Extensions → Open at Login**. [Mac login items](https://support.apple.com/guide/mac-help/mh15189/mac)

## Connect away from home

Pair on home Wi-Fi first. Sign in to Tailscale on both devices. On the Duo, open **Connect to Mac → Address**, enter the Mac’s Tailscale IP or full MagicDNS name, then tap **Connect** using the saved pairing. Duo Remote uses TCP `49732` for video, input and in-app unlock. Allow that port from your Duo to the companion if your tailnet restricts access. [Tailscale quickstart](https://tailscale.com/docs/how-to/quickstart)

### Leave a Wi-Fi MacBook ready for cellular access

1. Leave the MacBook signed in, plugged in and connected to home Wi-Fi, with Tailscale running and Mac Companion sharing. For closed-lid use, connect a supported external display, keyboard and mouse or trackpad. Confirm that Duo Remote shows the desktop with the lid closed. [Apple’s closed-display guidance](https://support.apple.com/en-us/102501)
2. In **System Settings → Battery → Options**, enable **Prevent automatic sleeping on power adapter when the display is off**. Keep your usual display and lock timers. **Wake display** wakes a monitor attached to an awake Mac. Choosing **Sleep** from the Apple menu makes this Wi-Fi MacBook unreachable from cellular until the computer wakes. [Mac sleep settings](https://support.apple.com/guide/mac-help/mchle41a6ccd/mac)
3. For remote unlock, turn on **System Settings → General → Sharing → Screen Sharing**. Open its info button, choose **Only these users**, and allow the account already signed in on the Mac. [Apple’s Screen Sharing setup](https://support.apple.com/en-au/guide/mac-help/mh11848/mac)

### Unlock an awake Mac

When Duo Remote shows **Mac is locked**, tap **Unlock Mac** and sign in with the Mac account that owns your open desktop. If macOS presents its lock screen a second time, tap its password field, tap **Show keyboard**, enter your password, and press Return. Your usual Duo keyboard and trackpad return when the companion has a fresh frame from the unlocked desktop. Update both apps if the button is missing. The existing pairing works in either update order.

The Duo remembers the account name for this Mac. You enter your password when the Mac is locked. **Forget Mac** clears the saved username and pairing. The built-in client uses the existing encrypted connection to reach Screen Sharing on the Mac’s loopback address. At home or on cellular, the phone only needs access to the companion’s port. Screens by Edovia is a separate, optional app. [Native Screen Sharing client](https://github.com/kitknox/rootshell-vnc/tree/v0.1.51)

### Keep the Mac unlocked when you switch apps

By default, if the Mac was locked when Screen Sharing connected, macOS can restore that lock when the connection closes. To leave the unlocked desktop available after switching apps, folding the Duo, losing the network or tapping **End remote session**, set this preference once on the Mac. It applies to all Screen Sharing clients on that Mac. Manual locking and the Mac’s idle-lock settings still apply. [Screen Sharing session restoration](https://help.edovia.com/en/screens-5/troubleshooting/log-in-twice-mac/)

In Terminal on the Mac, first check the current value for rollback. A “does not exist” result means the key is unset.

```sh
defaults read /Library/Preferences/com.apple.RemoteManagement RestoreMachineState
```

Apply the setting with a Mac administrator account. The readback should print `0`.

```sh
sudo defaults write /Library/Preferences/com.apple.RemoteManagement RestoreMachineState -bool false
defaults read /Library/Preferences/com.apple.RemoteManagement RestoreMachineState
```

Start a fresh remote unlock session to test it. If the Mac still relocks immediately, check the readback and repeat before the Mac’s idle-lock timer expires.

On this MacBook the key was originally unset. To roll back to that state, remove just the key. If another Mac had an explicit value, restore its original Boolean value instead.

```sh
sudo defaults delete /Library/Preferences/com.apple.RemoteManagement RestoreMachineState
```

<a id="cellular-display-wake-checklist"></a>

### Check remote unlock on your devices

1. Start with the Mac awake and unlocked. Open a test document and connect on home Wi-Fi. Switch to another Duo app and return. You should be able to edit the document when the desktop reappears.
2. While connected, press **Control–Command–Q** on the Mac. The stream and input should pause and **Mac is locked** should appear. Tap **Unlock Mac**, sign in and type into the same document.
3. With the preference set to `false`, switch to another Duo app for at least a minute, within the Mac’s idle-lock interval. Return and type again. Repeat from step 2 to test folding and reopening the Duo. Repeat once more for **End remote session → Reconnect**. Each time, the still-unlocked desktop should resume without a password prompt.
4. Turn off Wi-Fi **on the Duo only** and connect through the Mac’s saved Tailscale address. Repeat step 2, interrupt the phone’s cellular connection briefly, restore it, reconnect and edit the same document.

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

### In-app unlock — November 24, 2026

With `RestoreMachineState` set to `false` on the MacBook running macOS 26.6.2, switching away from an already-unlocked desktop left it unlocked. Pressing **Control–Command–Q** while connected paused the desktop and showed **Unlock Mac** on the Duo. After signing in, the owner saved a TextEdit edit. The Duo then spent 71 seconds in Settings. The Mac stayed unlocked throughout, and the owner edited the same document on return. Folding and reopening the Duo and using **End remote session → Reconnect** each allowed another saved edit without a second Mac sign-in. On cellular through Tailscale, the owner also reported reconnecting after an Airplane Mode interruption without a password prompt. The cellular edit was saved in that same document.

The original checks used the Mac’s default Screen Sharing restoration behavior. On the physical Duo and MacBook, the owner unlocked the Mac and used Duo Remote’s usual deck to edit the same open TextEdit document on home Wi-Fi and over cellular through Tailscale. The file contained both edits from each route. On Wi-Fi the owner reported completing the five-minute edit and seeing the Mac relock after **End remote session**. On cellular the connection briefly dropped during the hold. A fresh sign-in from a confirmed locked state restored editing in the same file. The owner observed relocking on End there as well. An uninterrupted five-minute cellular hold remains unverified.

The encrypted loopback checks exercise a refused Screen Sharing service, ordered traffic in both directions, bounded buffering, cancellation and disconnection. In a Duo simulator, an older companion kept the saved pairing and showed the existing lock message. A compatible locked companion offered **Unlock Mac**. Cancelling the form opened no Screen Sharing connection. A disabled service showed the Mac setup instructions. A test service offering only a legacy sign-in method was rejected before credentials were sent. A simulated wrong-password result returned the form to a retryable state. With a simulated successful login and a fresh H.264 frame, tapping the desktop delivered input. Ending the session disconnected both channels and left reconnection to the user. Folding closed the sign-in connection.

### Three-finger navigation — November 23, 2026

On the physical Duo and paired MacBook, a three-finger swipe up on the live desktop opened Mission Control. A sideways three-finger swipe on the lower trackpad switched Spaces. Automated checks covered all four directions, staggered contacts, cancellation, and delivery over the encrypted connection. The Mac input tests checked the generated Control–arrow events. App Exposé was verified at the event level.

### Tablet gestures and display wake — November 23, 2026

The signed Release builds installed on the MacBook and physical Duo and reconnected with the existing pairing. In the Duo simulator, tapping **Wake display** sent the request over the paired connection. The app showed the test host’s waking, locked and unavailable states and displayed its next H.264 frame. An immediate one-finger swipe sent scroll events and a hold-then-swipe sent a drag. Switching to Pointer, relaunching and making the same quick swipe produced a drag. Switching back to Tablet and relaunching restored scrolling. Both relaunches reconnected automatically.

An isolated companion test simulated display sleep, wake, lock and unlock to verify that the listener stayed reachable, held input was released and desktop sharing resumed after unlock. The physical Mac display stayed on during testing.

In a Duo simulator with a test Mac, connecting to a locked session showed **Mac is locked**. After switching to another app, the fixture simulated an unlock and dropped the connection. Returning to Duo Remote automatically reconnected with the saved key, showed a fresh desktop frame and delivered a click. A separate display-sleep check showed **Wake display** only while the display was asleep.

On the physical Wi-Fi MacBook, manually putting the computer to sleep on AC made it unreachable from cellular. Waking just the display was left for a separate hardware check.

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
