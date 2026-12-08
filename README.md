# <img src="Phone/Assets.xcassets/AppIcon.appiconset/iphone-duo-macbook-mini.png" width="48" align="middle" alt="iPhone Duo MacBook Mini app icon"> iPhone Duo MacBook Mini

iPhone Duo MacBook Mini lets you use your Mac from an iPhone Duo. Open it like a laptop, tap a text field on the upper screen, and type on the keyboard below. **Mac Companion** streams the built-in screen or the main docked display, including the cursor, at up to 60 fps over an encrypted connection. Apps run and audio plays on the Mac.

[Install and pair](#installation) · [Usage guide](#usage-guide) · [Troubleshooting](#troubleshooting)

## Features

**Two keyboard layouts.** Use Mobile for thumb typing, or switch to the MacBook replica for familiar shortcuts, MacBook display brightness, volume, and playback. Both have a trackpad below the keys.

<p>
  <a href="Docs/guide/mobile-keyboard.jpg"><img src="Docs/guide/mobile-keyboard.jpg" width="405" alt="Duo in laptop pose with the Mac desktop above the Mobile keyboard and trackpad"></a>
  <a href="Docs/guide/macbook-keyboard.jpg"><img src="Docs/guide/macbook-keyboard.jpg" width="405" alt="The same Duo with a black US ANSI keyboard and trackpad set into a silver deck"></a>
</p>

**A desktop you can touch.** Open the Duo like a book to use the whole inner screen. Tap, swipe, or pinch directly on your Mac apps. Fold the Duo and the cover becomes a silver MacBook lid.

<p>
  <a href="Docs/guide/touch-desktop.jpg"><img src="Docs/guide/touch-desktop.jpg" width="405" alt="Unfolded Duo showing the touch desktop across its inner display"></a>
  <a href="Docs/guide/closed-lid.jpg"><img src="Docs/guide/closed-lid.jpg" width="405" alt="Folded Duo in landscape showing the silver lid, glowing Apple logo, and camera at bottom right"></a>
</p>

**Remote access.** Pair on home Wi-Fi, reconnect over cellular with Tailscale, and unlock your awake Mac to return to the same desktop.

<p>
  <a href="Docs/guide/connect.jpg"><img src="Docs/guide/connect.jpg" width="405" alt="Connect to Mac with the Address tab, a saved Mac, and controls for keyboard layout and desktop touch"></a>
  <a href="Docs/guide/unlock.jpg"><img src="Docs/guide/unlock.jpg" width="405" alt="An Unlock Mac button on the upper screen of the Duo, above the replica keyboard"></a>
</p>

The screenshots show iPhone Duo MacBook Mini running in the iPhone Duo simulator with a sample Mac desktop. Select an image for a closer look.

## Installation

You’ll need an Apple silicon MacBook running macOS 26 or later, an iPhone Duo running iOS 27.1 or later, Xcode 27.2, and an Apple Account.

1. On the Mac, choose **Code → Download ZIP** on GitHub, unzip it, and open `iPhone Duo MacBook Mini.xcodeproj`. You can also clone it in Terminal. To work on your own copy, choose **Fork** on GitHub and use your fork’s clone URL in the command below.

   ```sh
   git clone https://github.com/edmund-io/iphone-duo-macbook-mini.git
   cd iphone-duo-macbook-mini
   open "iPhone Duo MacBook Mini.xcodeproj"
   ```

2. **Sign both apps.** Sign in under **Xcode → Settings → Apple Accounts**. Select the project, then open **Signing & Capabilities** for each target (`iPhone Duo MacBook Mini` and `MacCompanion`). Select your team and give each target a unique bundle identifier. A free Personal Team works. Rebuild the phone app every seven days to renew its profile. [Personal signing](https://developer.apple.com/help/account/basics/about-your-developer-account/)
3. **Install Mac Companion.** Select the **Mac Companion** scheme and **My Mac**, then choose **Product → Build**. Under **Products**, right-click **MacCompanion.app → Show in Finder**. Copy it to **Applications**, launch that copy, and click its laptop icon in the menu bar. Grant **Screen Recording** for video and **Accessibility** for input. Quit and reopen if prompted.
4. **Install iPhone Duo MacBook Mini.** Connect the unlocked Duo by USB and trust the Mac if prompted. In Xcode, select the **iPhone Duo MacBook Mini** scheme, choose the Duo, and press **Run**. If prompted, enable **Settings → Privacy & Security → Developer Mode** on the Duo, restart, confirm, and run again. [Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)
5. **Pair on Wi-Fi.** Put both devices on the same Wi-Fi and allow **Local Network** when prompted. Click **Show pairing key** in the Mac menu. On the unfolded Duo, tap **Choose Mac → Nearby**, select your Mac, enter the key, and tap **Connect**. The Duo remembers the pairing.

To start the companion after each sign-in, add the Applications copy under **System Settings → General → Login Items & Extensions → Open at Login**.

## Usage guide

**Type on the Mac.** With the crease horizontal, tap a Mac text field on the upper screen. On the lower deck, tap **123** for symbols or choose **MacBook** for the US ANSI layout. Tap **⌘**, then **C**, to copy. On the replica, tap **fn** for F1–F12. With the crease vertical, tap the text field and then the Duo’s keyboard icon. Folding pauses the stream. Unfold to resume.

Direct touch starts in **Tablet** mode. Choose **Pointer** in connection settings if you prefer to drag immediately with one finger.

| On the desktop | Gesture |
| --- | --- |
| Click, double-click, right-click | Tap, double-tap, or tap with two fingers. |
| Scroll or drag in **Tablet** mode | Swipe with one finger to scroll. Hold briefly, then move to drag or select text. |
| Drag in **Pointer** mode | Drag immediately with one finger. Scroll with two. |
| Zoom and pan | Pinch to zoom. In Tablet mode, slide two fingers to pan the zoomed view. Tap **Fit** to see the whole desktop. |
| Navigate macOS | Swipe three fingers sideways to switch Spaces, up for Mission Control, or down for App Exposé. These also work on the lower trackpad. |

<details>
<summary>See pinch-to-zoom and the iPhone keyboard in book view</summary>

<p>
  <a href="Docs/guide/zoom.jpg"><img src="Docs/guide/zoom.jpg" width="405" alt="A magnified Mac document with the Fit control in the upper left"></a>
  <a href="Docs/guide/typing.jpg"><img src="Docs/guide/typing.jpg" width="405" alt="The iPhone system keyboard open below the Mac document in book view"></a>
</p>

</details>

**Use the trackpad.** Slide one finger to move the pointer, tap to click, or hold then move to drag. Double-tap to double-click. Use two fingers to scroll or tap with two to right-click.

**Manage the session.** Open settings with the laptop button on the Mobile deck, the round top-right key on the MacBook deck, or the sliders in full-screen view. Choose **Desktop touch**, **Reconnect**, **End remote session**, or **Forget Mac**. On the Mac, **Stop sharing** disconnects the Duo.

### Connect over cellular

1. Keep the Mac plugged in, signed in, awake, and running Mac Companion. In **System Settings → Battery → Options**, enable **Prevent automatic sleeping on power adapter when the display is off**. For closed-lid use, connect an external display, keyboard, and mouse or trackpad. Check that the Duo shows the external desktop before leaving home. [Mac sleep settings](https://support.apple.com/guide/mac-help/mchle41a6ccd/mac) · [Using an external display](https://support.apple.com/en-us/102501)
2. Install Tailscale on both devices and connect them to the same Tailscale network. On the Duo, open connection settings, choose **Address**, enter the Mac’s Tailscale IP or full MagicDNS name, and tap **Connect**. Leave the pairing key blank to reuse the saved key. If your Tailscale network restricts access, allow TCP **49732** from the Duo to the Mac. [Tailscale quickstart](https://tailscale.com/docs/how-to/quickstart)

### Unlock an awake Mac

On the Mac, enable **System Settings → General → Sharing → Screen Sharing**. Open its info button, choose **Only these users**, and allow the account that owns your open desktop. When iPhone Duo MacBook Mini shows **Mac is locked**, tap **Unlock Mac** and enter that account’s name and password. Only the account name is saved. If macOS asks again, tap its password field, tap **Show keyboard**, enter the password, and press Return. Your usual Duo controls return when the desktop unlocks. [Apple’s Screen Sharing guide](https://support.apple.com/guide/mac-help/mh11848/mac)

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Mac missing from **Nearby** | Start sharing in the Mac menu. Check Local Network permission on both devices and that the Wi-Fi allows devices to reach each other. Try **Address** with an IP from **Connection addresses** in the Mac menu. |
| Pairing key rejected | Use the current key from the Mac menu. If you replaced it, tap **Forget Mac** and pair again. |
| Desktop blank or input unresponsive | In the Mac menu, check **Screen Recording** for video and **Accessibility** for input. Grant access to the copy in Applications, reopen it, then click **Retry screen capture** if offered. |
| Mac unavailable away from home | Check Tailscale on both devices. **Wake display** can wake a monitor while the Mac is awake. A Wi-Fi MacBook put into system sleep must wake at home before it can accept a connection. |
| Three-finger swipes do nothing | For horizontal swipes, open a second Space. Under **System Settings → Keyboard → Keyboard Shortcuts → Mission Control**, enable the standard Control–arrow shortcuts. |

<details>
<summary>The Mac relocks when I switch apps or end a remote unlock session</summary>

macOS can restore the lock when a Screen Sharing session ends. To leave your desktop unlocked after disconnecting, first record the current setting in Terminal on the Mac. “Does not exist” means it is unset.

```sh
defaults read /Library/Preferences/com.apple.RemoteManagement RestoreMachineState
```

An administrator can then apply this **Mac-wide** preference. Start a fresh unlock session to use it. It affects every Screen Sharing client. Manual and idle locking still apply. [Screen Sharing session restoration](https://help.edovia.com/en/screens-5/troubleshooting/log-in-twice-mac/)

```sh
sudo defaults write /Library/Preferences/com.apple.RemoteManagement RestoreMachineState -bool false
```

To undo the change, run the following **only if the key was originally unset**. If it already existed, use the write command above with its original Boolean value (`true` for `1`, `false` for `0`).

```sh
sudo defaults delete /Library/Preferences/com.apple.RemoteManagement RestoreMachineState
```

</details>

## License

The project uses the [MIT License](LICENSE). Bundled dependencies have their own [third-party notices](Phone/ThirdPartyNotices.txt).
