# 发布 NotchPilot

GitHub Release 和 Sparkle 使用同一个 Apple 芯片 DMG。正式更新使用本机钥匙串里的 EdDSA 密钥签名。未公证的版本使用 ad hoc 应用签名，首次安装仍可能受 macOS 限制。

## 发布前

1. 在 `Info.plist` 里递增版本号和整数构建号，在 `docs/releases/<版本>.md` 写中英文说明。Sparkle 按构建号比较版本。
2. 提交并推送到 main，确认 CI 通过。GitHub Actions 的 Release 工作流可手动运行打包、临时密钥升级测试和说明预览，仅有仓库读取权限。也可在本机运行 `make github-dmg`。
3. 发布机需要 Apple 芯片、Swift 6、Python 3.10+、已登录的 GitHub CLI 和原有签名密钥。可用下面的命令核对公钥与 `SUPublicEDKey` 一致。请妥善备份私钥，勿将它提交到仓库或上传到 CI。

```sh
.build/artifacts/sparkle/Sparkle/bin/generate_keys --account com.heyedwardchen.NotchPilot.sparkle -p
```

## 发布

从干净且与 GitHub 同步的 main 运行 `make publish`。如需提前准备无附件草稿，可先运行 `make release`。若已有正式标签、不同提交的草稿或同名附件，发布会停止。

- 构建并验证 DMG、应用身份和架构，运行核心检查、签名篡改测试及一次性应用的退出安装测试。
- 比对钥匙串公钥、现有清单签名和构建号，分别签名并验证 DMG 与新清单。签名保存在 XML 内，SHA-256 文件供手动下载核对。
- 校验草稿附件摘要后发布 GitHub Release，匿名回下载并比对文件。只有下载验证通过，脚本才会单独提交并推送 `updates/appcast.xml`，再检查公开清单的内容。

如已执行 `make github-dmg`，可用 `python3 -B scripts/github_release.py --sign` 在本地演练签名。核对后在同一干净提交上使用 `python3 -B scripts/github_release.py --publish` 发布这份已验证的包。不要在两次操作间更换构建产物。

## 可选 Apple 公证

配置 Developer ID Application 证书和 notarytool 钥匙串配置后，可改用以下流程。公证模式额外验证装订票据和 Gatekeeper 评估，不会自动回退到未公证包。

```sh
APP_SIGN_IDENTITY="Developer ID Application: …" NOTARY_PROFILE="…" make release-dmg
python3 -B scripts/github_release.py --notarized --publish
```

## 发布中断

如果 GitHub 已发布而更新清单尚未上线，保留原始 `dist/`。核对标签、公开 DMG、校验文件和签名，确认与本地签名时完全一致再单独提交 `dist/appcast.xml` 到 `updates/appcast.xml`。若清单已推送但公共缓存未刷新，稍后再次比对 `SUFeedURL`。不要重建同版本的包或手工修改已签名的 XML。

暂停更新时恢复上一份已签名清单。这不会降级已安装的应用，后续修复仍需使用更高的构建号。
