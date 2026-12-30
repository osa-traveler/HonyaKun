# HonyaKun

[English](README.md) | [日本語](README.jp.md) | **简体中文**

一款内置翻译功能的 iPhone 录音应用。

> **状态：规划中。** 规格说明书已完成，目前还没有可以构建的应用。

本文档译自 [README.md](README.md)（英文）。如有出入，以英文版为准。

## 文档

| 文件 | 内容 |
|---|---|
| [docs/SPEC.cn.md](docs/SPEC.cn.md) | 规格说明书 |
| [CLAUDE.md](CLAUDE.md) | 开发规则，包括语言规则（英文） |

## 参与开发

本项目以英文为主要语言：代码注释、提交信息、Issue 和文档均使用英文。文档的日文和简体中文译本与英文原文放在一起。

## 临时文件（释放磁盘空间时）

以下均为构建产物，已被 git 忽略，下次构建时会重新生成，可以放心删除。在添加应用工程之前，这些文件都不存在。

| 位置 | 内容 | 大致大小 | 删除后 |
|---|---|---|---|
| `build/` | Xcode 构建输出 | 尚未测量 | 下次构建将从头开始 |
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
| 未提交的更改、未推送的提交、`git stash` 中的内容 | 无法恢复；更换 Mac 之前请先推送 |

**仓库之外：** `~/.claude/projects/` 下本项目的 Claude Code 笔记。每台 Mac 各自独立，没有它们也可以继续开发。

**可从 GitHub 重新获取：** 其余所有内容。重新克隆仓库即可：

```sh
git clone https://github.com/osa-traveler/HonyaKun.git
```

## 许可证

[MIT](LICENSE)
