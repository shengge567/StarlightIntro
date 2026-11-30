# Starlight Intro

给 ChatGPT 桌面窗口加一段可以自己更换的 MP4 开场动画。默认片长 14.8 秒，银发角色持剑登场，左侧的烟花聚成六环图案。播放完毕后，可以保留一层能点击穿透的动态背景。

**[下载 macOS App（Apple 芯片，macOS 13 或更高版本）](https://github.com/shengge567/StarlightIntro/raw/refs/heads/main/Downloads/StarlightIntro-arm64.zip)**

## 开始使用

1. 解压 ZIP，把 **Starlight Intro.app** 拖到「应用程序」并打开。控制菜单在 Mac 菜单栏的 ✨ 图标里。
2. 点 **打开 ChatGPT 并播放**。也可以点 **单独预览** 直接看效果。
3. 要使用自己的动画，点 **选择开场 MP4…**，选择含有可播放视频轨道的 MP4 文件。App 会预览新片，并按它的实际长度播放。更换配音或字幕时，请将它们包含在 MP4 中。
4. 要切回自带影片，点 **恢复默认开场**。音量、背景浓度、自动播放及播放后的动态背景都可以在同一菜单里调整。

导入的视频保存在本机的 `~/Library/Application Support/StarlightIntro/Opening.mp4`。导入完成后可以移动原文件。自定义影片替换开场，片尾的银发动态背景由单独的发束模型绘制，可从菜单关闭。

## 从源码构建

安装 Apple 的 Xcode Command Line Tools，在 macOS 上运行：

```sh
./build.sh
```

应用生成在 `build/Starlight Intro.app`，可分发的 ZIP 位于 `Downloads/`。脚本针对当前 Mac 的架构编译，使用本机临时签名。预编译下载包未经过 Apple 公证。如果 macOS 阻止打开，也可以从源码在自己的 Mac 上构建。

Swift 源码位于 `Sources/`。制作自带影片的定制版时，替换 `Resources/CinematicIntro.mp4`，再运行构建脚本。普通用户直接使用菜单即可。

## 许可

程序源码按 [MIT 许可证](LICENSE) 开放。ChatGPT 和 OpenAI 标识属于各自权利人。本项目是独立的 macOS 工具。
