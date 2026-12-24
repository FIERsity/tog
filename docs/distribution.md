# 在 Mac 上直接安装 Tog

预编译的 Tog.app 可以直接运行。普通用户无需安装 Xcode、SwiftPM 或 Python。当前源码要求 macOS 13 或更新版本。构建脚本默认生成构建机架构的程序，Apple 芯片上的 arm64 构建仅面向 Apple 芯片 Mac。Intel 支持需要另行构建、测试和标注。

## 给使用者

正式版发布后，从 [GitHub Releases](https://github.com/FIERsity/tog/releases) 下载与你的 Mac 匹配的已公证 DMG。打开磁盘映像，将 Tog 拖到「应用程序」，推出映像，再从「应用程序」启动。小狗图标会出现在菜单栏。打开小狗 →「设置 → 通用」，授权辅助功能，再选中文字按 **⌃A**。

升级前先退出旧版，替换同一位置的 Tog。曾自行构建过 Tog 的用户要留意本机签名与正式签名的差异，系统可能要求重新授权。请避免保留多个同名副本。Google 翻译须自行配置密钥，Magpie 模型需要在本机运行网关。

## 给维护者

### 本机试装

已有本机签名版时，可在仓库根目录执行以下命令。

```sh
./make-dmg.zsh --preview ~/Applications/Tog.app ./Tog-preview.dmg
```

预览包用于验证文件布局和拖放安装。它沿用本机签名，未经过 Apple 公证，请勿作为正式版发布。现有用户不必重复安装。

### 正式分发

1. 使用 Apple Developer Program 的 [Developer ID Application 证书](https://developer.apple.com/help/account/certificates/create-developer-id-certificates)，在构建机上准备对应私钥。按 [Apple 公证说明](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow) 将公证凭据保存到本机钥匙串。下例使用配置名 `Tog-Notary`。
2. 在干净的版本提交上跑完 README 中的测试，核对版本号和构建号。使用证书完整名称，构建启用强化运行时和安全时间戳的应用。下列示例以 arm64 为例。

```sh
export TOG_SIGN_IDENTITY='Developer ID Application: Your Name (TEAMID)'
out=$(mktemp -d)
./package.zsh "$out/Tog.app"
lipo -archs "$out/Tog.app/Contents/MacOS/Tog"
./make-dmg.zsh --distribution "$out/Tog.app" "$out/Tog-arm64.dmg"
```

3. 核对输出后单独提交给 Apple。确认返回 **Accepted** 后，再附加公证票据和校验。打包脚本不会上传文件。

```sh
cd "$out"
xcrun notarytool submit Tog-arm64.dmg --keychain-profile Tog-Notary --wait
```

```sh
xcrun stapler staple Tog-arm64.dmg
xcrun stapler validate Tog-arm64.dmg
spctl --assess --type open --context context:primary-signature --verbose Tog-arm64.dmg
shasum -a 256 Tog-arm64.dmg > Tog-arm64.dmg.sha256
```

4. 按 [Apple 分发测试建议](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution)，在没有安装开发工具的干净 Mac 上用浏览器下载候选包，验证首次打开、辅助功能授权、查词、翻译、更新和签名。测试通过后，在同一版本的 GitHub Release 提供 DMG、SHA-256、完整对应源码和构建脚本，并保留 LICENSE、NOTICE 和第三方许可。发布前复核所用翻译服务的分发条款与数据处理说明。
