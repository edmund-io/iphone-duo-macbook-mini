#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build_dir=$(mktemp -d "${TMPDIR:-/tmp}/duomac-checks.XXXXXX")
trap 'rm -rf "$build_dir"' EXIT

xcrun swiftc Shared/RemoteMessage.swift Phone/ThreeFingerSwipe.swift Phone/GestureEngine.swift Phone/KeyboardKeys.swift \
    Tests/DeckCheck.swift -o "$build_dir/deck"
"$build_dir/deck"
xcrun swiftc Shared/RemoteMessage.swift Phone/ThreeFingerSwipe.swift Phone/DesktopGestures.swift Tests/DesktopTouchCheck.swift \
    -o "$build_dir/touch"
"$build_dir/touch"
xcrun swiftc Shared/RemoteMessage.swift Mac/DisplayBrightness.swift Mac/MacInput.swift Tests/MacInputCheck.swift \
    -o "$build_dir/input"
"$build_dir/input"
xcrun swiftc -O Shared/H264Packet.swift Mac/H264Encoder.swift Tests/SyntheticVideo.swift \
    Tests/VideoCodecCheck.swift -o "$build_dir/video"
"$build_dir/video"
xcrun swiftc -O Shared/*.swift Mac/HostTransport.swift Mac/H264Encoder.swift Mac/DesktopCapture.swift \
    Mac/MacInput.swift Mac/DisplayBrightness.swift Mac/DisplayWake.swift Mac/ConsoleUnlockRelay.swift \
    Tests/SyntheticVideo.swift Tests/SessionCheck.swift Tests/UnlockPipeCheck.swift -o "$build_dir/session"
"$build_dir/session"
