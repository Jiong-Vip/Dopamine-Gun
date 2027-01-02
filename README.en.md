# Dopamine-Gun (滚 · Tweak)

<p align="center"><a href="README.md">简体中文</a> | <strong>English</strong></p>

The Dopamine jailbreak tweak version of **滚**: one tap in Control
Center cleans all background apps and removes their app-switcher
cards and all Notification Center notifications too. Runs in parallel with the TrollStore IPA version
[Memory-Cleaner](https://github.com/Jiong-Vip/Memory-Cleaner) — the
IPA works after reboot, the tweak cleans more thoroughly.

## Features

- Control Center module (trash icon), trigger from anywhere.
- Scope: user, sideloaded, TrollStore, and Apple apps. TrollStore
  itself (`com.opa334.*`), SpringBoard, and system daemons are
  never touched.
- SIGTERM first, recheck, SIGKILL survivors; then remove the
  cleaned apps' app-switcher cards.
- Also clears all Notification Center / Lock Screen notifications
  (Live Activities untouched).
- Single-line in-SpringBoard toast reports apps, processes, approx.
  memory freed, and notifications cleared.

Note: iOS keeps suspended apps in memory as cache and reclaims it
automatically under pressure. Killing background apps frees memory
immediately but can make the next launch of those apps slower.

## Install

Requires iOS 16 + Dopamine rootless jailbreak + CCSupport. Download
the `.deb` from the latest
[Release](https://github.com/Jiong-Vip/Dopamine-Gun/releases),
install with Sileo/Zebra, respring, then add the 滚 module in
Control Center settings.

## Build

GitHub Actions (macos-15) builds the rootless deb automatically;
see `.github/workflows/build.yml`.

## Contact

Reach the author via the Telegram two-way bot
[@Drzo_Talk_Bot](https://t.me/Drzo_Talk_Bot); messages are forwarded
to Jiong personally. Never send passwords or tokens; replies are
best-effort.

## Disclaimer

- This project is **not affiliated with, endorsed, or sponsored by
  Apple Inc.** Apple, iOS, and iPhone are trademarks of Apple Inc.
- Uses private APIs for personal learning and research only;
  destructive actions are at your own risk. The author is not
  responsible for device, data, or jailbreak-environment damage.

## License

MITNC-1.1 (MIT + No Capture), source-available, not OSI open
source; GitHub shows it as Other. See [LICENSE](LICENSE).
