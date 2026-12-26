# 在 Mac 上直接安装 Tog

预编译的 Tog.app 可以直接运行。普通用户无需安装 Xcode、SwiftPM 或 Python。当前源码要求 macOS 13 或更新版本。构建脚本默认生成构建机架构的程序，Apple 芯片上的 arm64 构建仅面向 Apple 芯片 Mac。Intel 支持需要另行构建、测试和标注。

## 给使用者

### 免费社区预览版

仅限 Apple 芯片 Mac。社区预览版使用 ad hoc 临时签名，没有 Apple Developer ID，也未经过 Apple 公证。签名无法认证开发者身份，macOS 可能会阻止启动。

1. 从 [FIERsity/tog 的发布页面](https://github.com/FIERsity/tog/releases/tag/v0.2.0-alpha.7) 下载 `Tog-0.2.0-alpha.7-arm64.dmg` 和 `SHA256SUMS.txt`。在下载目录运行下列命令，核对第一行校验值与发布页上的值一致。校验值只能帮助确认文件是否一致。
2. 打开 DMG，把 Tog 拖入「应用程序」。推出磁盘映像，再从「应用程序」启动。
3. 如果 macOS 提示无法验证开发者，请先确认文件来源、校验值和风险。只有确定信任后，才可按 [Apple 的操作说明](https://support.apple.com/zh-cn/102445) 在「系统设置 → 隐私与安全性」查看是否有「仍要打开」选项。若提示文件已损坏、包含恶意软件或校验失败，请停止安装。请勿关闭系统安全防护。
4. 打开菜单栏小狗 →「设置… → 通用」，在系统设置中为刚安装的 Tog 授予辅助功能权限。该权限可读取选文并控制其他应用。选中文字按 **⌃A** 查询，再按一次收起。
5. 单词优先查本机词典。alpha.8 及以上版本可选择自动补译，开启后缺少中文释义的外语单词可能会发送至单译引擎。短语和句子默认发送给有道。启用对照时，选文会发送到所选的各项服务。Google 需要自己的 API 密钥，Magpie 需要本机网关。请勿提交敏感内容。

```sh
cd ~/Downloads
shasum -a 256 Tog-0.2.0-alpha.7-arm64.dmg
cat SHA256SUMS.txt
```

升级时先退出旧版，再替换同一路径的 Tog。临时签名随构建变化，系统可能要求重新授权。请避免同时安装社区版与本机源码构建版。已有稳定本机签名版的用户可继续使用原安装脚本更新。

## 给维护者

### 构建未公证社区版

从对应的干净提交构建。以下命令适用于 Apple 芯片构建机。社区模式独立于本机签名身份，不修改已安装的应用。打包脚本拒绝把使用个人签名的应用当作社区版。

```sh
out=$(mktemp -d)
./package.zsh --community "$out/Tog.app"
lipo -archs "$out/Tog.app/Contents/MacOS/Tog"
./make-dmg.zsh --community "$out/Tog.app" "$out/Tog-0.2.0-alpha.8-arm64.dmg"
(cd "$out" && shasum -a 256 Tog-0.2.0-alpha.8-arm64.dmg > SHA256SUMS.txt)
```

在同一 GitHub 预发布中提供匹配的源代码、构建脚本、依赖源码与许可证，并说明架构、签名方式、权限、网络服务和验证范围。请勿上传钥匙串、密钥、个人构建目录或本机预览包。

### 本机试装

已有本机签名版时，可在仓库根目录执行以下命令。

```sh
./make-dmg.zsh --preview ~/Applications/Tog.app ./Tog-preview.dmg
```

预览包用于验证文件布局和拖放安装。它沿用本机签名，未经过 Apple 公证，请勿作为正式版发布。现有用户不必重复安装。

### 可选的 Developer ID 签名和公证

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
