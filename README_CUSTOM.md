# Custom Privacy Build (`ruhex/ungoogled-chromium-macos`)

Custom hardened fork of `ungoogled-chromium-macos` targeting maximum privacy and full ad/tracker blocker compatibility on macOS (Apple Silicon).

## Custom Patches (`custom_patches/`)

1. **`01-increase-dnr-rule-limits.patch`** — Effectively removes Manifest V3 `declarativeNetRequest` caps while preserving full extension API compatibility:
   - Static rules: `1,000,000` guaranteed + `10,000,000` global pool (**11,000,000** total)
   - Dynamic rules: `1,000,000` (unsafe: `200,000`)
   - Session rules: `200,000`
   - Regex rules: `100,000` (per-regex memory cap: `32 KB`)
   - Enabled static rulesets: `1,000`
2. **`02-custom-privacy-branding.patch`** — Displays `Custom Privacy Build, ruhex/ungoogled-chromium` in **About Chromium** and `chrome://version` without altering HTTP `User-Agent` (preserving fingerprint anonymity).
3. **`03-enable-privacy-defaults.patch`** — Enables built-in protections out of the box:
   - Bromite **Canvas**, **ClientRects**, and **Canvas measureText** fingerprint noise (`status: "stable"`)
   - **Reduced System Info** (`hardwareConcurrency = 2`, low-entropy UA Client Hints)
   - **WebGL Info Spoofing** (defaults to generic `Apple Inc.` / `Apple GPU`)
   - Native **Global Privacy Control** (`Sec-GPC: 1` header + `navigator.globalPrivacyControl === true`)
   - **HTTPS-Only Mode** enabled by default
4. **`04-audio-fingerprint-noise.patch`** — Adds inaudible per-process multiplicative jitter (`±5e-7`, ~−126 dB) to WebAudio `AudioBuffer` outputs larger than 256 frames (defeats `DynamicsCompressor` fingerprinting while passing 100-sample pure-sine noise detectors).
5. **`05-ddg-inspired-hardening.patch`** — Native Blink C++ hardening inspired by DuckDuckGo's `content-scope-scripts`:
   - Masks macOS Dock/notch/menu bar geometry (`availTop/availLeft = 0`, `availWidth = width`, `availHeight = height`), clamps `colorDepth/pixelDepth` to `24`, and hides `screen.isExtended` when `ReducedSystemInfo` is enabled
   - Normalizes `navigator.deviceMemory` to `8`
   - Enables `NetInfoConstantType` (constant values for `navigator.connection`)
   - Disables `InstalledApp` (`navigator.getInstalledRelatedApps`)
6. **`06-disable-harmful-apis-and-storage-quota.patch`** — Further reduces attack surface and disk/hardware fingerprinting:
   - Disables `IdleDetector`, `navigator.keyboard`, `WebUSB`, `WebBluetooth` (macOS), `WebSerial`, and `WebHID` by default
   - Normalizes `navigator.storage.estimate().quota` to `4 GiB` (or current usage if larger) when `ReducedSystemInfo` is enabled, hiding real SSD capacity
7. **`07-dns-and-local-network-hardening.patch`** — Network & DNS isolation:
   - Disables Chromium's built-in insecure AsyncDNS UDP client so all non-DoH DNS queries strictly obey macOS `mDNSResponder` / VPN split-DNS (manual custom DoH configured in `chrome://settings/security` still works independently)
   - Enables `LocalNetworkAccessChecksWebRTC` by default to prevent public websites from probing LAN / `127.0.0.1` via WebRTC
8. **`08-finalize-100pct-privacy.patch`** — Closes remaining browser-level leaks verified by local Privacy Audit Lab:
   - Enables `RemoveClientHints` by default (stops `Accept-CH` / `Critical-CH` high-entropy Client Hint leaks)
   - Disables `content::features::kInstalledApp` and `kWebUsb` by default (preventing `content/child/runtime_features.cc` from re-enabling them)
   - Applies per-process multiplicative audio noise (`±5e-6`, −106 dB) in `OfflineAudioContext::OnChunkRendered()` for buffers `> 256` frames so WebAudio fingerprint hashes randomize per session while passing 100-sample pure-sine noise detectors
9. **`09-cross-site-isolation.patch`** — Full cross-site state & network partitioning in `net/base/features.cc`:
   - Enables `kSplitCacheByIncludeCredentials`, `kSplitCacheByNetworkIsolationKey`, `kSplitCodeCacheByNetworkIsolationKey` (isolates compiled V8/WASM bytecode cache per site), and `kPartitionConnectionsByNetworkIsolationKey` (isolates TCP/HTTP2/TLS session pools per site to prevent TLS session ticket tracking)
10. **`10-remove-cross-origin-referrers-by-default.patch`** — Strips cross-origin `Referer` headers by default (`kNoCrossOriginReferrers = ENABLED_BY_DEFAULT`; still toggleable via `chrome://flags/#remove-cross-origin-referrers`).
11. **`11-hardened-ungoogled-defaults.patch`** — Hardens additional `ungoogled-chromium` defaults:
    - Disabling JS optimization (`chrome://settings/content/v8`) automatically disables full V8 & Wasm JIT (0-day exploit mitigation)
    - Disables automatic search engine collection (`OpenSearchDescription` / `TemplateURLService`)
    - Enables `SetIpv6ProbeFalse` by default (prioritizes IPv4 to help prevent IPv6 leaks on IPv4-only VPNs; toggleable via `chrome://flags/#set-ipv6-probe-false`)

## Building Locally (Apple Silicon)

```bash
# Full clean build from official Chromium lite tarball:
./build-custom.sh arm64

# Incremental rebuild (after tweaking custom_patches or flags):
./build-custom.sh -s arm64
```

## Updating to a Newer Upstream Release

```bash
git fetch upstream --tags
git checkout --recurse-submodules -b custom-privacy-<NEW_VERSION> <NEW_TAG>
git cherry-pick custom-privacy-159
./build-custom.sh arm64
```
