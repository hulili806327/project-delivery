# 提交信息与发布说明规范

## 提交信息格式

```
<type>(<scope>): <subject>

<body>
```

- **type** 必填，见下表
- **scope** 可选，模块名或目录名，如 `docs`、`ui`、`storage`
- **subject** ≤50 字符，祈使句，结尾不加句号，首字母小写（中文不限）
- **body** 可选，每行 ≤72 字符，说「为什么」而不是「改了什么」

| type | 用于 |
| --- | --- |
| `feat` | 新增功能 |
| `fix` | 修复缺陷 |
| `docs` | 只改文档 |
| `refactor` | 重构，不改变外部行为 |
| `test` | 测试相关 |
| `chore` | 构建、依赖、配置、脚手架 |
| `perf` | 性能优化 |
| `style` | 格式调整，不影响逻辑 |

## 示例

**好的**

```
feat: minimal single-file todo app

Zero dependencies, no build step, no backend. Todos persist to
localStorage so the page survives reloads.
```

```
docs: add live demo link for GitHub Pages

Point to the deployed site at the top of the README and rewrite the
deployment section to reflect that Pages is already enabled.
```

```
fix: avoid duplicate submit when IME is composing

Enter during Chinese input method composition confirms the candidate
word; treating it as submit added half-typed text.
```

**不好的**

| 写法 | 问题 |
| --- | --- |
| `update` | 没说改了什么 |
| `fix bug` | 没说哪个 bug |
| `修改了一些东西。` | 空泛且带句号 |
| `feat: 新增功能并优化样式同时修复了三个bug` | 一个提交做多件事，标题超长 |
| `wip` | 半成品不应进主干 |

## 首个提交的建议写法

首次交付用一个 `feat` 概括整体，正文列出关键取舍：

```
feat: minimal single-file todo app

- Single HTML file, no build step, no dependencies
- Add / complete / delete / filter, persisted to localStorage
- Responsive layout with automatic dark mode
```

## 版本号（SemVer）

`MAJOR.MINOR.PATCH`，从 `0.1.0` 起步。

| 情况 | 版本变化 |
| --- | --- |
| 首个公开可用版本 | `0.1.0` |
| 加功能，向后兼容 | `0.2.0` |
| 只修缺陷 | `0.1.1` |
| 数据结构或接口不兼容变更 | `1.0.0`（需说明迁移方式） |

`0.x` 阶段的含义是「接口和数据结构仍可能变」。功能稳定、有测试覆盖、承诺不再随意改结构，才升到 `1.0.0`。

## 标签

用**附注标签**（`-a`），不用轻量标签，这样标签本身能携带说明：

```bash
git tag -a v0.1.0 -F tagmsg.txt
```

标签消息首行写纯文本标题，**不要用 `## markdown 标题`**——git 会把 `#` 开头的行当注释剥离。

## Release 说明模板

```markdown
## v0.1.0 — 首个公开版本

一句话说明这是什么、怎么用。

**在线试用：** <站点地址>，或下载到本地直接打开。

### 功能

- 核心动作 1
- 核心动作 2
- 数据持久化方式
- 界面与适配

### 技术要点

- 架构形态（单文件 / 零依赖 / 无构建）
- 运行时行为（有无网络请求、有无第三方资源）
- 部署方式

### 已知限制

- 不做的事 1
- 不做的事 2
- 数据边界（不跨设备、不跨浏览器）

### 安装与使用

```bash
git clone <仓库地址>
```

可选的其他运行方式。

详细规则见 [README](<README 链接>)。
```

### 写作要点

- **已知限制必须写**。写清楚「不做什么」比堆功能更能建立信任，也避免用户误期待。
- 数字要具体：「单条上限 120 字符」优于「长度有限制」。
- 不在 Release 里写「后续计划」——没有排期支持的承诺会变成负债。
