<p align="center">
  <img src="Dog.png" width="96" alt="Tog">
</p>

# Tog

macOS 菜单栏查词和翻译工具。选中文字，按 **⌃A** 查看，再按一次收起。普通划词不会弹出图标，也不会发起查询。

<p align="center">
  <img src="docs/translation.png" width="522" alt="Tog 用 macOS 原生浮窗展示中文译文和英文原文">
</p>

## 使用

- **查词**　英文单词优先查询本机《牛津英汉汉英词典》，显示音标、中文释义和双语例句。未命中时，只有手动点击在线翻译才会发送这个词。可在 macOS「词典」设置中启用并下载该词典。
- **翻译**　短语和句子默认使用有道。外语译为简体中文，中文译为英语。译文在上，原文在下。可以分别选取和朗读，点双页图标复制译文。长文分区滚动，超过 5000 个 UTF-16 单位时不会提交。
- **收起**　再按一次快捷键、按 Esc 或点击留白。正在读取选文时再次按键也会取消查询。已发出的请求可能已由服务商接收。
- **切换快捷键**　点击菜单栏的小狗可以改用 **⌥D**，让编辑器保留 ⌃A 跳到行首的行为。两个快捷键都支持再次按下收起。
- **定位**　浮窗尽量贴近选区。只能取得文字时，在指针附近显示。只有完整可见且高度合适的单词选区会标黄。不同应用对辅助功能的支持程度不同。

## 安装

需要 macOS 13 或更新版本、完整 Xcode 和 Python 3。当前为 0.2.0-alpha.4，提供源码和本机构建脚本，没有经过 Apple 公证的安装包。

```sh
git clone https://github.com/FIERsity/tog.git
cd tog
./sign.py --init
./install.py
./install.py --status
```

**第一次签名时**才运行 `./sign.py --init`。它在当前用户的专用钥匙串内创建本机签名身份，将解锁凭据保存在默认钥匙串，不修改系统信任设置。已有固定签名版的用户请跳过初始化。也可在首次安装前指定已有身份 `TOG_SIGN_IDENTITY`，后续保持一致。

点击小狗 →「允许辅助功能访问…」，在系统设置的「隐私与安全性」中为 **`~/Applications/Tog.app`** 开启「设备控制和数据访问」或「辅助功能」。此权限允许读取选中文字和控制其他应用，请先审核源码。按快捷键不会自动打开系统设置。读取选文失败时，Tog 会尝试使用来源应用的复制菜单。

## 可选的 Magpie AI

1. 启动本机 Magpie，确认网关在 `127.0.0.1:3425` 提供无需额外密钥的 OpenAI 兼容接口。
2. 点击菜单栏小狗，展开「整句使用有道翻译」，在 Magpie AI 下选择服务商和支持文本对话的模型。
3. 选中一句话并按 ⌃A。要恢复默认引擎，展开「整句使用 Magpie AI 翻译」并选择「有道翻译」。

打开菜单时 Tog 从本机 `/v1/models` 读取列表。选择模型后，在线翻译通过 `/v1/chat/completions` 发给网关。网关可能将选文转发至外部服务商，产生费用或留存记录。请勿在线翻译敏感内容。模型出错时可重试或手动切换，不会自动转发给另一个翻译服务。

Tog 保存所选模型的标识，不读取 Magpie 的密钥文件，也不保存查询历史。网关和服务商各自的日志设置独立生效。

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
TOG_MAGPIE_TEST_MODEL='provider/model' ./swiftpm.zsh test --filter MagpieTests
```

## 致谢和许可

Tog 基于 [Easydict](https://github.com/tisfeng/Easydict) 的部分代码独立构建，使用 [SelectedTextKit](https://github.com/tisfeng/SelectedTextKit) 获取选文和 [Magnet](https://github.com/Clipy/Magnet) 注册快捷键。浮窗使用 AppKit 的 NSPopover，词典数据来自用户本机。项目按 [GNU GPL v3](LICENSE) 发布，原作者声明和修改说明见 [NOTICE](NOTICE)。
