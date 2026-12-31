# 发布更新

[下载按钮](../README.md#下载与安装)和应用内更新共用 [GitHub Releases](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases)。正式版、Alpha 和 Beta 都保留三个附件，文件名固定。

| 附件 | 用途 |
| --- | --- |
| `Pier06-macOS.zip` | 包含 Apple 芯片和 Intel 两种架构的应用，供手动安装和应用内更新使用 |
| `appcast.xml` | Sparkle 签名清单，包含应用标识、版本、最低系统版本、下载地址和安装包签名 |
| `SHA256SUMS.txt` | 手动下载后的校验文件 |

下载入口使用 `releases/latest/download/Pier06-macOS.zip`，应用从 `releases/latest/download/appcast.xml` 检查更新。所有版本都使用 Sparkle 默认渠道，按构建号判断新旧。清单中的 ZIP 地址绑定到对应的 Git 标签。仓库和发布附件需要允许匿名读取。

## 本地试装

在 macOS 项目根目录执行 `./Scripts/release.sh --download-only`。在 `build/download/vX.Y.Z/` 中可找到通用 ZIP 和校验文件。默认使用本地临时签名，适合在构建用的 Mac 上试装。这个命令不读取更新签名私钥，也不生成清单。

## 准备版本

1. 在 [Info.plist](../Scripts/Info.plist) 更新三段版本号 `CFBundleShortVersionString`。测试版增加字符串 `Pier06Prerelease`，例如 `alpha.1` 或 `beta.2`。正式版移除该键。每次发布都要递增整数构建号 `CFBundleVersion`，包括从 Alpha 到 Beta 再到正式版，以及曾经撤回的构建。运行[自动化测试和窗口自检](testing.md)。
2. 确认登录钥匙串里有与 `SUPublicEDKey` 配对的 [Sparkle 签名密钥](https://sparkle-project.org/documentation/)。账户名与应用标识 `local.pier06.studio` 一致。已有用户依赖这个公钥。请保管好原密钥，不要在每次发布时重新生成，也不要将私钥放进仓库或发布附件。
3. 公开分发推荐使用 Developer ID Application 签名和 [Apple 公证](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)。准备好 `notarytool` 钥匙串配置后，将下面两个变量设成本机的身份和配置名称，然后打包。

```sh
export PIER06_CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
export PIER06_NOTARY_PROFILE="pier06-notary"
./Scripts/release.sh
```

未设置这两个变量时，直接运行 `./Scripts/release.sh` 会使用本地临时签名，跳过 Apple 公证。首版 1.0.0 采用此方式。macOS 可能阻止首次打开，请在下载页和发布说明中注明签名状态与[安装方法](../README.md#安装包与更新)。

[打包脚本](../Scripts/package.sh)签名应用。[发布脚本](../Scripts/release.sh)在配置了公证时提交公证并将票据附到应用。两种方式都会重新解包，核对签名和版本，再生成并验证清单与 ZIP 的 Sparkle 签名。首次读取密钥时，macOS 可能需要在已解锁的桌面上确认。

脚本只生成本地文件，不创建 Git 标签或发布版本。检查通过后文件写入 `build/release/vX.Y.Z/`。如同名目录已存在，脚本会停止。不要直接编辑生成的 XML 或重新压缩 ZIP，否则签名会失效。

## 上传到 GitHub Releases

先将对应源码及同名标签推送到 GitHub。确认脚本校验通过、发布说明与实际签名和公证状态一致。可以在 Releases 页面创建草稿，也可以在项目根目录执行以下命令。

```sh
version=$(plutil -extract CFBundleShortVersionString raw -o - Scripts/Info.plist)
if stage=$(plutil -extract Pier06Prerelease raw -o - Scripts/Info.plist 2>/dev/null); then
  version="$version-$stage"
fi
dir="build/release/v$version"
(cd "$dir" && shasum -a 256 -c SHA256SUMS.txt) &&
  gh release create "v$version" --draft --verify-tag --title "Pier 06 $version" \
    --generate-notes "$dir/Pier06-macOS.zip" "$dir/appcast.xml" "$dir/SHA256SUMS.txt"
```

核对草稿中的三个附件、版本号和构建号。所有版本都设为 Latest，以便已安装的应用能检查到更新。[GitHub 不允许将 Pre-release 设为 Latest](https://docs.github.com/en/rest/releases/releases#update-a-release)，因此在标签、发布标题和更新说明中明确标注 Alpha 或 Beta，保留测试版提示。

```sh
gh release edit "v$version" --draft=false --prerelease=false --latest
```

验证 Latest 的清单和下载，核对 ZIP 的 SHA-256 与 Sparkle 签名。从旧版本检查更新，确认提示的版本号、测试阶段与发布页一致。

## 独立分发

独立发布派生版本时，请同时更换 [Info.plist](../Scripts/Info.plist) 中的应用标识、`SUFeedURL`、`SUPublicEDKey`、源码中的 `StudioBrand.bundleIdentifier` 和文档下载地址。首次为新标识建立签名密钥时，先运行打包脚本，再使用 `tmp/swift-build/artifacts/sparkle/Sparkle/bin/generate_keys --account "$BUNDLE_ID"`（`BUNDLE_ID` 为新应用标识），只把输出的公钥写入配置。
