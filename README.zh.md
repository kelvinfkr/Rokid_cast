<p align="center">
  <img src="docs/icon.png" width="128" alt="RokidCast 图标">
</p>

# RokidCast

[English](README.md) | **简体中文**

![License: Play Only](https://img.shields.io/badge/license-Play%20Only-red)

**打开软件，Mac 屏幕直接变 3D；眼镜自动切到 3D，退出自动回 2D。**

RokidCast 是 macOS 上的 **Rokid Max 空间 3D 工具箱**：投屏、左右眼 3D、IMU 头部追踪、
实时深度 2D→3D，以及把整块屏幕实时变成 3D。

<p align="center">
  <img src="docs/images/ui.png" width="560" alt="RokidCast control panel">
</p>

## 一开就 3D

- 开始投屏时，RokidCast 通过 **USB 厂商控制请求**让眼镜进入 Half-SBS 3D —— 不用按眼镜上的亮度键。
- 屏幕 3D 模式用 **ScreenCaptureKit** 抓 Mac 屏，**Depth Anything V2** 估深度，
  **Metal DIBR** 合成左右眼，实时投到眼镜。
- 停止或按 `ESC`，自动切回 2D。

## 功能一览

| 模式 | 说明 |
|---|---|
| `screen` | **屏幕 3D**：Mac 屏幕实时变 3D，眼镜自动切 3D |
| `depth` | **普通视频实时 2D→3D**：不用找 SBS 片源 |
| `sbs` | 播放左右眼 SBS 3D 视频，自动切 3D |
| `head3d` | 实时 3D 物体 + 头部追踪，转头换视角 |
| `game` | 第一人称霓虹隧道，无限长，头动看四周 |
| `pattern` / `image` / `video` / `text` / `color` | 测试图、图片、视频、文字、纯色投屏 |

- 自动 2D/3D 切换，不用碰眼镜
- 分辨率切换（1080p / 900p / 720p）
- `[` / `]` 调立体强度，`R` 重置视角，`ESC` / `⌘.` 退出
- 头部追踪来自眼镜里的 LSM6DSR IMU（HID report 17）
- 界面中英双语：跟随系统 / 中文 / English

## 截图

| 控制面板 | SBS 3D 测试图 |
|---|---|
| ![](docs/images/ui.png) | ![](docs/images/sbs-test.png) |
| **头部追踪 3D** | **第一人称游戏视角** |
| ![](docs/images/head3d.jpg) | ![](docs/images/game.jpg) |
| **普通视频实时 2D→3D** | |
| ![](docs/images/depth3d.jpg) | |

## 快速开始

### 环境

- macOS 14+
- Xcode Command Line Tools（`swift`、`clang`）
- Rokid Max（USB-C DisplayPort Alt Mode）
- 可选：Depth Anything V2 Small Core ML 模型（约 47 MB，CC-BY-NC-4.0）

### 构建

```bash
git clone https://github.com/kelvinfkr/Rokid_cast.git
cd Rokid_cast

# 屏幕 3D / 实时 2D→3D 需要深度模型（非商业许可）
./scripts/fetch-depth-model.sh

./build.sh
open RokidCast.app
```

### 运行

```bash
# 屏幕 3D（需要第二块屏才能边操作边看）
./RokidCast.app/Contents/MacOS/RokidCast --cast screen

# 普通视频实时 2D→3D
./RokidCast.app/Contents/MacOS/RokidCast --cast depth --file Samples/bbb-2d.mp4

# SBS 3D 视频
./RokidCast.app/Contents/MacOS/RokidCast --cast sbs --file Samples/rokid-3d-sbs.mp4

# 头动 3D / 游戏视角
./RokidCast.app/Contents/MacOS/RokidCast --cast head3d
./RokidCast.app/Contents/MacOS/RokidCast --cast game
```

`--list` 查看屏幕与可用分辨率；`--duration 5` 自动退出。

## 屏幕 3D 的正确用法

单屏下 3D 画面是扭曲的，**点击位置对不上**，只能观看。要边操作边看：

1. 打开 MacBook 盖子或接一台显示器
2. 把 Rokid Max 设为「扩展显示器」，不要镜像
3. 运行 `--cast screen`

RokidCast 会抓 Mac 屏、投到眼镜；你在 Mac 屏上正常用触控板和键盘，眼镜只是 3D 视图。

## 性能（M5 / 10 核 GPU / 24GB）

| 模式 | 渲染 | 深度 |
|---|---|---|
| 视频实时 2D→3D | 60 fps | ~45 fps |
| 屏幕 3D | ~50 fps | ~22 fps |
| 游戏 / 头动 3D | 60 fps | — |

## 工作原理

- **显示**：DisplayPort Alt Mode，Half-SBS 1920×1080@60，每眼 960×1080
- **2D/3D 切换**：`0x40/0x01, wIndex=1, wValue=mode`（0=2D、1=Full-SBS、2=Half-SBS、3=120Hz）
- **头部追踪**：LSM6DSR，HID report 17，陀螺仪积分 + 重力校正
- **深度**：Depth Anything V2 Small 518×518 → Metal fragment shader 逐眼 DIBR
- **屏幕**：ScreenCaptureKit 抓非 Rokid 屏，排除本 App 窗口防止自反馈

协议细节见 [docs/PROTOCOL.md](docs/PROTOCOL.md)。

## 限制

- Half-SBS 每眼 960×1080；Full-SBS 3840×1080 也存在，但实时深度在 M5 上只有 ~7 fps，
  且可能破坏双屏布局，默认不用
- 深度转 3D 是 2.5D：遮挡边缘会拉伸，小字会变软
- 单屏屏幕 3D 只能看，不能准确点
- 深度模型 CC-BY-NC-4.0（非商业）；代码 MIT

## 作者

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/avatar-kairui.png" width="96" alt="Kairui Feng"><br>
      <b>冯恺睿 Kairui Feng</b><br>
      <a href="https://github.com/kelvinfkr">@kelvinfkr</a> · SII
    </td>
    <td align="center" width="50%">
      <img src="docs/images/avatar-mask.png" width="96" alt="Mask Yuan"><br>
      <b>Mask Yuan</b><br>
      <a href="https://github.com/maskyuanzh">@maskyuanzh</a> · SII
    </td>
  </tr>
</table>

## 许可

**只能玩。** 代码采用 [RokidCast 仅限娱乐许可证](LICENSE)：可以自己跑、自己改、自己学，
但**不能商用、不能重新分发、不能训练 AI、不能用于生产或安全关键场景**，也没有任何担保——
它是个玩具，可能把眼镜搞坏。

第三方素材/模型仍按各自许可，见 [NOTICE](NOTICE)。
本项目与 Rokid 官方无关。
