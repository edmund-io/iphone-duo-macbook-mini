# iPhone Duo MacBook remote

A personal remote desktop for a MacBook and iPhone Duo. The goal is to see the Mac desktop above the fold and use a keyboard and trackpad below it. A small Mac menu-bar companion will share the display and receive input. The closed Duo will show a silver laptop lid.

## Run the scaffold

The first commit builds and launches both app shells. The iPhone shows the app name and the Mac displays a laptop icon in its menu bar. Pairing, video and controls arrive in the next implementation commit.

1. Clone this private repository and open `DuoRemote.xcodeproj` in Xcode 27.2.
2. Choose the **Mac Companion** scheme and **My Mac**, then press **Run**. Use the laptop icon in the menu bar to quit. The Mac target requires macOS 26 or later.
3. Choose **Duo Remote** and an **iPhone Duo** simulator running iOS 27.1 or later, then press **Run**.
4. For a physical Duo, enable Developer Mode, select your phone as the run destination, and choose your development team in the target’s **Signing & Capabilities** settings. A free Xcode Personal Team can install for personal testing and requires periodic re-signing.
