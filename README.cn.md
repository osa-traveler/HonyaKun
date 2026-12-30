# HonyaKun

[English](README.md) | [日本語](README.jp.md) | **简体中文**

一款内置翻译功能的 iPhone 录音应用。

> **状态：早期原型。** 所有主要界面都可以通过内置的演示演讲使用。麦克风录音、设备端语音识别、耳机输出以及与 Claude 和 OpenAI 的连接均已实现，但尚未在真实的 iPhone 或实际服务上测试。

本文档译自 [README.md](README.md)（英文）。如有出入，以英文版为准。

## 功能

| 按钮 | 作用 |
|---|---|
| ① 记录英语 | 显示并保存英语字幕 |
| ② 用日语听 | 添加日语译文，并通过耳机朗读 |
| ③ 用英语说 | 将你说的日语变成可向对方展示的大号英文 |
| ④ 日语备忘 | 用日语保存自己的想法；绝不翻译或发送 |

还可以添加书签、搜索以往的记录，并导出 Markdown 和 JSON。摘要和音频导出尚未实现。界面支持英语、日语和简体中文。

## 构建

需要 Xcode 27 或更高版本以及 [XcodeGen](https://github.com/yonaskolb/XcodeGen)。应用可在 iOS 26 及以上版本运行。

```sh
xcodegen generate
open HonyaKun.xcodeproj
```

在模拟器中，应用默认使用演示演讲和模拟翻译，因此不需要麦克风或 API 密钥。要在 iPhone 上运行，请创建 `Config/Local.xcconfig` 并写入你的团队 ID：

```
DEVELOPMENT_TEAM = ABCDE12345
```

然后在开始界面下载语音识别模型。要使用真实翻译，请在设置中选择服务并输入 API 密钥，并在开始记录时允许发送。服务提供方可能会收取费用。

## 文档

| 文件 | 内容 |
|---|---|
| [docs/SPEC.cn.md](docs/SPEC.cn.md) | 规格说明书 |
| [CLAUDE.md](CLAUDE.md) | 开发规则，包括语言规则（英文） |

## 参与开发

本项目以英文为主要语言：代码注释、提交信息、Issue 和文档均使用英文。文档的日文和简体中文译本与英文原文放在一起。

## 临时文件（释放磁盘空间时）

以下均为构建产物，已被 git 忽略，下次构建时会重新生成，可以放心删除。保存工作成果不需要这些文件。

| 位置 | 内容 | 大致大小 | 删除后 |
|---|---|---|---|
| `build/` | Xcode 构建输出和测试结果 | 约 400 MB | 下次构建将从头开始 |
| `HonyaKun.xcodeproj/`、`HonyaKun/Info.plist` | XcodeGen 生成的文件 | 很小 | 重新运行 `xcodegen generate` |
| `DerivedData/` | 存放在仓库内的 Xcode 派生数据 | 尚未测量 | 同上 |
| `.build/` | Swift 包的构建输出和已下载的依赖 | 尚未测量 | 需要重新下载依赖（需要联网） |

在仓库根目录执行：

```sh
rm -rf build DerivedData .build
```

**请勿删除：** 上表未列出的任何内容。

## 备份（仅存在于本地的内容）

**需要保留（仅存在于开发用的 Mac 上）：**

| 项目 | 丢失后 |
|---|---|
| `docs/concepts_private/`（已被 git 忽略） | 原始的非公开规划笔记无法恢复；公开版规格说明书仍保留在 GitHub 上 |
| `Config/Local.xcconfig`（如已创建） | 重新输入团队 ID |
| 未提交的更改、未推送的提交、`git stash` 中的内容 | 无法恢复；更换 Mac 之前请先推送 |

**仓库之外：** 录制的记录只存在于 iPhone 中，也不包含在 iPhone 的备份里，需要保留的请先导出。另外还有`~/.claude/projects/` 下本项目的 Claude Code 笔记。每台 Mac 各自独立，没有它们也可以继续开发。

**可从 GitHub 重新获取：** 其余所有内容。重新克隆仓库即可：

```sh
git clone https://github.com/osa-traveler/HonyaKun.git
```

## 许可证

[MIT](LICENSE)
