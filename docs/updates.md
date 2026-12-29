# 发布 NotchPilot

正式安装包由 GitHub Actions 的 macOS 运行器构建。Release 只使用当前 main 提交通过 CI 的那份 DMG。开发机无需签名密钥、Swift 或打包工具，使用 GitHub 网页即可发布。

## 准备版本

1. 在 `Info.plist` 中递增版本号和整数构建号，在 `docs/releases/<版本>.md` 编写中英文说明。Sparkle 按构建号比较版本。
2. 将改动合入 main。PR 会运行测试和编译。推送到 main 会运行检查、构建 DMG、用临时密钥测试更新，并保存 DMG 和 SHA-256 文件 14 天。标签推送以及只修改 `updates/appcast.xml` 的提交不触发 CI。
3. 打开 [Actions → Release](https://github.com/eddysaynun/NotchPilot/actions/workflows/release.yml)，选择 main，在 Run workflow 中选择模式。也可在与远端同步的干净 main 上使用下列命令。需要已登录的 GitHub CLI。

| 模式 | 命令 | 行为 |
| --- | --- | --- |
| verify（默认） | `make release-check` | 验证 CI 产物、当前清单、公钥与签名能力，预览说明，无公开变更 |
| draft | `make release` | 验证后创建无附件草稿，便于核对版本和目标提交 |
| publish | `make publish` | 对已验证的产物和清单签名，发布 GitHub Release 和 Sparkle 更新 |

本地命令仅提交工作流请求。成功提交请求后，在 Actions 中查看实际结果。无需先运行 verify 或 draft。单独的 `make dmg` 供本机测试，产物不能用于上述发布。

## 发布顺序

Release 等待当前提交的 main 推送 CI 完成。缺少 CI、失败或取消都会阻止发布。通过后按提交、运行 ID 与重跑次数下载唯一产物，验证归档摘要、DMG 校验和、应用元数据、架构和代码签名。开始签名和发布前会再次检查提交及 CI 状态。不会重新打包。

私钥存放在 GitHub 的 `release` 环境 Secret `SPARKLE_PRIVATE_KEY`，部署分支限定为 main。工作流仅在签名步骤注入私钥，通过标准输入交给 Sparkle。切勿将私钥写入仓库、日志或构建产物。请保留钥匙串备份。当前应用使用 ad hoc 签名，尚未使用 Apple Developer ID 或公证。

publish 会核对构建号、草稿、附件摘要和标签。只有公开下载文件与 CI 产物逐字节相同，才会更新 `updates/appcast.xml`。GitHub 将检查 main 仍指向指定提交，然后单独提交清单。脚本还会比对公开清单。发布后可以正常快进拉取 main。

## 发布中断

- CI 产物过期时，重新运行原提交的 CI，成功后重新发起 Release。发布中 main 前移或 CI 重新运行时，先确认目标版本和最新提交。
- 已有标签、不同提交的草稿或同名附件时，流程会停止。请先核对远端状态，避免覆盖已发布文件。
- 已公开发布但清单未更新时，保留原始 DMG，核对标签、附件校验和与签名后恢复清单。若仅为公共缓存未刷新，稍后再核对 `SUFeedURL`。不要重建同版本的包或手工修改已签名的 XML。
- 暂停推送可恢复上一份签名清单。已安装的应用不会降级，后续修复版本的构建号仍需递增。
