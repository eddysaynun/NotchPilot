**Apple Silicon · macOS {{minimum}}+ · Build {{build}}**

> [!WARNING]
> {{signing_zh}}
>
> {{signing_en}}

{{changes}}

## 安装与升级 / Installation

下载 DMG 和同名的 SHA-256 文件，在下载目录运行以下命令，确认结果为 `OK`。退出 NotchPilot，将应用拖至 `~/Applications`。升级时请保留原安装位置，安装后推出磁盘映像。

Download the DMG and checksum. Verify both files in the download directory. Quit NotchPilot, drag the app to `~/Applications` or replace your existing copy in place, then eject the disk image.

```sh
shasum -a 256 -c NotchPilot-{{version}}-arm64.dmg.sha256
```
