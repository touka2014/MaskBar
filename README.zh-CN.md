<div align="center">

<img src="./Resources/MaskBarIcon.png" width="80" height="80" alt="MaskBar">

# MaskBar

**隐藏或替换 macOS 菜单栏里的当前应用名。**

MaskBar 只盖住苹果菜单旁的粗体名称。你可以给每个应用起个别名，把名称留空，或保留原名。点击遮罩，照常打开原来的应用菜单。

[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-24292F?style=flat-square)](#快速开始)
[![通用版本](https://img.shields.io/badge/Universal-Apple%20silicon%20%2B%20Intel-0071E3?style=flat-square)](#下载与验证)
[![Swift 6](https://img.shields.io/badge/Swift-6-E34F26?style=flat-square)](#从源码构建与验证)
[![源码版本](https://img.shields.io/badge/source-v0.6.0-16A34A?style=flat-square)](./CHANGELOG.md)
[![macOS CI](https://img.shields.io/badge/CI-GitHub%20Actions-2563EB?style=flat-square)](./.github/workflows/ci.yml)
[![MIT 协议](https://img.shields.io/badge/license-MIT-28734B?style=flat-square)](./LICENSE)

[English](./README.md) · [为什么做这个工具](#为什么做这个工具) · [快速开始](#快速开始) · [应用规则](#默认配置与应用规则) · [已知局限](#适用范围与已知局限) · [工作原理](#工作原理) · [开发与构建](#从源码构建与验证)

</div>

---

**[下载与验证](#下载与验证)** · [首个公开版本 · v0.6.0 — Silhouette](./CHANGELOG.md)

<div align="center">
<table>
  <tr><th>遮罩前</th><td><img src="./docs/images/zh-CN-original.png" width="534" alt="苹果菜单旁显示 Studio Editor，右侧是「文件」和「编辑」"></td></tr>
  <tr><th>用别名</th><td><img src="./docs/images/zh-CN-alias.png" width="534" alt="「文稿」替换了 Studio Editor，「文件」和「编辑」仍在原位"></td></tr>
  <tr><th>留空</th><td><img src="./docs/images/zh-CN-blank.png" width="534" alt="应用名已隐藏，苹果菜单和「文件」之间留出空白"></td></tr>
</table>
<p>三张截图都来自示例应用 Studio Editor。遮罩前后，「文件」和「编辑」都在原位。</p>
</div>

<p align="center">
  <img src="./docs/images/zh-CN-settings.png" width="800" alt="MaskBar 的「遮罩外观」页，实时预览显示「文稿」，已选中「自动融合」并开启「仅遮罩已配置的应用」">
</p>

**[用「文本编辑」试一遍](#用文本编辑试一遍)**。手动校准搭配实色背景，无需授予辅助功能或屏幕录制权限。

---

## 为什么做这个工具？

录制教程或分享截图时，你可能想让读者看到「文件」和「编辑」，又不想露出使用的应用名。MaskBar 只盖住名称，演示时仍能照常操作旁边的菜单。

MaskBar 在本机运行，不依赖第三方程序包，不联网，也不收集遥测数据。可在「通用与防窥」中切换英语、简体中文、日语和韩语。

---

## 快速开始

支持 **macOS 14 Sonoma 及更高版本**，适用于 Apple 芯片和 Intel Mac。预编译版本无需额外安装 Swift 运行时。

### 下载与验证

1. 在 [GitHub Releases](https://github.com/touka2014/MaskBar/releases) 的同一发布页下载 `MaskBar-macOS-universal.zip` 和 `SHA256SUMS.txt`。如果还没有下载文件，可[从源码构建](#从源码构建与验证)。
2. 验证**两个文件**。GitHub 发布页上的命令会同时核对源码提交和版本标签。下方第一组命令核对版本标签，不限定具体提交。
3. 解压后将 `MaskBar.app` 拖入「应用程序」文件夹，从那里打开。

<details>
<summary><strong>验证构建工作流、版本标签和 SHA-256 校验清单</strong></summary>

请使用近期版本的 [GitHub CLI](https://cli.github.com/manual/gh_attestation_verify) 登录。在下载目录中运行以下命令，将 `tag` 设为所下载版本的完整标签。

```sh
(
  set -eu
  tag=v0.6.0
  for file in MaskBar-macOS-universal.zip SHA256SUMS.txt; do
    gh attestation verify "$file" -R touka2014/MaskBar \
      --signer-workflow touka2014/MaskBar/.github/workflows/release.yml \
      --source-ref "refs/tags/$tag" --deny-self-hosted-runners
  done
  shasum -a 256 MaskBar-macOS-universal.zip | cmp - SHA256SUMS.txt
)
```

任一步失败都应停止安装。最后一步比对成功时没有输出。

</details>

<details>
<summary>可选的离线验证，使用项目 Ed25519 公钥</summary>

如果发布页附带 `SHA256SUMS.txt.sig`，请将它和可信源码中的 [`release_signers`](./Resources/release_signers) 放到下载目录。先通过独立渠道确认公钥指纹（`SHA256:GHqyZ+rfd2oBDh2hpNMmj5ztr46icJmq0iYzrVMnEjI`）。以下命令只核验项目签名与压缩包完整性。

```sh
ssh-keygen -Y verify -f release_signers -I maskbar -n maskbar-release \
  -s SHA256SUMS.txt.sig < SHA256SUMS.txt &&
  shasum -a 256 MaskBar-macOS-universal.zip | cmp - SHA256SUMS.txt
```

</details>

> [!NOTE]
> 公开版本使用 **ad-hoc 临时签名，未经 Apple 公证**。GitHub 的构建来源证明与 Apple 公证相互独立。如果 macOS 提示无法验证开发者，请先核验下载文件并确认信任来源。尝试打开一次后，可在「系统设置 → 隐私与安全性」中查找「仍要打开」。如果系统提示文件损坏或存在恶意软件，请停止安装。[查看 Apple 的说明](https://support.apple.com/zh-cn/102445)

### 用文本编辑试一遍

请在主显示器上试用。MaskBar 的设置窗口位于前台时，遮罩会暂时隐藏。每次改完设置后，切回「文本编辑」查看效果。

1. 在「遮罩外观」中开启「仅遮罩已配置的应用」，选择「系统实色」。
2. 在「权限与定位」中选择「手动校准」。如有需要，点击「匹配本机菜单栏高度」。
3. 打开「文本编辑」，再切回 MaskBar。在「应用规则」中找到「文本编辑」，点击「添加此应用」。也可以点击「选择应用…」从磁盘选取。如果已有规则，直接编辑即可。
4. 选择「遮罩」，填入 `文稿`，再切回「文本编辑」。如果原名没有盖全，或右侧的「文件」被挡住，回到 MaskBar 的「权限与定位」，调整「左边距」和「宽度」，再切回「文本编辑」检查。
5. 点击「文稿」即可打开「文本编辑」的应用菜单。在「应用规则」中清空别名可让原名位置留白，选择「不遮罩」可恢复原名。按 `⌃⌥⌘M` 可暂停或恢复全部遮罩。

要使用截图中的自动定位和背景融合，请在「权限与定位」中选择「自动读取」并授予辅助功能权限，再到「遮罩外观」中选择「自动融合」并授予屏幕录制权限。如有提示，点击「重启 MaskBar」。

### 权限与隐私

| 功能 | 读取范围 | 未授权时 |
| --- | --- | --- |
| **自动读取** | 通过辅助功能读取应用菜单的名称、位置和大小，以及预览用的相邻菜单文字。 | 遮罩保持隐藏。 |
| **手动校准** | 使用主显示器上手动指定的区域。有辅助功能权限时，还会核对实际应用名边界。 | 自行调整左边距和宽度，高度仍受菜单栏约束。 |
| **自动融合** | 通过屏幕录制权限采样应用名所在的小块区域。 | 使用「系统实色」。 |
| **全局快捷键** | 向 macOS 注册两组按键组合。 | 无需输入监控权限。 |

只有主动点击「检查整个菜单栏的融合效果」时，程序才会截取可见的菜单栏条带进行对比。图像只保留在内存中。偏好设置和应用规则保存在本机。

---

## 默认配置与应用规则

| 配置项 | 初始值 | 说明 |
| --- | --- | --- |
| 启用遮罩 | 开启 | 当 MaskBar 自身位于前台时，浮层会暂时隐藏。 |
| 默认伪装文字 | 简体中文下为 `访达` | 未配置的应用使用此文字。新建规则时会复制一份当前默认值。 |
| 仅遮罩已配置的应用 | 关闭 | 开启后，没有规则的应用均保留原名。 |
| 定位方式 / 背景 | 自动读取 / 自动融合 | 两项功能分别使用不同的权限。 |
| 文字大小 | 13 pt | 可调范围为 10 至 18 pt。别名过长时会在末尾截断。 |
| 手动校准区域 | 左 52、上 0、宽 100、高 24 pt | 根据实际显示器和应用名调整。 |
| 全局快捷键 | `⌃⌥⌘M` / `⌃⌥⌘,` | 分别用于切换遮罩和打开设置，可在「通用与防窥」中修改。 |
| 应用图标 | 显示菜单栏图标，隐藏程序坞图标 | 两者都隐藏时，可从聚焦搜索或「应用程序」重新打开 MaskBar。 |

[单独设置的规则](./Sources/MaskBarCore/Settings.swift)优先于默认值。别名留空仍会盖住原名，选择「不遮罩」才会保留原名。更改默认伪装文字不会覆盖已有规则。

<p align="center">
  <img src="./docs/images/zh-CN-app-rules.png" width="800" alt="应用规则示例。Studio Editor 和「文本编辑」显示为「文稿」，「备忘录」留空，「预览」保留原名。">
</p>

在「通用与防窥」中还可以开启「登录时静默启动」。窗口外观与遮罩配色分别设置。「系统实色」「浅色」「深色」和「自定义」均无需屏幕录制权限。

---

## 适用范围与已知局限

> [!WARNING]
> **共享屏幕前，请先确认对方实际看到的画面。** 「自动融合」会等待与当前应用匹配的第一帧，切换时原名可能短暂露出。部分共享工具也可能忽略浮层。演示或录制前，请先从接收端或录制结果核对效果。

- **遮罩范围。** 只覆盖菜单栏中的应用名。展开应用菜单、使用 `⌘Tab` 或显示程序坞时，仍可能看到原名。窗口标题和进程名称不会改变。
- **定位边界。** 未授予辅助功能权限时，手动宽度无法跟随应用名长短变化，请核对左右两端。全屏切换、自动隐藏菜单栏及显示器变化都可能使遮罩暂时隐藏。
- **背景变化。** 壁纸变化或菜单高亮可能在下一次采样前留下接缝。启用「自动融合」后，展开「采样诊断与菜单栏检查」，点击「检查整个菜单栏的融合效果」，再切到目标应用。检查窗口会显示原貌、实际效果和四条边的 RGB 差异。

---

## 工作原理

在「实时预览」中使用「按住查看原名」即可比较遮罩前后的效果。读不到相邻菜单时，预览会显示示例文字。

### 从切换应用到显示遮罩

```mermaid
flowchart TD
    A["切换前台应用"] --> B["检查应用规则、菜单栏可见性<br/>和名称区域边界"]
    B -- "不遮罩或无法定位" --> H["隐藏浮层"]
    B -- "选择实色或未授权屏幕录制" --> E["使用实色背景"]
    B -- "自动融合且已授权" --> F["采样名称区域<br/>重建文字下方的背景"]
    F --> G["重新核对目标和应用规则"]
    G -- "目标已变或不再遮罩" --> I["丢弃采样结果"]
    G -- "仍然有效" --> J["显示别名或留空"]
    E --> J

    style J stroke:#2da44e,stroke-width:2px
    style H stroke:#bf8700,stroke-width:2px
    style I stroke:#cf222e,stroke-width:2px
```

### 为什么切换应用时要等第一帧？

在「文本编辑」里切到「访达」，再迅速切回来。第一次停留在「文本编辑」时发出的采样请求，可能这时才完成。此时应用进程相同，名称的位置和大小也可能完全一样。

MaskBar 给当前目标分配一个[编号](./Sources/MaskBarCore/OverlayTargetState.swift)。应用、显示器、遮罩区域或缩放比例变化时，旧请求就会失效。绘制前，程序会再次核对编号、前台应用、权限和最新规则。即使在采样途中改为「不遮罩」，旧结果也不会把原名重新盖住。

「自动融合」通过 ScreenCaptureKit 排除 MaskBar 自身的窗口，采样名称所在的小块区域，再[重建文字下方的背景](./Sources/MaskBarCore/BackgroundReconstruction.swift)。背景稳定时，[采样间隔](./Sources/MaskBarCore/SamplingRecovery.swift)从 **1.5 秒延长到 5 秒，再到 12 秒**。检测到背景变化后，间隔回到 1.5 秒。

---

## 从源码构建与验证

需要包含 **Swift 6** 的 Xcode 或命令行工具，以及 Python 3。浮层自检需要已登录的 macOS 图形界面。

```sh
git clone https://github.com/touka2014/MaskBar.git
cd MaskBar
unset MASKBAR_ARCH CODESIGN_IDENTITY
swift build --build-system native -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors
zsh scripts/test.sh
zsh scripts/build-app.sh
open dist/MaskBar.app
```

默认在 `dist/` 下生成 ad-hoc 签名的应用、本机架构的 ZIP 和校验清单。运行 `MASKBAR_ARCH=universal zsh scripts/build-app.sh` 可在 `dist/universal/` 下生成通用包。显式指定 `arm64` 或 `x86_64` 也会分别输出到独立目录。传入自定义路径时，请为每种架构使用不同目录。

### 运行验证

推送到 `main` 或向它提交拉取请求会触发 [CI](./.github/workflows/ci.yml)。请在工作区与 Git 索引一致时运行以下检查。需要预检本地未暂存的修改时，可使用 `python3 -B scripts/privacy.py audit --worktree`。

```sh
python3 -B scripts/privacy.py audit
python3 -B scripts/check-privacy.py
python3 -B scripts/check-release.py
zsh scripts/check-publication.sh
```

[属性测试](./Tests/MaskBarCoreTests/RegressionProperties.swift)覆盖应用切换、手动校准边界和预览刷新。修改背景重建算法后，可运行 `zsh scripts/check-reconstruction.sh HEAD`，逐字节比对工作区与当前提交的输出。

[Z3 模型](./scripts/prove.py)检验 57 项性质和 15 个预期反例。Z3 只用于验证。请在独立的 Python 虚拟环境中运行以下命令。

```sh
python3 -m pip install --require-hashes --only-binary=:all: --no-deps -r scripts/proof-requirements.txt
python3 -B scripts/prove.py
```

手动运行 [Release 工作流](./.github/workflows/release.yml)会生成通用包，用同一份 ZIP 在 Apple 芯片和 Intel 上验证，并将压缩包与清单保留 14 天。只有推送与版本匹配、指向 `main` 历史提交的受保护标签，才会生成来源证明和待人工审阅的草稿。工作流不使用个人签名证书或项目私钥。

### 目录结构

```text
MaskBar/
├── Sources/MaskBar/        AppKit 和 SwiftUI 界面、菜单定位、采样与浮层
├── Sources/MaskBarCore/    应用规则、几何计算、背景重建与本地化
├── Tests/MaskBarCoreTests/ 单元测试和自动生成的回归用例
├── Resources/              应用图标、Info.plist 和项目验签公钥
├── docs/images/            中英文 README 使用的已审核截图
├── scripts/                打包、隐私检查和形式化验证
└── .github/workflows/      持续集成和发布草稿
```

### 参与贡献

反馈问题时，请附上 macOS 版本、芯片类型、显示器缩放比例、定位方式和背景样式。用示例应用和虚构别名说明最短复现步骤。提交截图前，请移除画面里的个人姓名、路径及无关菜单项，并清除图片元数据。提交拉取请求时，请列出实际运行过的检查。

---

## 许可协议

MaskBar 源码采用 [**MIT 协议**](./LICENSE) 开源。
