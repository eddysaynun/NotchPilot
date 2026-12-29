# 发布 NotchPilot

版本和构建号以 `Info.plist` 为准。正式更新面向 macOS 14+ 的 Apple 芯片 Mac。源码、本机测试包、正式包分开维护。GitHub 的草稿不会触发客户端更新。

## 准备草稿

1. 递增 `CFBundleShortVersionString` 和整数 `CFBundleVersion`，编写 `docs/releases/<版本>.md`。Sparkle 按构建号比较版本。
2. 在 Apple 芯片 Mac 上运行 `make test-updates`。它会构建本地 DMG，用临时密钥和回环地址验证更新。只有随机标识的临时测试 App 会被替换。
3. 提交并推送到 main。在干净且与远端同步的 main 上运行 `make release`，创建指向当前提交的 GitHub Release 草稿。命令需要已登录 GitHub CLI，不上传文件也不公开发布。

## 构建正式包

需要 Developer ID Application 证书、已配置的 notarytool 钥匙串配置和项目专用的 Sparkle 签名密钥。私钥只保存在钥匙串，勿提交证书或凭据。可以用以下命令核对公钥与 `Info.plist` 的 `SUPublicEDKey` 是否一致。

```sh
.build/artifacts/sparkle/Sparkle/bin/generate_keys --account com.heyedwardchen.NotchPilot.sparkle -p
APP_SIGN_IDENTITY="Developer ID Application: …" NOTARY_PROFILE="…" make release-dmg
```

从草稿对应的干净提交构建。脚本由内到外签名，分别公证应用和 DMG，装订票据并通过 Gatekeeper 评估。签名工具会挂载映像，核对应用元数据、签名和公证状态，再为 DMG 和更新清单签名。输出位于 `dist/`，不会改动线上清单。

## 上线

1. 在另一台 Mac 上验证首次安装和已有版本升级。检查 `dist/appcast.xml` 中的版本、构建号、下载链接和大小。
2. 仅将经过公证的 DMG 和对应的 SHA-256 文件上传到草稿，再确认发布。不要上传 `-local.dmg`、构建中间 ZIP 或任何私钥。

```sh
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
file="NotchPilot-$version-arm64.dmg"
(cd dist && shasum -a 256 -c "$file.sha256")
gh release upload "v$version" "dist/$file" "dist/$file.sha256"
```

3. 发布后匿名下载正式包并与本地原件逐字节比对。确认下载有效再复制签名清单，单独提交并推送 `updates/appcast.xml` 到 main。禁止手工编辑或重新格式化已签名的 XML。

```sh
curl -fLsS "https://github.com/eddysaynun/NotchPilot/releases/download/v$version/$file" -o dist/download.dmg
cmp "dist/$file" dist/download.dmg && cp dist/appcast.xml updates/appcast.xml
```

4. 匿名获取 `SUFeedURL` 并检查与提交内容一致，在旧版本上验证「检查更新」。如果需要暂停推送，恢复经过签名的上一份清单。修复版本的构建号仍需递增。

## 手动下载渠道

GitHub Actions 的 Release 工作流与 Sparkle 更新源分开。仅当需要提供未经 Apple 公证的手动下载版时使用此渠道。工作流限 main 分支，默认 `dry_run=true`，只构建、验证和预览说明。可在本机运行 `make github-dmg` 复现。

明确取消 `dry_run` 后，工作流会创建草稿或使用同一提交、相同版本说明且没有附件的草稿。校验附件摘要后公开发布 `-manual.dmg` 和校验文件，再匿名下载比对。发布说明包含签名和公证状态。流程不会写入正式更新清单。一个版本只能发布一次，后续公证包使用新的版本号和构建号。
