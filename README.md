<h1 align="center">
  <img src="Dog.png" width="84" alt=""><br>
  Tog
</h1>

<p align="center">
  Mac 上的划词翻译工具。选中单词查释义，选中句子看译文。<br>
  按 <kbd>Control</kbd> + <kbd>A</kbd> 在原文旁查看，再按一次收起。
</p>

<p align="center">
  <strong><a href="https://github.com/FIERsity/tog/releases/download/v0.2.0-alpha.7/Tog-0.2.0-alpha.7-arm64.dmg">下载 Tog（DMG）</a></strong> ·
  <a href="docs/distribution.md">安装指南</a> ·
  <a href="https://github.com/FIERsity/tog/issues">反馈问题</a>
  <br>
  Apple 芯片 · macOS 13 或更新版本 · 免费开源
</p>

<p align="center">
  <img src="docs/translation.png" width="310" alt="Tog 浮窗在英文原句上方显示中文译文，旁边可以朗读和复制">
</p>

Tog 藏在菜单栏的小狗图标里。平时划词、复制、做笔记都不会弹窗。遇到拿不准的句子，还可以把有道、Google 和 AI 的译文放在一起看。

## 第一次使用

下载 DMG 就能安装，无需 Xcode。社区预览版未经 Apple 公证，macOS 可能会阻止首次打开。请先按[安装指南](docs/distribution.md)核对文件来源和校验值。

1. 打开下载的 DMG，把 **Tog** 拖进「应用程序」。推出磁盘映像，再从「应用程序」打开 Tog。
2. 点菜单栏的小狗，打开「设置 → 通用」，在「辅助功能」旁点「去授权…」。在系统设置里为刚装好的 Tog 开启权限。这项权限允许 Tog 读取选中文字，也允许它控制其他应用。
3. 选中下面这句话里的 **drift**，按 **⌃A** 查词。再按一次收起，然后选中整句，按 **⌃A** 看翻译。

> The boats drift with the tide.

只选 **drift**，Tog 会先查本机词典，显示音标、释义和例句。选中整句，就能看到「船随潮水漂流」这样的译文。点喇叭听发音，点旁边的双页图标复制译文。

- **查不到英文单词？** 打开 Mac 的「词典」App，在设置里勾选《牛津英汉汉英词典》，等它下载完成。也可以在浮窗里点「在线查询」。
- **习惯用 ⌃A 跳到行首？** 点菜单栏小狗，在「快捷键」里改用 **⌥D**（Option + D）。按 **Esc** 也能收起浮窗。

## 同一句话，几种译法

<p align="center">
  <img src="docs/comparison.png" width="310" alt="同一句话的三种译法，分别来自 DeepSeek Flash、有道和 Google，底部展开了英文原文">
</p>

1. 点菜单栏小狗，打开「设置 → 对照翻译」。点 **＋** 添加想比较的翻译服务或模型，至少选两个。拖动列表就能调整显示顺序。
2. 选中一句话，按 **⌃A**，再点浮窗里的「对照翻译」。点「原文」展开你选中的句子，点「单译」只看一份译文。
3. 如果每次都想直接看几份译文，在「设置 → 对照翻译」里打开「默认开启对照」。查单词时仍会先用本机词典。

每份译文都可以单独朗读和复制。哪一家没翻出来，点它旁边的「重试」就好。

<details>
<summary>查看对照翻译设置</summary>

<p align="center">
  <img src="docs/settings.png" width="408" alt="对照翻译设置，列表中依次为 DeepSeek Flash、有道和 Google">
</p>

</details>

## 选择翻译服务

Tog 默认用有道翻译，无需配置。中文译成英语，其他语言译成简体中文。

想换默认服务，打开「设置 → 通用 → 单译引擎」。如果只是好奇另一家会怎么翻，点浮窗里的引擎名就能临时切换。

<details>
<summary>添加 Google 翻译</summary>

