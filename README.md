# iMusic for iPhone (iOS 15+)

SwiftUI version of iMusic Android v15.5. Bundle ID `com.govind.iMusic`, version 15.5 (57).
English UI, blue accent, colourful blurry/matte icon with white note, Liquid Glass
bubble navigation with drag lens, classic player (no turntable), Dark/Light/System.

Sources (legal only): Internet Archive, Audius, Wavlake, Jamendo (your free
Client ID in Settings), Radio Browser, YouTube via Google sign-in or your own
free API key with the official embedded player, video always visible.
No YouTube extraction, no hidden playback, downloads for audio songs only.
Lyrics via LRCLIB. Related playlist queue. Connect Apple Music / Spotify /
YouTube Music deep links (sign-in happens in their official apps).

Optimised: cached search results (10 min), image cache, lazy lists, debounced
live search, hardware-friendly spring animations, low memory artwork cache.

## Build without a Mac
Push this folder to a GitHub repo and run the included workflow, or add the
repo to Codemagic (`codemagic.yaml`). Both build an UNSIGNED IPA on a cloud Mac.
An unsigned IPA does not install directly: sign it with your own developer
Apple ID / certificate (Sideloadly, AltStore/SideStore, or an on-device signer
with .p12 + provisioning profile), then trust it in
Settings > General > VPN & Device Management if asked.
Never share your Apple ID password or certificate password with anyone.

Note: YouTube video cannot legally play hidden/lock-screen; in this iOS version
the visible video sheet can shrink to a mini sheet inside the app. Audio songs
play in background and on the lock screen with controls.

Not compiled here (no Mac/Xcode on this machine): first cloud build may surface
compile errors; send a screenshot of the failed step/log to fix.

Build retry: 2026-12-24 17:53 IST (runner unavailable on previous run, retriggering)
Build retry: 2026-12-24 18:18 IST (run #3 runner unavailable/cancelled, retriggering)
Build retry: 2026-12-24 19:07 IST (run #4 runner unavailable/cancelled, retriggering)
