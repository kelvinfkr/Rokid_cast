# Rokid Max USB protocol notes

Verified on a Rokid Max engineering sample: firmware **0.23**, PCBA 4, build 2023-04-27.

## Identification

| item | value |
|---|---|
| USB VID / PID | `0x04D2` / `0x162F` |
| USB product | `Rokid Max` |
| serial | e.g. `1501082342004949` |
| display | DisplayPort Alt Mode, EDID vendor `LBT` |
| debug console | CDC ACM `/dev/cu.usbmodem*`, 9600 8N1 |
| HID | vendor page `0xFF00`, report IDs 1 (out), 2/3/4/17 (in) |

## Display modes

Set with a vendor control transfer to the **device**:

```text
bmRequestType = 0x40 (Out | Vendor | Device)
bRequest      = 0x01
wValue        = mode
wIndex        = 0x01
data          = [0x00], wLength = 1
```

Read back:

```text
bmRequestType = 0xC0 (In | Vendor | Device)
bRequest      = 0x81
wValue        = 0
wIndex        = 0x01
wLength       = 64      # result[1] is the mode
```

| mode | meaning |
|---|---|
| 0 | 2D, 1920×1080@60 |
| 1 | full SBS, 3840×1080@60 |
| 2 | half SBS, 1920×1080@60 |
| 3 | 2D, 1920×1080@120 |
| 4 | SBS, 3840×1200@90 |
| 5 | SBS, 3840×1200@60 |

In half-SBS the bridge maps the left 960×1080 to the left panel and the right
960×1080 to the right panel, stretching each to 1920×1080.

After `mode 1` the display re-enumerates and macOS offers a 3840×1080 mode.
On this M5 sample, live depth at 3840×1080 was too slow (~7 fps) and could
deactivate the built-in display, so RokidCast stays on half-SBS by default.

## HID IMU (report 17)

64-byte input report, little-endian, RUB frame (X right, Y up, Z back),
same as Android sensor coordinates.

| offset | type | meaning |
|---|---|---|
| 0 | u8 | report id = 17 |
| 1 | u64 | timestamp (µs, device time) |
| 9 | f32 ×3 | accelerometer (m/s²), ~(0, 9.81, 0) upright |
| 21 | f32 ×3 | gyroscope (rad/s), turning left is +Y |
| 33 | f32 ×3 | magnetometer (µT) |
| 45 | u8 | keys |
| 46 | u8 | proximity |
| 48 | u64 | vsync timestamp |
| 59 | u8 | brightness |
| 60 | u8 | volume |

Report 4 carries one sensor per packet (`sensor_type` 1=accel, 2=gyro, 3=mag).

## Bayou debug console

A 9600-baud CDC console with `version`, `lsmod`, `ps`, `reboot rom|restore|factory|normal`,
`md`/`mm`, SPI/I2C/GPIO commands and more. Read-only queries are safe; avoid
`mm`, `erase`, `setenv`, `i2c-write*`, `spi-write` and `reboot` unless you know
what you are doing. `reboot rom` is the ROM download entry; no public image or
macOS flasher exists. See the Console section of the project notes.
