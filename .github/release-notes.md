**Apple Silicon · macOS {{minimum}}+ · Build {{build}}**

{{changes}}

## 安装 / Installation

下载 DMG 和同名的 SHA-256 文件，在下载目录运行以下命令，确认结果为 `OK`。打开 DMG，将 NotchPilot.app 拖到窗口中的「应用程序」文件夹。复制完成后，推出磁盘映像，从「应用程序」中打开 NotchPilot。

Download the DMG and checksum file. Run the command below in your download folder and check for `OK`. Open the DMG and drag NotchPilot.app to the Applications folder in the same window. Once copying finishes, eject the disk image and open NotchPilot from Applications.

```sh
shasum -a 256 -c NotchPilot-{{version}}-arm64.dmg.sha256
```
