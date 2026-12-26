<p align="center">
  <img src="Dog.png" width="96" alt="Tog">
</p>

# Tog

macOS 菜单栏查词和翻译工具。选中文字，按 **⌃A** 查看，再按一次收起。普通划词不会弹出图标，也不会发起查询。可选用有道、[Google 翻译](https://cloud.google.com/translate) 或 Magpie AI。

<p align="center">
  <img src="docs/translation.png" width="310" alt="Tog 用 macOS 原生浮窗展示中文译文和英文原文">
</p>

**[下载 Tog 0.2.0-alpha.7 社区预览版（DMG）](https://github.com/FIERsity/tog/releases/download/v0.2.0-alpha.7/Tog-0.2.0-alpha.7-arm64.dmg)** · Apple 芯片 · macOS 13+ · 免费开源 · 未经 Apple 公证

首次使用请阅读[安装与安全提示](docs/distribution.md)。下载预编译版本无需 Xcode。

**[开发路线图](ROADMAP.md)** · 本文截图和标注 alpha.8 的功能来自 main 分支的开发版。上方 DMG 仍是 alpha.7。

## 使用

- **查词**　英文单词优先查询本机《牛津英汉汉英词典》，显示音标、中文释义和双语例句。默认未命中时可手动在线查询。alpha.8 可开启自动补译。可在 macOS「词典」设置中启用并下载该词典。
- **翻译**　短语和句子默认使用有道。外语译为简体中文，中文译为英语。译文在上，原文在下。可以分别选取和朗读，点双页图标复制译文。长文分区滚动，超过 5000 个 UTF-16 单位时不会提交。
- **对照**　选好至少两个引擎后，点原文旁的「对照翻译」即可同时查看多份译文。点「单译」返回。
- **收起**　再按一次快捷键、按 Esc 或点击留白。正在读取选文时再次按键也会取消查询。已发出的请求可能已由服务商接收。
- **切换快捷键**　点击菜单栏的小狗 →「快捷键」可以改用 **⌥D**，让编辑器保留 ⌃A 跳到行首的行为。两个快捷键都支持再次按下收起。
- **定位**　浮窗尽量贴近选区。只能取得文字时，在指针附近显示。只有完整可见且高度合适的单词选区会标黄。不同应用对辅助功能的支持程度不同。

### alpha.8 浮窗与查词

日语查词使用本机日中词典和《大辞林》。对「一期一会」「花吹雪」等 3 至 12 字的纯汉字选词，Tog 会先核对完整词条和日语读音，再决定是否按日语查词。遇到「自由自在」等同时收录在中文词典中的词时优先按中文处理。识别结果取决于已安装的词典，缺乏上下文时仍可能误判。

短句按选文收窄，译文陆续返回时保持宽度不变。长段落对照时，如果空间足够，两到三份译文可分别滚动。将鼠标移到朗读或复制图标上会突出显示按钮。

- **自动补译**　在「设置 → 通用」开启「缺少中文释义时自动在线翻译」（默认关闭）。按查询快捷键后，外语单词没有本机中文释义且没有可复用的译文时，Tog 只把这个词发给单译引擎，可能产生费用。已有读音会保留。即使开启了默认对照，单词也只请求一家。中文查英文仍由用户手动发起在线查询。
- **临时固定**　点图钉后可以切回原应用，点击空白会保留浮窗。再点图钉恢复普通模式。按 **⌃A** 或 **Esc** 随时收起，下次查询默认不固定。
- **合并相同译文**　在「设置 → 对照翻译」开启「合并完全相同的译文」。点击合并的引擎名称可分别查看，点底部叠放图标重新合并。此选项默认关闭，只改变展示方式，各引擎仍独立查询。
- **短期复用**　默认在内存中保留最多 64 份完整译文及对应选文，每份从完成时起保留 3 分钟。每个引擎的结果各占一份。相同选文、语言方向、引擎、模型和任务命中时不再请求。失败、取消和未完成的译文不会缓存。关闭「设置 → 通用 → 3 分钟内复用译文」立即清空并停用跨次复用。退出应用也会清空。

## 设置

点菜单栏小狗 → **设置…**。在「通用」中选择快捷键、自动朗读、单译引擎，管理 Google 密钥或查看辅助功能权限。在「对照翻译」中点 **＋** 添加引擎，选中后点 **−** 移除。拖动整行或点上下箭头可调整顺序。修改自动保存，从下一次查询起生效。调整对照顺序不会改变单译引擎。

<p align="center">
  <img src="docs/settings.png" width="408" alt="Tog 对照翻译设置，可拖动排序并添加多个模型">
</p>

## 安装

从 [GitHub Releases](https://github.com/FIERsity/tog/releases/tag/v0.2.0-alpha.7) 获取 DMG 和 SHA-256 校验值。将 Tog 拖入「应用程序」，推出磁盘映像后启动。此社区版使用临时签名，没有 Developer ID，macOS 可能阻止首次打开。请先核对来源和校验值，详见[安装与安全提示](docs/distribution.md)。

启动后点菜单栏小狗 →「设置… → 通用」，按需为刚安装的 Tog 开启辅助功能。此权限允许读取选中文字和控制其他应用。升级时请退出旧版并替换同一路径的应用，系统可能要求重新授权。

### 从源码构建

构建机需要完整 Xcode 和 Python 3。

```sh
git clone https://github.com/FIERsity/tog.git
cd tog
./sign.py --init
./install.py
./install.py --status
```

**第一次签名时**才运行 `./sign.py --init`。它在当前用户的专用钥匙串内创建本机签名身份，将解锁凭据保存在默认钥匙串，不修改系统信任设置。已有固定签名版的用户请跳过初始化。也可在首次安装前指定已有身份 `TOG_SIGN_IDENTITY`，后续保持一致。

点击小狗 →「允许辅助功能访问…」，在系统设置的「隐私与安全性」中为 **`~/Applications/Tog.app`** 开启「设备控制和数据访问」或「辅助功能」。此权限允许读取选中文字和控制其他应用，请先审核源码。按快捷键不会自动打开系统设置。读取选文失败时，Tog 会尝试使用来源应用的复制菜单。

## 翻译引擎

点击菜单栏小狗 → **翻译引擎**，勾选项是默认引擎。Google 翻译密钥和 Magpie 模型可以同时保留。配置多个引擎后，点击浮窗译文标题旁的引擎名，可以只为本次选文切换翻译。切回已有结果时复用当前浮窗中的译文。alpha.7 收起后清空，alpha.8 可跨浮窗短期复用。

需要在线请求时，单译会将选文发给当前引擎，切换引擎会发给新选择的服务。对照时，每个没有可复用结果的已选引擎都会收到选文，可能分别计费。请求失败不会自动改用其他服务。请勿在线翻译敏感内容。

### 对照翻译

<p align="center">
  <img src="docs/comparison.png" width="310" alt="固定浮窗并展开原文，对照 DeepSeek Flash、有道和 Google 的译文">
</p>

1. 在菜单栏小狗 →「对照翻译」勾选至少两个引擎。要对照 Google、DeepSeek 和有道，先在「翻译引擎」配置 Google，再在「对照翻译」里勾选 Google、有道和「Magpie AI」下的 DeepSeek。可同时勾选多个 Magpie 模型。
2. 选中短语或句子，按 **⌃A**，点「对照翻译」。译文按菜单里的勾选顺序排列，先返回的先显示。在「设置 → 对照翻译」拖动即可更改顺序。点击底部的「原文」展开选文。
3. 每份译文可以单独朗读和复制。某项失败时，点它旁边的「重试」只重发这一项。同一浮窗内切换模式会复用已完成的译文，取消不再需要的请求。
4. 若希望按 **⌃A** 直接看到多份译文，勾选「对照翻译 → 默认开启对照」。此选项初始关闭。单词仍优先查本机词典。

### Google 翻译

1. 在自己的 Google Cloud 项目中启用 [Cloud Translation API](https://console.cloud.google.com/apis/library/translate.googleapis.com)，按[官方说明](https://docs.cloud.google.com/translate/docs/authentication)配置 Basic v2 API 密钥。建议限制密钥只能调用 Cloud Translation API，并按需设置用量配额。
2. 打开「翻译引擎 → Google 翻译…」，在安全输入框中粘贴密钥，点击「保存并使用」。密钥保存在本机 macOS 钥匙串。首次翻译时才向 Google 发送请求，调用可能产生费用。
3. 「管理 Google API 密钥…」可以替换或移除本机密钥。移除时若默认引擎为 Google 翻译，后续查询改用有道。要撤销密钥，请前往 Google Cloud 控制台。

此模式下的自动译文由 [Google 翻译](https://cloud.google.com/translate) 提供。使用官方 Basic v2 文本接口，密钥放在请求头中。归属标识来自 [Google 提供的资源](https://docs.cloud.google.com/translate/attribution)。

### Magpie AI

启动本机 Magpie，确认网关在 `127.0.0.1:3425` 提供无需额外密钥的 OpenAI 兼容接口。打开「翻译引擎 → Magpie AI」并选择服务商和支持文本对话的模型。上次用过的模型会保留在子菜单顶部。

打开设置窗口、刷新模型或展开菜单栏中的 Magpie 子菜单时，Tog 从本机 `/v1/models` 读取模型列表。使用此引擎时，通过 `/v1/chat/completions` 向网关请求翻译。支持流式输出的模型会逐步显示译文。网关可能将选文转发至外部服务商，产生费用或留存记录。Tog 只保存模型标识和引擎选择，不读取 Magpie 密钥文件。

## 更新与回滚

```sh
git pull --ff-only
./install.py
./install.py --status
```

安装器检查签名，备份并验证旧版本，再原位替换。新进程必须注册快捷键，若旧版已报告辅助功能可用，新版也必须通过同一检查。启动检查失败会回滚。状态文件只记录进程号、辅助功能权限和快捷键状态。

备份位于 `~/Library/Application Support/Tog/Backups`。可以执行 `./install.py --rollback "/完整路径/Tog-时间戳.zip"` 恢复同一签名的旧包。不要删除或共享 `~/Library/Application Support/Tog/Signing`。

## 开发与测试

```sh
./swiftpm.zsh build
./swiftpm.zsh test
/usr/bin/python3 -B test_install.py
```

SwiftPM 按 `Package.resolved` 构建。构建缓存独立存放在 Xcode DerivedData，执行 `./swiftpm.zsh scratch` 查看路径。运行上述测试无需安装 Tog。以下可选测试使用固定例句，并会调用真实服务。

```sh
TOG_LIVE_TESTS=1 ./swiftpm.zsh test --filter LiveProviderTests
TOG_GOOGLE_LIVE=1 ./swiftpm.zsh test --filter googleLive
TOG_MAGPIE_TEST_MODEL='provider/model' ./swiftpm.zsh test --filter MagpieTests
```

## 致谢和许可

Tog 基于 [Easydict](https://github.com/tisfeng/Easydict) 的部分代码独立构建，使用 [SelectedTextKit](https://github.com/tisfeng/SelectedTextKit) 获取选文和 [Magnet](https://github.com/Clipy/Magnet) 注册快捷键。浮窗使用 AppKit 的 NSPopover，词典数据来自用户本机。项目按 [GNU GPL v3](LICENSE) 发布，原作者声明和修改说明见 [NOTICE](NOTICE)。
