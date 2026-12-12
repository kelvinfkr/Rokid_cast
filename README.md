<p align="center">
  <img src="docs/icon.png" width="128" alt="RokidCast icon">
</p>

# RokidCast

**English** | [简体中文](README.zh.md)

![License: Play Only](https://img.shields.io/badge/license-Play%20Only-red)

**Open it and your Mac screen turns 3D. The glasses switch to 3D automatically, and back to 2D when you exit.**

RokidCast is a spatial 3D toolkit for Rokid Max on macOS: casting, side-by-side 3D,
IMU head tracking, real-time depth 2D→3D, and turning your whole screen into 3D.

<p align="center">
  <img src="docs/images/ui-en.png" width="560" alt="RokidCast control panel">
</p>

## One click, 3D

- On start, RokidCast sends a **USB vendor control request** that puts the glasses into
  Half-SBS 3D — no brightness-button long-press required.
- Screen mode captures the Mac display with **ScreenCaptureKit**, estimates depth with
  **Depth Anything V2**, and warps each eye with **Metal DIBR** in real time.
- Stop or press `ESC` and it switches back to 2D automatically.

## Features

| Mode | What it does |
|---|---|
| `screen` | **Screen 3D**: turn the Mac screen into live 3D; the glasses switch automatically |
| `depth` | **Real-time 2D→3D** for ordinary videos — no SBS source needed |
| `sbs` | Play side-by-side 3D videos; auto-switch to 3D |
| `head3d` | Real-time 3D object with a head-tracked viewpoint |
| `game` | First-person neon tunnel, endless, head-look |
| `pattern` / `image` / `video` / `text` / `color` | Test pattern, image, video, text, solid colour |

- Automatic 2D/3D switching — no button presses.
- Resolution switching (1080p / 900p / 720p).
- `[` / `]` adjust stereo strength, `R` reset view, `ESC` / `⌘.` stop.
- Head tracking from the glasses' LSM6DSR IMU (HID report 17).
- Bilingual UI: System / 中文 / English.

## Screenshots

| Control panel | SBS 3D test |
|---|---|
| ![](docs/images/ui-en.png) | ![](docs/images/sbs-test.png) |
| **Head-tracked 3D** | **First-person game view** |
| ![](docs/images/head3d.jpg) | ![](docs/images/game.jpg) |
| **Real-time 2D→3D video** | |
| ![](docs/images/depth3d.jpg) | |

## Quick start

### Requirements

- macOS 14+
- Xcode Command Line Tools (`swift`, `clang`)
- Rokid Max (USB-C DisplayPort Alt Mode)
- Optional: Depth Anything V2 Small Core ML model (~47 MB, CC-BY-NC-4.0)

### Build

```bash
git clone https://github.com/kelvinfkr/Rokid_cast.git
cd Rokid_cast

# screen/depth modes need the depth model (non-commercial licence)
./scripts/fetch-depth-model.sh

./build.sh
open RokidCast.app
```

### Run

```bash
# screen 3D (needs a second display for interaction)
./RokidCast.app/Contents/MacOS/RokidCast --cast screen

# real-time 2D -> 3D
./RokidCast.app/Contents/MacOS/RokidCast --cast depth --file Samples/bbb-2d.mp4

# side-by-side 3D video
./RokidCast.app/Contents/MacOS/RokidCast --cast sbs --file Samples/rokid-3d-sbs.mp4

# head-tracked 3D / game view
./RokidCast.app/Contents/MacOS/RokidCast --cast head3d
./RokidCast.app/Contents/MacOS/RokidCast --cast game
```

`--list` lists screens and modes; `--duration 5` auto-stops.

## Screen 3D: use two displays

On a single display the 3D image is warped, so **clicks no longer match**. It is view-only.
To work while watching 3D:

1. Open the MacBook lid or connect a second monitor.
2. Set Rokid Max as an **extended** display (not mirrored).
3. Run `--cast screen`.

RokidCast captures the Mac display and sends 3D to the glasses; you keep using the
trackpad and keyboard normally on the Mac screen.

## Performance (M5, 10-core GPU, 24 GB)

| Mode | Render | Depth |
|---|---|---|
| Real-time 2D→3D video | 60 fps | ~45 fps |
| Screen 3D | ~50 fps | ~22 fps |
| Game / head-tracked 3D | 60 fps | — |

## How it works

- **Display**: DisplayPort Alt Mode, Half-SBS 1920×1080@60, 960×1080 per eye.
- **2D/3D switch**: `0x40/0x01, wIndex=1, wValue=mode` (0=2D, 1=full-SBS, 2=half-SBS, 3=120 Hz).
- **Head tracking**: LSM6DSR via HID report 17; gyro integration + gravity correction.
- **Depth**: Depth Anything V2 Small at 518×518 → Metal fragment shader DIBR per eye.
- **Screen**: ScreenCaptureKit captures the non-Rokid display and excludes the app's own windows.

Protocol details: [docs/PROTOCOL.md](docs/PROTOCOL.md).

## Limitations

- Half-SBS gives 960×1080 per eye. Full-SBS 3840×1080 exists, but real-time depth drops to
  ~7 fps on M5 and can break a multi-display layout, so it is not the default.
- Depth-based 3D is 2.5D: disocclusion edges stretch and small text softens.
- Single-display screen 3D is view-only.
- Depth model CC-BY-NC-4.0 (non-commercial); code MIT.

## Authors

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/avatar-kairui.png" width="96" alt="Kairui Feng"><br>
      <b>Kairui Feng</b><br>
      <a href="https://github.com/kelvinfkr">@kelvinfkr</a> · SII
    </td>
    <td align="center" width="50%">
      <img src="docs/images/avatar-mask.png" width="96" alt="Mask Yuan"><br>
      <b>Mask Yuan</b><br>
      <a href="https://github.com/maskyuanzh">@maskyuanzh</a> · SII
    </td>
  </tr>
</table>

## License

**Play only.** The code is source-available under the
[RokidCast Play-Only License](LICENSE): run it, modify it, learn from it — but
no commercial use, no redistribution, no AI training, no production or
safety-critical use, and no warranty. It is a toy; it may brick your glasses.

Third-party assets and models keep their own licences — see [NOTICE](NOTICE).
Not affiliated with Rokid.
