<div align="center">

<img src="https://raw.githubusercontent.com/TyRaS-SW/TachyCapture/refs/heads/main/docs/assets/tachycapture-icon.png" alt="TachyCapture logo" width="160">

# TachyCapture

**Your console. Your monitor. Almost zero lag.**

Capture card software for PC, powered by MPV.

<sub>Previously known as <b>MPV-SW-Capture</b></sub>

[![Latest release](https://img.shields.io/github/v/release/TyRaS-SW/TachyCapture?style=for-the-badge&color=1d4f91)](https://github.com/TyRaS-SW/TachyCapture/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/TyRaS-SW/TachyCapture/total?style=for-the-badge&color=1d4f91)](https://github.com/TyRaS-SW/TachyCapture/releases)
![Windows 10 | 11](https://img.shields.io/badge/Windows-10%20%7C%2011-1d4f91?style=for-the-badge)
[![Discord](https://img.shields.io/badge/Discord-Join-5865F2?style=for-the-badge&logo=discord&logoColor=white)](https://discord.gg/PaVutUUK9U)

[**Website**](https://tyras-sw.github.io/TachyCapture/) ·
[**Download**](https://github.com/TyRaS-SW/TachyCapture/releases/latest) ·
[**Installation Guide**](https://tyras-sw.github.io/TachyCapture/?view=install) ·
[**FAQ**](https://github.com/TyRaS-SW/TachyCapture/blob/main/info/FAQ.md)

**English** · [Español](https://github.com/TyRaS-SW/TachyCapture/blob/main/info/README.es.md) · [日本語](https://github.com/TyRaS-SW/TachyCapture/blob/main/info/README.jp.md)

<br>

[![Watch the TachyCapture trailer](https://img.youtube.com/vi/rIkMUduOBCA/maxresdefault.jpg)](https://www.youtube.com/watch?v=rIkMUduOBCA)

▶ **Watch the trailer**

</div>

---

TachyCapture turns any capture card into a low-latency console gaming experience on Windows. It is a complete application built on MPV, not just a config file: interactive menu, installer, tools, shaders and bezels included.

🎮 **Any HDMI console** · 🔌 **Any capture card** (USB or PCI, entry-level or high-end)

## ✨ Highlights

| | |
|---|---|
| ⚡ **Minimal lag** | Plays almost like connecting your console straight to a TV. |
| 🚀 **Easy setup** | The installer downloads what you need. Pick your devices and play. |
| 🧳 **Portable** | Copy the folder anywhere and take your config with you. |
| 🎨 **Customizable** | Shaders, shapes, bezels, crops and 9 menu themes. |
| 📺 **Stream ready** | Works with OBS, with a Streamer Mode for a clean image. |
| 🌍 **Multi-language** | English, Spanish and Japanese, extensible to more. |

## 🖼️ Screenshots

| Custom menu | Shader + Shape + Bezel |
|:---:|:---:|
| <img src="https://raw.githubusercontent.com/TyRaS-SW/TachyCapture/refs/heads/main/docs/assets/demo/1_menu.jpg" alt="Custom menu"> | <img src="https://raw.githubusercontent.com/TyRaS-SW/TachyCapture/refs/heads/main/docs/assets/demo/15_shadershapebezel.jpg" alt="Shader, shape and bezel combined"> |
| **Crops** | **Bezels** |
| <img src="https://raw.githubusercontent.com/TyRaS-SW/TachyCapture/refs/heads/main/docs/assets/demo/4_crop.jpg" alt="Crop preset"> | <img src="https://raw.githubusercontent.com/TyRaS-SW/TachyCapture/refs/heads/main/docs/assets/demo/5_bezel.jpg" alt="Bezel overlay"> |

## 🚀 Quick start

1. **Download** the latest `.zip` from [Releases](https://github.com/TyRaS-SW/TachyCapture/releases/latest) and extract it anywhere.
2. **Run** `1_INSTALLER_MSC_First-Usage.cmd`.
3. Click **`INSTALL / Update ALL`**.
4. In **Setup**, choose your video and audio devices and click **Apply Setup**.
5. **Launch** `MPV.exe` and play.

Right-click or press `ESC` to open the menu. Double-click for fullscreen.

> [!IMPORTANT]
> On a fresh install, start with the `.cmd` file. The `.vbs` launchers are for after the first installation.
> Future updates use `TachyCapture_INSTALLER.vbs`.

## 📋 Features

<details>
<summary><b>🎨 Visuals</b></summary>

- **Shaders:** CRT, VHS, Arcade, Sharpen, Anti-Aliasing, NSO RPMSC5x and more.
- **Shapes:** CRT curvature, keystone, tilt and other geometry effects, combinable with any shader.
- **Bezels:** NSO, CRT, handheld or your own, with *Fit 16:9 to Bezel*.
- **Crops:** pixel-perfect presets for NSO systems (GBA, NES, SNES, N64…), with *Fit 16:9 to Crop*.
- **Input resolution:** scale the capture up to 4K using CPU or GPU.
- **Color:** Auto ICC Profile, Full RGB, SDR to HDR and automatic BT.601 / BT.709 correction.

</details>

<details>
<summary><b>🔊 Audio</b></summary>

| Backend | How it works | When to use it |
|---|---|---|
| **WASAPI** (default) | MPV handles video and audio. Captured natively by OBS and Discord. Lower CPU and RAM usage. | Recommended for most PCs. |
| **FFplay** (fallback) | MPV handles video and `ffplay` handles audio. OBS needs the `win-capture-audio` plugin. | If WASAPI gives you problems. |

- **Audio Boost** from 100% up to 400%, with a clipping-risk indicator.
- **Hover Volume Sidebar** for quick adjustments.
- **WASAPI tuning** (period mode, buffer size) from Setup.

Switch backends in **AUDIO → AUDIO OUTPUT MODE** or from Setup.

</details>

<details>
<summary><b>📸 Capture and recording</b></summary>

- Screenshots with or without overlays.
- 30 / 60 / 90 / 120 s video clips, with a live counter and recovery of interrupted recordings.
- Shortcuts `CTRL+0` to `CTRL+3`: Clean All, Screenshot, Window Screenshot and Record.

</details>

<details>
<summary><b>🖥️ Window and interface</b></summary>

- Fullscreen, Mini Mode, Mirror Mode, Stretch Window and rotation.
- 9 themes, including automatic Halloween, Christmas and New Year themes.
- TV-like navigation that remembers your last section and tab.
- Persistent settings, and Streamer Mode to hide on-screen messages.

</details>

<details>
<summary><b>🧰 Tools</b></summary>

- **Setup:** devices, language, autostart and audio parameters.
- **Installer:** install, update, clean install and extra tools.
- **Bezel Manager** and **Video Manager:** customize without editing config files.
- **FFPlay Stream Helper** and **Stream Menu:** OBS integration and external controls.
- **Capture Card Check** and **Capture Card Rescue:** diagnostics and recovery.

</details>

## 📦 Requirements

- **Windows 10 or 11** recommended.
- **A capture card.** For the best experience: USB 3.0, 1080p60 and loop-through.
- **An HDMI console.**
- **mpv** and **ffmpeg / ffplay** are not bundled; the Installer downloads them. To get them manually: [mpv](https://github.com/zhongfly/mpv-winbuild/releases) · [ffmpeg](https://www.gyan.dev/ffmpeg/builds/).

## 📚 Guides

[Installation](https://github.com/TyRaS-SW/TachyCapture/wiki/Guide%E2%80%90Installation) ·
[Menu](https://github.com/TyRaS-SW/TachyCapture/wiki/Guide%E2%80%90MSC-Menu) ·
[Video Manager](https://github.com/TyRaS-SW/TachyCapture/wiki/Guide%E2%80%90Video-Manager) ·
[Bezel Manager](https://github.com/TyRaS-SW/TachyCapture/wiki/Guide%E2%80%90Bezel-Manager) ·
[Stream Menu](https://github.com/TyRaS-SW/TachyCapture/wiki/Guide%E2%80%90Stream-Menu) ·
[FFPlay Stream Helper](https://github.com/TyRaS-SW/TachyCapture/wiki/Guide%E2%80%90FFPlay-Stream-Helper)

## 💖 Support the project

If TachyCapture is useful to you, you can help keep it maintained:

[![GitHub Sponsors](https://img.shields.io/badge/GitHub-Sponsor-EA4AAA?style=for-the-badge&logo=githubsponsors&logoColor=white)](https://github.com/sponsors/TyRaS-SW)
[![Ko-fi](https://img.shields.io/badge/Ko--fi-Support-FF5E5B?style=for-the-badge&logo=kofi&logoColor=white)](https://ko-fi.com/tyras_sw)

## 📄 License

Original code, batch files, bezels, documentation and shaders by TyRaS-SW are under the [MIT License](https://github.com/TyRaS-SW/TachyCapture/blob/main/LICENSE).

Bundled third-party shaders keep their own licenses (BSD-style, LGPL, AMD FidelityFX SDK and others). See [NOTICE.md](https://github.com/TyRaS-SW/TachyCapture/blob/main/NOTICE.md) and each shader’s header. External binaries such as mpv and ffmpeg remain under their upstream licenses.

Included bezels are generic CRT/handheld-style frames made for this project, not official console or game assets.

---

<sub>Nintendo Switch and Nintendo Switch 2 are trademarks of Nintendo Co., Ltd. This project is not affiliated with, endorsed by, or sponsored by Nintendo.</sub>