1. 在自己的 Google Cloud 项目中启用 [Cloud Translation API](https://console.cloud.google.com/apis/library/translate.googleapis.com)，按[认证指南](https://docs.cloud.google.com/translate/docs/authentication)创建适用于 Basic v2 的 API 密钥。建议将密钥限制为只能调用该服务。
2. 打开 Tog 的「设置 → 通用」，在「Google 翻译」旁点「配置…」，粘贴密钥，点「保存并使用」。
3. 密钥保存在这台 Mac 的钥匙串里。点「管理…」可以更换或移除本机密钥。要让密钥彻底失效，还需到 Google Cloud 控制台撤销。

选用此服务时，译文由 [Google 翻译](https://cloud.google.com/translate) 提供。浮窗使用 [Google 提供的标识](https://docs.cloud.google.com/translate/attribution)。

</details>

<details>
<summary>通过 Magpie 使用 DeepSeek 等 AI 模型</summary>

先在 Magpie 里配置好模型并启动本机网关，再点 Tog 菜单栏小狗，打开「翻译引擎 → Magpie AI」，选择服务商和模型。想比较两个模型，可以在「设置 → 对照翻译」里分别添加。

如果看不到模型，检查 Magpie 的本机网关是否在 `127.0.0.1:3425` 运行，并允许本机无需密钥访问 `/v1/models` 和 `/v1/chat/completions`。Tog 不读取 Magpie 的密钥文件。

</details>

## 选中的文字会发给谁？

本机查词不联网。在线翻译时，Tog 会把选中的文字发给你选的服务。使用对照翻译时，多家服务都可能收到同一段文字，并分别计费。通过 Magpie 使用云端模型时，文字也会发给相应的模型服务商。请勿在线翻译敏感内容。

## 更多用法

<details>
<summary>找不到截图里的图钉、自动补译或合并选项？</summary>

截图来自主分支。上方下载的是社区预览版，下面这些功能目前需要从源码构建。

- **固定浮窗**　点图钉后，切回原应用也能继续看译文。按查询快捷键或 Esc 收起，下次查询恢复默认状态。
- **日语查词**　Tog 会参考本机日中词典和《大辞林》来识别「一期一会」这样的日语词。中日共用的词仍可能被当作中文。
- **自动补译**　在「设置 → 通用」开启「缺少中文释义时自动在线翻译」。本机查不到中文释义时，Tog 会保留已有的读音，只把这个词发给你选的单译引擎。默认关闭。
- **合并相同译文**　在「设置 → 对照翻译」开启。点合并后的引擎名可以分别查看。合并只改变显示方式，各家仍会独立翻译。
- **重复查询**　Tog 默认在内存中保留最近 3 分钟的选文和译文，最多 64 份。再次查同一段文字时，已有结果可以直接显示。在「设置 → 通用」关闭「3 分钟内复用译文」或退出 Tog 即可清空。

</details>

<details>
<summary>从源码安装、更新和运行测试</summary>

需要完整的 Xcode 和 Python 3。脚本会把 Tog 安装到 `~/Applications/Tog.app`。请避免同时运行 DMG 版和源码构建版，以免给另一份 Tog 授权。

```sh
git clone https://github.com/FIERsity/tog.git
cd tog
./sign.py --init
./install.py
./install.py --status
```

首次安装才需要运行 `./sign.py --init`。它在本机钥匙串中创建签名身份。已有签名身份的开发者也可以指定 `TOG_SIGN_IDENTITY`。后续更新请沿用同一身份，妥善保管 `~/Library/Application Support/Tog/Signing`。

以后更新时，在仓库目录运行以下命令。

```sh
git pull --ff-only
./install.py
./install.py --status
```

安装器会备份旧版，启动检查失败时自动恢复。要手动恢复，可在 `~/Library/Application Support/Tog/Backups` 中找到备份，再运行 `./install.py --rollback "/备份文件的完整路径.zip"`。

如果只想构建和测试，运行下面的命令即可，不会替换已经安装的 Tog。

```sh
./swiftpm.zsh build
./swiftpm.zsh test
/usr/bin/python3 -B test_install.py
```

以下可选测试会把固定例句发送给真实服务，可能产生费用。测试 Magpie 时请把 `provider/model` 换成自己的模型标识。

```sh
TOG_LIVE_TESTS=1 ./swiftpm.zsh test --filter LiveProviderTests
TOG_GOOGLE_LIVE=1 ./swiftpm.zsh test --filter googleLive
TOG_MAGPIE_TEST_MODEL='provider/model' ./swiftpm.zsh test --filter MagpieTests
```

</details>

## 致谢与许可

Tog 基于 [Easydict](https://github.com/tisfeng/Easydict) 的部分代码独立开发，使用 [SelectedTextKit](https://github.com/tisfeng/SelectedTextKit) 获取选中文字，使用 [Magnet](https://github.com/Clipy/Magnet) 注册快捷键。词典数据来自用户的 Mac。

[GPL v3 许可证](LICENSE) · [原作者声明与修改说明](NOTICE) · [开发路线图](ROADMAP.md)
