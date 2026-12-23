<div align="center">

<img src="https://raw.githubusercontent.com/TyRaS-SW/TachyCapture/refs/heads/main/docs/assets/tachycapture-icon.png" alt="TachyCapture logo" width="160">

# TachyCapture

**あなたのコンソールを、あなたのモニターで。遅延はほぼゼロ。**

MPVを搭載した、PC向けキャプチャーボードソフト。

<sub>旧名称：<b>MPV-SW-Capture</b></sub>

[![Latest release](https://img.shields.io/github/v/release/TyRaS-SW/TachyCapture?style=for-the-badge&color=1d4f91)](https://github.com/TyRaS-SW/TachyCapture/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/TyRaS-SW/TachyCapture/total?style=for-the-badge&color=1d4f91)](https://github.com/TyRaS-SW/TachyCapture/releases)
![Windows 10 | 11](https://img.shields.io/badge/Windows-10%20%7C%2011-1d4f91?style=for-the-badge)
[![Discord](https://img.shields.io/badge/Discord-Join-5865F2?style=for-the-badge&logo=discord&logoColor=white)](https://discord.gg/PaVutUUK9U)

[**公式サイト**](https://tyras-sw.github.io/TachyCapture/) ·
[**ダウンロード**](https://github.com/TyRaS-SW/TachyCapture/releases/latest) ·
[**インストールガイド**](https://tyras-sw.github.io/TachyCapture/?view=install) ·
[**FAQ**](https://github.com/TyRaS-SW/TachyCapture/blob/main/info/FAQ.md)

[English](https://github.com/TyRaS-SW/TachyCapture/blob/main/README.md) · [Español](https://github.com/TyRaS-SW/TachyCapture/blob/main/info/README.es.md) · **日本語**

<br>

[![TachyCaptureのトレーラーを見る](https://img.youtube.com/vi/rIkMUduOBCA/maxresdefault.jpg)](https://www.youtube.com/watch?v=rIkMUduOBCA)

▶ **トレーラーを見る**

</div>

---

TachyCaptureは、Windowsでどんなキャプチャーボードでも低遅延のゲーム体験に変えるアプリケーションです。単なる設定ファイルではなく、MPVをベースに、対話型メニュー、インストーラー、各種ツール、シェーダー、フレームを備えています。

🎮 **あらゆるHDMIコンソール** · 🔌 **あらゆるキャプチャーボード**（USB・PCI、エントリーからハイエンドまで）

## ✨ 主な特長

| | |
|---|---|
| ⚡ **低遅延** | コンソールをテレビに直接つないだのに近い感覚でプレイできます。 |
| 🚀 **簡単セットアップ** | 必要なものはインストーラーがダウンロード。デバイスを選んでプレイするだけ。 |
| 🧳 **ポータブル** | フォルダをどこにコピーしても、設定をそのまま持ち運べます。 |
| 🎨 **豊富なカスタマイズ** | シェーダー、シェイプ、フレーム、クロップ、9種類のメニューテーマ。 |
| 📺 **配信対応** | OBSに対応。Streamer Modeで画面をすっきり表示。 |
| 🌍 **多言語対応** | 英語、スペイン語、日本語。言語の追加も可能。 |

## 🖼️ スクリーンショット

| カスタムメニュー | シェーダー + シェイプ + フレーム |
|:---:|:---:|
| <img src="https://raw.githubusercontent.com/TyRaS-SW/TachyCapture/refs/heads/main/docs/assets/demo/1_menu_jp.jpg" alt="カスタムメニュー"> | <img src="https://raw.githubusercontent.com/TyRaS-SW/TachyCapture/refs/heads/main/docs/assets/demo/15_shadershapebezel.jpg" alt="シェーダー、シェイプ、フレームの組み合わせ"> |
| **クロップ** | **フレーム** |
| <img src="https://raw.githubusercontent.com/TyRaS-SW/TachyCapture/refs/heads/main/docs/assets/demo/4_crop.jpg" alt="クロップのプリセット"> | <img src="https://raw.githubusercontent.com/TyRaS-SW/TachyCapture/refs/heads/main/docs/assets/demo/5_bezel.jpg" alt="フレーム表示"> |

## 🚀 クイックスタート

1. [Releases](https://github.com/TyRaS-SW/TachyCapture/releases/latest)から最新の`.zip`を**ダウンロード**し、好きな場所に展開します。
2. `1_INSTALLER_MSC_First-Usage.cmd`を**実行**します。
3. **`INSTALL / Update ALL`**をクリックします。
4. **Setup**で映像と音声のデバイスを選び、**Apply Setup**をクリックします。
5. `MPV.exe`を**起動**してプレイします。

右クリックまたは`ESC`でメニューが開きます。ダブルクリックで全画面表示になります。

> [!IMPORTANT]
> 初回インストールは`.cmd`ファイルから始めてください。`.vbs`ランチャーは初回インストール後に使います。
> 以降の更新には`TachyCapture_INSTALLER.vbs`を使います。

## 📋 機能

<details>
<summary><b>🎨 映像</b></summary>

- **シェーダー：** CRT、VHS、Arcade、Sharpen、Anti-Aliasing、NSO RPMSC5xなど。
- **シェイプ：** CRTの湾曲、台形、傾きなどの形状効果。どのシェーダーとも組み合わせ可能。
- **フレーム：** NSO、CRT、携帯機風、または自作フレーム。*16:9をフレームに合わせる*に対応。
- **クロップ：** NSOの各システム（GBA、NES、SNES、N64など）向けの正確なプリセット。*16:9をクロップに合わせる*に対応。
- **入力解像度：** CPUまたはGPUで最大4Kまでスケールアップ。
- **色：** 自動ICCプロファイル、Full RGB、SDRからHDRへの変換、BT.601 / BT.709の自動補正。

</details>

<details>
<summary><b>🔊 音声</b></summary>

| 方式 | 仕組み | 使う場面 |
|---|---|---|
| **WASAPI**（標準） | MPVが映像と音声を処理。OBSやDiscordで直接キャプチャでき、CPUとRAMの使用量も少なめ。 | ほとんどのPCにおすすめ。 |
| **FFplay**（代替） | 映像はMPV、音声は`ffplay`が処理。OBSでは`win-capture-audio`プラグインが必要。 | WASAPIで問題がある場合。 |

- **Audio Boost：** 100%から400%まで増幅。音割れのリスク表示付き。
- **ホバー音量バー**ですばやく調整。
- **WASAPIの詳細設定**（ピリオドモード、バッファサイズ）はSetupから。

方式の切り替えは**AUDIO → AUDIO OUTPUT MODE**またはSetupで行います。

</details>

<details>
<summary><b>📸 撮影と録画</b></summary>

- オーバーレイあり・なしのスクリーンショット。
- 30 / 60 / 90 / 120秒の録画。リアルタイムカウンターと、中断した録画の復旧機能付き。
- ショートカット`CTRL+0`〜`CTRL+3`：Clean All、スクリーンショット、ウィンドウ撮影、録画。

</details>

<details>
<summary><b>🖥️ ウィンドウと画面操作</b></summary>

- 全画面、ミニモード、ミラーモード、ウィンドウの引き伸ばし、回転。
- ハロウィン、クリスマス、お正月の自動テーマを含む9種類のテーマ。
- 前回のセクションとタブを記憶する、テレビ風の操作。
- 設定の保存と、画面上のメッセージを隠すStreamer Mode。

</details>

<details>
<summary><b>🧰 ツール</b></summary>

- **Setup：** デバイス、言語、自動起動、音声の設定。
- **インストーラー：** インストール、更新、クリーンインストール、追加ツール。
- **フレームマネージャー**と**ビデオマネージャー：** 設定ファイルを編集せずにカスタマイズ。
- **FFPlayストリームアシスタント**と**ストリームメニュー：** OBS連携と外部操作。
- **Capture Card Check**と**Capture Card Rescue：** 診断と復旧。

</details>

## 📦 動作環境

- **Windows 10または11**を推奨。
- **キャプチャーボード。** 快適に使うにはUSB 3.0、1080p60、パススルー対応を推奨。
- **HDMI出力のあるコンソール。**
- **mpv**と**ffmpeg / ffplay**は同梱されていません。インストーラーがダウンロードします。手動で入手する場合：[mpv](https://github.com/zhongfly/mpv-winbuild/releases) · [ffmpeg](https://www.gyan.dev/ffmpeg/builds/)

## 📚 ガイド（英語）

[インストール](https://github.com/TyRaS-SW/TachyCapture/wiki/Guide%E2%80%90Installation) ·
[メニュー](https://github.com/TyRaS-SW/TachyCapture/wiki/Guide%E2%80%90MSC-Menu) ·
[ビデオマネージャー](https://github.com/TyRaS-SW/TachyCapture/wiki/Guide%E2%80%90Video-Manager) ·
[フレームマネージャー](https://github.com/TyRaS-SW/TachyCapture/wiki/Guide%E2%80%90Bezel-Manager) ·
[ストリームメニュー](https://github.com/TyRaS-SW/TachyCapture/wiki/Guide%E2%80%90Stream-Menu) ·
[FFPlayストリームアシスタント](https://github.com/TyRaS-SW/TachyCapture/wiki/Guide%E2%80%90FFPlay-Stream-Helper)

## 💖 プロジェクトを支援

TachyCaptureが役に立ったら、開発の継続を支援していただけると嬉しいです。

[![GitHub Sponsors](https://img.shields.io/badge/GitHub-Sponsor-EA4AAA?style=for-the-badge&logo=githubsponsors&logoColor=white)](https://github.com/sponsors/TyRaS-SW)
[![Ko-fi](https://img.shields.io/badge/Ko--fi-Support-FF5E5B?style=for-the-badge&logo=kofi&logoColor=white)](https://ko-fi.com/tyras_sw)

## 📄 ライセンス

TyRaS-SWによるオリジナルのコード、バッチファイル、フレーム、ドキュメント、シェーダーは[MITライセンス](https://github.com/TyRaS-SW/TachyCapture/blob/main/LICENSE)で提供されます。

同梱の第三者製シェーダーには、それぞれのライセンス（BSD系、LGPL、AMD FidelityFX SDKなど）が適用されます。詳しくは[NOTICE.md](https://github.com/TyRaS-SW/TachyCapture/blob/main/NOTICE.md)と各シェーダーのヘッダーをご覧ください。mpvやffmpegなどの外部バイナリは、それぞれ元のライセンスに従います。

同梱のフレームは本プロジェクト用に作成した汎用的なCRT・携帯機風のデザインであり、公式の素材ではありません。

---

<sub>Nintendo SwitchおよびNintendo Switch 2は任天堂株式会社の商標です。本プロジェクトは任天堂と提携しておらず、承認や後援も受けていません。</sub>