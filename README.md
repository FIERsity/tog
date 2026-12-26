<h1 align="center">Tog</h1>

<p align="center">
  免费开源的 macOS 划词翻译工具
</p>

<p align="center">
  <a href="https://github.com/FIERsity/tog/releases/download/v0.2.0-alpha.7/Tog-0.2.0-alpha.7-arm64.dmg"><strong>下载 Tog</strong></a> &nbsp;·&nbsp; <a href="docs/distribution.md">安装指南</a> &nbsp;·&nbsp; <a href="https://github.com/FIERsity/tog/issues">问题反馈</a>
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/FIERsity/tog/03b8d406a9e02a885be35b5cb89c012dce07bf56/docs/comparison.png" width="368" alt="用 Tog 对照 DeepSeek、有道和 Google 的译文">
</p>

## 使用

选中文字，按 <kbd>Control</kbd> + <kbd>A</kbd> 在原文旁查看结果，再按一次收起。也可以在设置中改用 <kbd>Option</kbd> + <kbd>D</kbd>。

- **查词**　选中英文单词，查看音标、释义和例句。请先在 Mac 的「词典」设置中启用《牛津英汉汉英词典》。
- **翻译**　选中句子或段落，Tog 会自动识别语言。中文译成英文，其他语言译成简体中文。
- **对照**　在「设置 → 对照翻译」里添加至少两个服务或模型，再点浮窗里的「对照翻译」查看多份译文。

## 安装

安装包适用于搭载 Apple 芯片的 Mac，需 macOS 13 或更高版本。

1. 打开 DMG，将 Tog 拖入「应用程序」文件夹。
2. 启动 Tog，从菜单栏打开「设置 → 通用」。按提示开启辅助功能权限，让 Tog 能读取选中的文字。

社区预览版未经 Apple 公证。安装前请按[安装指南](docs/distribution.md)核对文件来源和校验值。

<details>
<summary>从源码构建</summary>

需要完整的 Xcode 和 Python 3。首页截图来自主分支，图中的固定浮窗功能暂未包含在下载版中。

```sh
git clone https://github.com/FIERsity/tog.git
cd tog
./sign.py --init
./install.py
./install.py --status
```

首次安装时，`./sign.py --init` 会在本机创建签名身份。应用安装在 `~/Applications/Tog.app`。以后更新只需在仓库目录运行 `git pull --ff-only` 和 `./install.py`，请沿用原来的签名。

只构建和测试时，运行以下命令即可，无需安装应用。

```sh
./swiftpm.zsh build
./swiftpm.zsh test
/usr/bin/python3 -B test_install.py
```

</details>

## 翻译服务

- **有道翻译**　默认启用，无需配置。
- **Google 翻译**　启用 [Cloud Translation API](https://console.cloud.google.com/apis/library/translate.googleapis.com)，在「设置 → 通用」中填入 [API 密钥](https://docs.cloud.google.com/translate/docs/authentication)。密钥保存在系统钥匙串中。
- **Magpie AI**　启动 Magpie 后，在「翻译引擎 → Magpie AI」中选择 DeepSeek 等模型。

本机查词不联网。在线翻译会将选中的文字发送给相应的服务商。对照翻译时，各家服务可能分别计费。

## 致谢与许可

Tog 基于 [Easydict](https://github.com/tisfeng/Easydict) 的部分代码开发。感谢 [SelectedTextKit](https://github.com/tisfeng/SelectedTextKit) 和 [Magnet](https://github.com/Clipy/Magnet) 的作者。

[GPL v3](LICENSE) · [版权声明](NOTICE) · [开发计划](ROADMAP.md)
