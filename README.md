<p align="center">
  <img src=".github/assets/app-icon.png" alt="Online Indicator" width="120" />
</p>

<h1 align="center">Online Indicator</h1>

<p align="center">
A macOS menu bar app that replaces the Wi-Fi icon with customizable status indicators for Wi-Fi and Ethernet.
</p>
<br>
<p align="center">
  <a href="#"><img src="https://img.shields.io/badge/platform-macOS-lightgrey?logo=apple&style=flat&color=%23FF5C60"></a>
  <a href="https://github.com/bornexplorer/OnlineIndicator/releases" target="_blank"><img src="https://img.shields.io/github/v/release/bornexplorer/OnlineIndicator?style=flat&color=%23FAC800"></a>
  <a href="https://github.com/bornexplorer/OnlineIndicator/blob/main/LICENSE" target="_blank"><img src="https://img.shields.io/github/license/bornexplorer/OnlineIndicator?style=flat&color=%2334C759"></a>
  <a href="https://ko-fi.com/bornexplorer" target="_blank"><img src="https://img.shields.io/badge/Ko--fi-FF5E5B?logo=ko-fi&logoColor=white"></a>
</p>
<br>



<img src=".github/assets/app-preview.png" alt="Online Indicator Preview" width="100%" />

## Why Online Indicator?

The macOS WiFi icon only shows that you are connected to a router, not whether your internet is actually working or being blocked. Online Indicator replaces it with a live status icon that verifies real internet connectivity at the network level, so you can instantly see if you are online, offline, or blocked without opening any apps. Whether you are on Wi-Fi or plugged into Ethernet, it also tells you how you are connected, giving you a smarter and slightly geekier way to understand your connection at a glance.

<br>

## Features

<img src=".github/assets/wifi.png" height="32" height="32" /><br>
**Ditch The Boring Wi-Fi Icon** <br>
Online Indicator brings a smarter network experience to your menu bar with a live status icon that clearly shows your connection and gives you quick access to Wi-Fi controls and settings.

<img src=".github/assets/wifi.png" height="32" height="32" /><br>
**Wi-Fi And Ethernet, Both Covered** <br>
Online Indicator knows whether your Mac is connected through Wi-Fi or Ethernet. The menu opens with a clear “Connected via Wi-Fi” or “Connected via Ethernet” header, and a popover tells you the moment your connection switches from one to the other, for example when you plug in a cable or unplug your dock. While Ethernet is in use, the menu shows your Wi-Fi status in plain language, such as “On, but Ethernet is being used”, so you always know what your Mac is doing.

<img src=".github/assets/palette.png" height="32" height="32" /><br>
**Make Every State Completely Yours!** <br>
Choose from 16 ready made Icon Sets or use any SF Symbol, set custom colors and labels for each state, and save your setup as your own Icon Set to switch anytime with a single tap. Wi-Fi and Ethernet each get their own set of icons, and you can show your Wi-Fi network name as the menu bar label.

<img src=".github/assets/icon.png" height="32" height="32" /><br>
**Your Icon, Your Rules.** <br>
Why should a menu bar icon only ever do one thing? With Online Indicator, your left and right clicks each perform different actions and you can decide which does what. Swap them if the defaults do not feel right or disable custom actions entirely and just use the dropdown. You are always in control.

<img src=".github/assets/bolt.png" height="32" height="32" /><br>
**Fast and Simple Network Control** <br>
Control your Wi-Fi connection and open Wi-Fi or Network settings directly from the menu with a single click. Instantly view your current IP address with live updates and copy it to your clipboard for quick and easy sharing without needing additional tools or steps. The menu stays tidy too: the Network section hides itself when there is nothing to show, and every “Opening…” popover appears at the same moment the window opens.

<img src=".github/assets/monitor.png" height="32" height="32" /><br>
**Flexible monitoring** <br>
Decide how often Online Indicator checks your network by using the default presets or set your own custom interval. By default it pings Apple’s captive portal server, but you can point it to any URL you trust, whether your own server, company endpoint, or a custom address, ensuring reliable and flexible connectivity monitoring.

<img src=".github/assets/peek.png" height="32" height="32" /><br>
**Quick IP peek** <br>
Your IPv4 and IPv6 are always one click away in the menu, taken from the connection you are actually using, Wi-Fi or Ethernet. Tap to copy instantly, or hide them for a cleaner look.

<img src=".github/assets/keyboard.png" height="32" height="32" /><br>
**Keyboard Shortcuts** <br>
Set custom keyboard shortcuts to quickly toggle Wi-Fi, open Wi-Fi settings, and access network settings giving you faster control over your connectivity.

<br>

## What's New in 2.0

- **Ethernet support.** Detects whether you are connected through Wi-Fi or Ethernet, with a “Connected via…” header in the menu and in status popovers.
- **Connection switch notifications.** A popover tells you when your Mac switches between Wi-Fi and Ethernet.
- **Helpful default labels.** The menu bar now shows Wi-Fi or Ethernet, Blocked and Offline by default; change or turn them off anytime in Appearance.
- **Separate icons for Ethernet.** Customize the Connected, Blocked and No Network icons, colors and labels independently for Wi-Fi and Ethernet. The Ethernet option is unavailable until a wired connection is present.
- **Redesigned menu.** A new header shows how you are connected, the Wi-Fi switch explains its state in plain language, and Wi-Fi Settings, Network Settings, Settings and Quit sit together at the bottom.
- **Cleaner menu.** The Network section hides itself when no Wi-Fi name or IP address is available.
- **Use Wi-Fi name as label.** On first enabling the Wi-Fi name in the menu, Online Indicator offers to use it as the menu bar label and warns you if it would replace custom labels.
- **Reorganized project.** The source code is now grouped into App, Views, Services, Models and Resources.

<br>

## Requirements

- macOS 14.6 or later
- Wi-Fi or Ethernet connection

<br>

## Download & Install

### 1 · Download
Head to the [**Latest Release**](../../releases/latest) page and grab the latest `.dmg` file.

### 2 · Install
Open the `.dmg` and drag **Online Indicator** into your **Applications** folder. Done.

### 3 · First Launch

#### Option A — System Settings

1. Go to **System Settings → Privacy & Security**
2. Scroll down until you see Online Indicator listed as blocked
3. Click **Open Anyway** and enter your password

#### Option B — Terminal

Paste this into Terminal and press Enter:
```bash
xattr -dr com.apple.quarantine /Applications/Online\ Indicator.app
```
Then open the app normally.

> 💡 **Why does this happen?**
> Apple requires a $99/year developer certificate to "notarise" apps. Online Indicator is free and independent, so it skips that. The warning is Apple's way of flagging uncertified apps, not a sign that anything is wrong.

<br>

## Privacy Policy

Online Indicator collects no data. Period.

- No analytics, crash reporting or usage tracking
- No personal information collected or transmitted
- All preferences are stored locally on your Mac
- Showing your Wi-Fi network name is optional and uses macOS Location Services only to read the network name; your location is never stored or shared

The only outbound network request the app makes is the connectivity probe, a simple HTTP request to `captive.apple.com` (or your custom URL) to check if the internet is reachable. This is identical to what macOS itself does internally.

> [!NOTE]
> **A quick note from the developer:** Online Indicator was built with the help of AI, originally just for my own use. I thought it might be useful to others too, so I took care to keep it clean and privacy-friendly and released it as open source on GitHub. I hope you enjoy it, but please use it at your own risk.

<br>

## License

[MIT License](LICENSE)
