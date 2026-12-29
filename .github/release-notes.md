**Apple Silicon · macOS {{minimum}}+ · Build {{build}}**

> [!WARNING]
> 仅供手动下载。安装包使用本地签名，未经 Developer ID 签名和 Apple 公证。请确认来源并核对文件，校验失败或系统提示恶意软件时请勿安装。此包不会通过 Sparkle 推送。
>
> Manual download only. This build is ad hoc signed and has no Developer ID signature or Apple notarization. Verify the source and checksum before installation. This build is excluded from the Sparkle feed.

{{changes}}

## 安装与升级 / Installation

下载 DMG 和同名的 SHA-256 文件，在下载目录运行以下命令，确认结果为 `OK`。退出 NotchPilot，将应用拖至 `~/Applications`。升级时请保留原安装位置，安装后推出磁盘映像。

Download the DMG and checksum. Verify both files in the download directory. Quit NotchPilot, drag the app to `~/Applications` or replace your existing copy in place, then eject the disk image.

```sh
shasum -a 256 -c NotchPilot-{{version}}-arm64-manual.dmg.sha256
```
