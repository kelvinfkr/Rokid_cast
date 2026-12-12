# RokidCast

**Spatial 3D toolkit for Rokid Max on macOS** — cast content, watch side-by-side 3D,
look around with head tracking, and turn normal videos or your Mac screen into
real-time 3D.

![SBS test pattern](Samples/rokid-3d-still.png)

## Features

| Mode | What it does |
|---|---|
| `pattern` | Test pattern: colour bars, greyscale, grid, moving sweep |
| `image` / `video` / `text` / `color` | Cast a file, a message or a solid colour full-screen |
| `sbs` | Play left/right (side-by-side) 3D videos; switches the glasses to 3D automatically |
| `head3d` | Real-time 3D object with head-tracked viewpoint (IMU) |
| `game` | First-person neon tunnel runner, head-look, endless |
| `depth` | Real-time 2D → 3D: Depth Anything V2 depth + Metal DIBR |
| `screen` | Real-time screen → 3D (ScreenCaptureKit) |

- Automatic 2D/3D switching over USB vendor control requests — no button presses.
- Resolution switching (720p / 900p / 1080p).
- Head tracking from the glasses' LSM6DSR IMU (HID report 17).
- Per-eye stereo rendering with adjustable strength.

## Requirements

- macOS 14 or newer (ScreenCaptureKit, Core ML), Apple Silicon recommended.
- Xcode Command Line Tools (`swift`, `clang`).
- Rokid Max (or a similar Rokid USB-C display glasses) connected over USB-C with DisplayPort Alt Mode.
- Optional: Depth Anything V2 Small Core ML model for `depth` / `screen` modes.

## Build

```bash
# optional: fetch + compile the depth model (~47 MB, CC-BY-NC-4.0, see NOTICE)
./scripts/fetch-depth-model.sh

./build.sh
open RokidCast.app
```

`build.sh` produces an ad-hoc signed `RokidCast.app`. The depth model is **not**
committed to the repository; `depth` and `screen` modes need it.

## Usage

```bash
# list screens and modes
./RokidCast.app/Contents/MacOS/RokidCast --list

# test pattern (auto exits)
./RokidCast.app/Contents/MacOS/RokidCast --cast pattern --duration 5

# image / video / text / colour
./RokidCast.app/Contents/MacOS/RokidCast --cast image --file Samples/rokid-3d-still.png
./RokidCast.app/Contents/MacOS/RokidCast --cast video --file ~/Movies/demo.mp4
./RokidCast.app/Contents/MacOS/RokidCast --cast text  --text "Hello Rokid"
./RokidCast.app/Contents/MacOS/RokidCast --cast color --color "#1e90ff"

# side-by-side 3D video (auto-switches the glasses to 3D)
./RokidCast.app/Contents/MacOS/RokidCast --cast sbs --file Samples/rokid-3d-sbs.mp4

# head-tracked 3D object / first-person game view
./RokidCast.app/Contents/MacOS/RokidCast --cast head3d
./RokidCast.app/Contents/MacOS/RokidCast --cast game

# real-time 2D → 3D video
./RokidCast.app/Contents/MacOS/RokidCast --cast depth --file Samples/bbb-2d.mp4

# real-time screen → 3D (needs a second display to keep working)
./RokidCast.app/Contents/MacOS/RokidCast --cast screen
```

### Controls

| Key | Action |
|---|---|
| `ESC` / `⌘.` | stop casting (global in screen mode) |
| `R` | reset head-tracked view |
| `[` / `]` | decrease / increase stereo strength |
| `⌘0` | force glasses back to 2D |

The GUI exposes the same modes: choose a display, resolution, content type and
file, then **开始投屏**.

## How it works

- **Display**: DisplayPort Alt Mode, 1920×1080@60 in half-SBS mode; each eye gets
  960×1080.
- **2D/3D switching**: USB vendor control request
  `0x40/0x01, wIndex=1, wValue=mode` (`0`=2D, `1`=full-SBS, `2`=half-SBS,
  `3`=120 Hz, `4/5`=3840×1200 SBS). See [docs/PROTOCOL.md](docs/PROTOCOL.md).
- **Head tracking**: LSM6DSR IMU via HID report 17; gyro integration + gravity
  correction, calibrated on start.
- **Depth**: Depth Anything V2 Small (Core ML) at 518×518, then a Metal fragment
  shader warps the colour image per eye (DIBR) into two viewports.
- **Screen**: ScreenCaptureKit captures the non-Rokid display, excludes the app's
  own windows to avoid feedback, and feeds the same depth pipeline.

## Limitations

- Half-SBS gives 960×1080 per eye; full-SBS (3840×1080) exists but real-time depth
  on an M5 drops to ~7 fps and can destabilise a multi-display setup, so it is not
  the default.
- Depth-based stereo is 2.5D: disocclusion edges stretch, small text gets soft.
- **Single-display** screen 3D is view-only: the 3D image is warped, so click
  positions no longer match. Use a second display (open the MacBook lid or plug in
  a monitor), set the glasses as an **extended** display, then work on the Mac
  screen while the glasses show 3D.
- The Depth Anything V2 model is CC-BY-NC-4.0 (non-commercial). The rest of the
  code is MIT.

## Documentation

- [docs/PROTOCOL.md](docs/PROTOCOL.md) — USB display modes, HID IMU layout, Bayou console notes.
- [Samples/README.md](Samples/README.md) — sample media and licences.

## Credits

- Display-mode protocol and IMU layout cross-checked against
  [ar-drivers-rs](https://github.com/badicsalex/ar-drivers-rs) (MIT) and the
  Void Computing AR-glasses reverse-engineering write-ups.
- [Depth Anything V2](https://github.com/DepthAnything/Depth-Anything-V2) by Lihe Yang et al.
- Big Buck Bunny © Blender Foundation, CC-BY 3.0.

Not affiliated with Rokid. Use at your own risk.

## License

MIT for the code — see [LICENSE](LICENSE). Third-party assets and models keep
their own licences — see [NOTICE](NOTICE).
