# PS5 Audio Relay

Native SwiftUI iPadOS 17+ app, using TP Play's C bridge and Chiaki/chiaki-ng's
Remote Play protocol. The Windows PC is only needed for development and initial
sideloading setup. Game audio travels from PS5 to iPad directly over the LAN.

## Build on Windows using GitHub Actions

The `Build native iPadOS IPA` workflow uses a standard macOS runner. Public
repositories have free standard GitHub-hosted runner minutes:
https://docs.github.com/en/actions/concepts/billing-and-usage

Open the repository's Actions tab, select the build, and download the
`PS5AudioRelay-unsigned` artifact. Extract the ZIP to obtain
`PS5AudioRelay-unsigned.ipa`. It contains a real arm64 iPad application, but must
be personally signed before iPadOS will run it. No Apple credentials or signing
certificates belong in GitHub Actions. This workflow does not purchase services.

On a Mac, install `cmake ninja protobuf xcodegen` with Homebrew and run
`bash scripts/build-ipa.sh`. Dependencies are fetched at upstream revisions.
The build uses Apple's Xcode SDK. Windows cannot compile this app with the
official Apple SDK locally.

## Free installation with SideStore

Follow the current official guide, since device requirements can change:
https://docs.sidestore.io/docs/installation/prerequisites.html
https://docs.sidestore.io/docs/installation/install

1. Use the Windows setup in SideStore's guide to install SideStore on the iPad.
   Complete device trust, pairing and Apple Account authentication yourself.
   Enable Developer Mode when requested. Do not share your password, pairing
   file, private keys or authentication codes in this repository or chat.
2. Complete the guide's on-device VPN and initial refresh setup.
3. Transfer the unsigned IPA to Files on the iPad. Open SideStore, use its app
   import (+) button, and select the IPA. SideStore signs it with your account.
4. Refresh before the seven-day expiry. A free Apple Account normally permits
   three active sideloaded apps, including SideStore. SideStore can refresh
   without a continuously running PC once initial setup is complete.

Official limits and refresh details: https://docs.sidestore.io/docs/faq.html

Alternative: AltStore Classic has a Windows AltServer installer:
https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows
It also uses personal signing and periodic refresh. AltStore PAL is a separate
distribution system and is not the route for this development IPA.

## Link and listen

1. Put the iPad and PS5 on the same local network. Allow the app's Local Network
   permission. Keep the working secondary PSN account for Remote Play while
   playing on your main account.
2. Tap Find PS5. The app sends ordinary unicast Remote Play discovery requests
   to at most 254 addresses in the local Wi-Fi interface's current IPv4 /24,
   respecting narrower subnet masks. It does not continuously scan. On larger
   networks, isolated guest networks, IPv6-only LANs or a different subnet,
   use manual IP entry. The app omits Apple's restricted multicast entitlement
   so personal signing can remain feasible.
3. On PS5: Settings → System → Remote Play → Enable Remote Play and Link Device.
   Enter the link code in the app and your secondary account's Base64 numeric
   account ID. If needed, use the built-in Sony sign-in lookup. Sign in only on
   Sony's page and paste its final redirect URL into the app. Tokens are used
   transiently on the iPad; console keys are stored in device-only Keychain.
4. Tap Connect. Start at an 80 ms buffer. Try 120–160 ms if interruptions remain.
   Adaptive buffering adds 20 ms after underruns, capped at 250 ms. Lower the
   slider or reconnect to reduce the target after improving Wi-Fi conditions.
5. Pair the Samsung soundbar in iPad Settings → Bluetooth. The playback audio
   session follows the system route, including A2DP. No microphone permission
   or low-quality hands-free audio mode is used.
6. Try the iPad speakers first, then Bluetooth, then locking the screen. Keep
   your controller paired to the PS5. Remote Play login/session policy is still
   controlled by Sony and the console's accounts.

## Audio and resource behavior

The protocol implementation's `CHIAKI_VIDEO_DISABLED` flag discards video UDP
packets before parsing, reordering, FEC, decoding or rendering. No video decoder,
Metal renderer, FFmpeg, controller UI or microphone capture is in the app.
The flag does not prove the console stops transmitting video. The launch request
uses 360p/30 at 1000 kbps; the PS5 may clamp this. This app does not claim zero
video network traffic. The upstream disabled-video zero-fps preset is patched
to a conservative valid 30 fps profile while retaining early packet discard.

TP Play's encoded audio jitter buffer reorders and deduplicates frames and uses
redundant audio where available. Opus PLC conceals residual gaps. The separate
PCM buffer is bounded, preallocates 192 KB, emits silence while rebuilding its
cushion, and drops stale backlog above target + 60 ms to bound delay. AudioQueue
uses three 10 ms buffers. No media payload enters SwiftUI state. Status updates
run once per second; discovery is bounded and reconnect uses 1–15 second backoff.

The UI's loss metric is **audio frames concealed after recovery**, not raw Wi-Fi
packet loss. Its latency estimate includes PCM, a nominal 30 ms output queue,
and Apple's reported route latency. It excludes PS5 encoding and network delay;
it is not a measured end-to-end latency. Bluetooth soundbars may add significant
latency beyond what iPadOS reports. CPU/battery/network use must be measured on
hardware; no unmeasured performance numbers are claimed.

`UIBackgroundModes=audio` and AVAudioSession playback support background/locked
playback. Route changes, media-service resets, interruptions, and missing audio
trigger controlled recovery. iPadOS can still suspend/terminate the app,
especially if audio cannot resume; continuous locked-screen operation and
recovery after long network outages require physical testing.

## Verification

The workflow builds the device app and unsigned IPA, compiles the simulator app,
runs the upstream protocol unit suite on Linux, and runs the PCM stress tests.
It also launches the native app on an iPad simulator, checks the bridge/library
crypto ABI, creates and destroys an offline session, and verifies Keychain read
access using Xcode-managed simulator signing. The device IPA stays unsigned.
`tests/pcm_test.c` also builds on Windows with a standard C compiler:

```
cc -std=c11 -Wall -Wextra -Werror -IApp/Audio App/Audio/RelayPCM.c tests/pcm_test.c -o pcm-test
```

No PS5/iPad device is available to CI. Successful compilation cannot establish
smooth audio, Sony registration compatibility, Bluetooth delay, LAN discovery,
personal signing acceptance, or locked-screen reliability. Test these on your
devices before relying on the app. See `VALIDATION.txt` for observed results.

## License and provenance

GNU AGPL v3 with the upstream OpenSSL additional permission; see COPYING,
Resources/Notices.txt and vendor/tp-play/LICENSES. Retain source and notices when
sharing modified binaries. Source and dependency fetch scripts accompany the app.

Inspected TP Play revision: `482611539977496cad047560c9bc1ebc5809a566`.
Inspected chiaki-ng revision: `43728af2e639fecb8a7af1cd68c29820a40de973`.
TP Play is the reused baseline because it already contains native mobile
discovery, registration, Keychain and audio adapters. Its README's initial-shell
description is behind its implemented iOS source. Reusing the established core
avoids reimplementing the console authentication and encrypted stream protocol.

Upstream: https://github.com/mB14ck22/tp-play and
https://github.com/chiaki-ng/chiaki-ng

Apple network restrictions:
https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy

This independent application is not affiliated with Sony.
