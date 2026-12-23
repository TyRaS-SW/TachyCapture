<div align="center">

<img src="https://raw.githubusercontent.com/TyRaS-SW/TachyCapture/refs/heads/main/docs/assets/tachycapture-icon.png" alt="TachyCapture logo" width="160">

# TachyCapture

**Tu consola. Tu monitor. Casi sin lag.**

Software de capturadora para PC, impulsado por MPV.

<sub>Anteriormente conocido como <b>MPV-SW-Capture</b></sub>

[![Latest release](https://img.shields.io/github/v/release/TyRaS-SW/TachyCapture?style=for-the-badge&color=1d4f91)](https://github.com/TyRaS-SW/TachyCapture/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/TyRaS-SW/TachyCapture/total?style=for-the-badge&color=1d4f91)](https://github.com/TyRaS-SW/TachyCapture/releases)
![Windows 10 | 11](https://img.shields.io/badge/Windows-10%20%7C%2011-1d4f91?style=for-the-badge)
[![Discord](https://img.shields.io/badge/Discord-Join-5865F2?style=for-the-badge&logo=discord&logoColor=white)](https://discord.gg/PaVutUUK9U)

[**Sitio web**](https://tyras-sw.github.io/TachyCapture/) ·
[**Descargar**](https://github.com/TyRaS-SW/TachyCapture/releases/latest) ·
[**Guía de instalación**](https://tyras-sw.github.io/TachyCapture/?view=install) ·
[**FAQ**](https://github.com/TyRaS-SW/TachyCapture/blob/main/info/FAQ.es.md)

[English](https://github.com/TyRaS-SW/TachyCapture/blob/main/README.md) · **Español** · [日本語](https://github.com/TyRaS-SW/TachyCapture/blob/main/info/README.jp.md)

<br>

[![Ver el tráiler de TachyCapture](https://img.youtube.com/vi/rIkMUduOBCA/maxresdefault.jpg)](https://www.youtube.com/watch?v=rIkMUduOBCA)

▶ **Ver el tráiler**

</div>

---

TachyCapture convierte cualquier capturadora en una experiencia de juego de consola con baja latencia en Windows. Es una aplicación completa creada sobre MPV, no solo un archivo de configuración: incluye menú interactivo, instalador, herramientas, shaders y marcos.

🎮 **Cualquier consola HDMI** · 🔌 **Cualquier capturadora** (USB o PCI, básica o de gama alta)

## ✨ Lo destacado

| | |
|---|---|
| ⚡ **Mínima latencia** | Casi como conectar tu consola directo a un televisor. |
| 🚀 **Fácil de instalar** | El instalador descarga lo necesario. Elige tus dispositivos y juega. |
| 🧳 **Portable** | Copia la carpeta donde quieras y lleva tu configuración contigo. |
| 🎨 **Personalizable** | Shaders, formas, marcos, recortes y 9 temas de menú. |
| 📺 **Listo para stream** | Funciona con OBS, con Streamer Mode para una imagen limpia. |
| 🌍 **Multi-idioma** | Inglés, español y japonés, ampliable a más. |

## 🖼️ Capturas

| Menú personalizado | Shader + Forma + Marco |
|:---:|:---:|
| <img src="https://raw.githubusercontent.com/TyRaS-SW/TachyCapture/refs/heads/main/docs/assets/demo/1_menu_es.jpg" alt="Menú personalizado"> | <img src="https://raw.githubusercontent.com/TyRaS-SW/TachyCapture/refs/heads/main/docs/assets/demo/15_shadershapebezel.jpg" alt="Shader, forma y marco combinados"> |
| **Recortes** | **Marcos** |
| <img src="https://raw.githubusercontent.com/TyRaS-SW/TachyCapture/refs/heads/main/docs/assets/demo/4_crop.jpg" alt="Recorte predefinido"> | <img src="https://raw.githubusercontent.com/TyRaS-SW/TachyCapture/refs/heads/main/docs/assets/demo/5_bezel.jpg" alt="Marco superpuesto"> |

## 🚀 Inicio rápido

1. **Descarga** el último `.zip` desde [Releases](https://github.com/TyRaS-SW/TachyCapture/releases/latest) y extráelo donde quieras.
2. **Ejecuta** `1_INSTALLER_MSC_First-Usage.cmd`.
3. Haz clic en **`INSTALL / Update ALL`**.
4. En **Setup**, elige tus dispositivos de video y audio y haz clic en **Apply Setup**.
5. **Abre** `MPV.exe` y juega.

Clic derecho o `ESC` abre el menú. Doble clic para pantalla completa.

> [!IMPORTANT]
> En una instalación nueva, empieza con el archivo `.cmd`. Los lanzadores `.vbs` son para después de la primera instalación.
> Las siguientes actualizaciones usan `TachyCapture_INSTALLER.vbs`.

## 📋 Funciones

<details>
<summary><b>🎨 Imagen</b></summary>

- **Shaders:** CRT, VHS, Arcade, Sharpen, Anti-Aliasing, NSO RPMSC5x y más.
- **Formas:** curvatura CRT, keystone, inclinación y otros efectos de geometría, combinables con cualquier shader.
- **Marcos:** NSO, CRT, portátiles o los tuyos, con *Ajustar 16:9 a Marco*.
- **Recortes:** ajustes exactos para sistemas NSO (GBA, NES, SNES, N64…), con *Ajustar 16:9 a Recorte*.
- **Resolución de entrada:** escala la captura hasta 4K usando CPU o GPU.
- **Color:** perfil ICC automático, Full RGB, SDR a HDR y corrección automática BT.601 / BT.709.

</details>

<details>
<summary><b>🔊 Audio</b></summary>

| Backend | Cómo funciona | Cuándo usarlo |
|---|---|---|
| **WASAPI** (predeterminado) | MPV maneja video y audio. OBS y Discord lo capturan de forma nativa. Menor uso de CPU y RAM. | Recomendado para la mayoría de los PC. |
| **FFplay** (alternativo) | MPV maneja el video y `ffplay` el audio. OBS necesita el plugin `win-capture-audio`. | Si WASAPI te da problemas. |

- **Audio Boost** de 100% hasta 400%, con indicador de riesgo de saturación.
- **Barra de volumen flotante** para ajustes rápidos.
- **Ajustes de WASAPI** (modo de período, tamaño de búfer) desde Setup.

Cambia de backend en **AUDIO → AUDIO OUTPUT MODE** o desde Setup.

</details>

<details>
<summary><b>📸 Capturas y grabación</b></summary>

- Capturas de pantalla con o sin overlays.
- Clips de 30 / 60 / 90 / 120 s, con contador en vivo y recuperación de grabaciones interrumpidas.
- Atajos `CTRL+0` a `CTRL+3`: Clean All, captura, captura de ventana y grabación.

</details>

<details>
<summary><b>🖥️ Ventana e interfaz</b></summary>

- Pantalla completa, Modo Mini, Modo Espejo, Estirar Ventana y rotación.
- 9 temas, incluidos los automáticos de Halloween, Navidad y Año Nuevo.
- Navegación tipo TV que recuerda tu última sección y pestaña.
- Ajustes persistentes y Streamer Mode para ocultar los mensajes en pantalla.

</details>

<details>
<summary><b>🧰 Herramientas</b></summary>

- **Setup:** dispositivos, idioma, inicio automático y parámetros de audio.
- **Instalador:** instalar, actualizar, instalación limpia y herramientas extra.
- **Administrador de Marcos** y **de Video:** personaliza sin editar archivos de configuración.
- **Asistente FFPlay Stream** y **Menú de Stream:** integración con OBS y controles externos.
- **Capture Card Check** y **Capture Card Rescue:** diagnóstico y recuperación.

</details>

## 📦 Requisitos

- **Windows 10 u 11** recomendado.
- **Una capturadora.** Para la mejor experiencia: USB 3.0, 1080p60 y loop-through.
- **Una consola con HDMI.**
- **mpv** y **ffmpeg / ffplay** no vienen incluidos; el instalador los descarga. Para obtenerlos manualmente: [mpv](https://github.com/zhongfly/mpv-winbuild/releases) · [ffmpeg](https://www.gyan.dev/ffmpeg/builds/).

## 📚 Guías

[Instalación](https://github.com/TyRaS-SW/TachyCapture/wiki/Gu%C3%ADa%E2%80%90Instalaci%C3%B3n) ·
[Menú](https://github.com/TyRaS-SW/TachyCapture/wiki/Gu%C3%ADa%E2%80%90Men%C3%BA-MSC) ·
[Administrador de Video](https://github.com/TyRaS-SW/TachyCapture/wiki/Gu%C3%ADa%E2%80%90Administrador-Video) ·
[Administrador de Marcos](https://github.com/TyRaS-SW/TachyCapture/wiki/Gu%C3%ADa%E2%80%90Administrador-Marcos) ·
[Menú de Stream](https://github.com/TyRaS-SW/TachyCapture/wiki/Gu%C3%ADa%E2%80%90Men%C3%BA-de-Stream) ·
[Asistente FFPlay Stream](https://github.com/TyRaS-SW/TachyCapture/wiki/Gu%C3%ADa%E2%80%90Asistente-FFPlay-Stream)

## 💖 Apoya el proyecto

Si TachyCapture te resulta útil, puedes ayudar a mantenerlo:

[![GitHub Sponsors](https://img.shields.io/badge/GitHub-Sponsor-EA4AAA?style=for-the-badge&logo=githubsponsors&logoColor=white)](https://github.com/sponsors/TyRaS-SW)
[![Ko-fi](https://img.shields.io/badge/Ko--fi-Support-FF5E5B?style=for-the-badge&logo=kofi&logoColor=white)](https://ko-fi.com/tyras_sw)

## 📄 Licencia

El código original, archivos batch, marcos, documentación y shaders de TyRaS-SW están bajo la [licencia MIT](https://github.com/TyRaS-SW/TachyCapture/blob/main/LICENSE).

Los shaders de terceros incluidos conservan sus propias licencias (tipo BSD, LGPL, AMD FidelityFX SDK y otras). Consulta [NOTICE.md](https://github.com/TyRaS-SW/TachyCapture/blob/main/NOTICE.md) y el encabezado de cada shader. Los binarios externos como mpv y ffmpeg mantienen sus licencias originales.

Los marcos incluidos son diseños genéricos de estilo CRT o portátil hechos para este proyecto, no material oficial de consolas o juegos.

---

<sub>Nintendo Switch y Nintendo Switch 2 son marcas de Nintendo Co., Ltd. Este proyecto no está afiliado, respaldado ni patrocinado por Nintendo.</sub>