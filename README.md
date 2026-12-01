# project-delivery

> 把「帮我做个 X」变成「已发布的 GitHub 仓库」——给 AI Agent 用的八阶段交付流水线

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Shell](https://img.shields.io/badge/shell-bash-89e051.svg)](scripts/)
[![Agent Skill](https://img.shields.io/badge/format-Agent%20Skill-6e56cf.svg)](SKILL.md)
[![CI](https://github.com/hulili806327/project-delivery/actions/workflows/ci.yml/badge.svg)](https://github.com/hulili806327/project-delivery/actions/workflows/ci.yml)

一个 **Agent Skill**：Markdown 写的流程规范 + 两个可直接执行的 Bash 脚本。它本身不生成代码，而是约束 AI 在被要求「做个东西并发布」时，按八个阶段推进，每个阶段过一道 Gate（检查点），最终交付一个**能公开**的仓库。

> An agent skill that turns a one-line request into a shippable public repo: 8 gated stages, from requirements to GitHub release, with two executable scripts for the mechanical parts.

---

## 为什么需要它

AI 写代码很快，但从「本地能跑」到「能公开」之间隔着不少容易漏的环节。这些环节不会让程序崩溃，却会让交付物显得业余，甚至泄露不该公开的信息：

| 常见翻车 | 后果 | 本项目的对应阶段 |
| --- | --- | --- |
| 功能做完了，但边界没测（空输入、超长、特殊字符） | 用户一上手就报错 | 阶段 5 测试验证 |
| 预览图里写着真实客户名、行业术语、内部项目代号 | 公开发布即泄露业务信息 | 阶段 6 代码审查 |
| README 一句话没有，别人不知道怎么跑 | 仓库等于死的 | 阶段 7 版本提交 |
| 提交信息是 `update` / `fix` / `1` | 历史毫无价值 | 提交信息规范 |
| 推上去才发现远程 SHA 和本地不一致、Pages 404 | 以为发完了，其实没有 | 阶段 8 回读验证 |
| 把 `node_modules`、`.DS_Store`、临时截图一起提交 | 仓库臃肿且不专业 | `.gitignore` + 自检脚本 |

**核心主张**：每个阶段都有明确的完成标志，没过 Gate 不进下一阶段。宁可慢一步，不要返工一轮。

---

## 目录结构

```
project-delivery/
├── SKILL.md                        # 主流程：适用场景、输入参数、八阶段、Gate、异常处理
├── references/
│   ├── github-push.md              # 认证 / 建仓 / 推送 / 标签 / Release / Pages 完整命令
│   ├── quality-gates.md            # 各阶段可逐项勾选的细检查清单
│   └── commit-conventions.md       # Conventional Commits + SemVer + Release 说明模板
├── scripts/
│   ├── preflight_check.sh          # 推送前扫描：凭据、本地路径、联系方式、调试残留
│   └── ship_github.sh              # 封装：自检 + 初始化 + 提交 + 推送 + 标签 + Release + Pages
├── .github/workflows/ci.yml        # CI：元数据校验 + ShellCheck + 脚本自测
├── .gitattributes                  # 强制 Shell 脚本使用 LF，避免跨平台执行失败
├── .gitignore
├── .preflightignore                # 本仓库的扫描豁免（规则与文档需引用被检测关键词）
├── LICENSE
└── README.md
```

SKILL.md 是给 Agent 读的；`references/` 是按需加载的细节，避免主文件过长；`scripts/` 是给人和 Agent 都能直接跑的确定性步骤。

---

## 安装

本质是一组 Markdown 与 Bash，**任何能读取本地指令的 Agent 都能用**。不同宿主只是目录约定不同。

### 方式一：WorkBuddy

```bash
git clone https://github.com/hulili806327/project-delivery.git
mkdir -p ~/.workbuddy/skills
cp -r project-delivery ~/.workbuddy/skills/
```

用户级安装对所有项目生效。只想在单个项目里用，改放到 `<项目>/.workbuddy/skills/`。

### 方式二：Claude Code

```bash
git clone https://github.com/hulili806327/project-delivery.git
mkdir -p ~/.claude/skills
cp -r project-delivery ~/.claude/skills/
```

### 方式三：只用脚本，不装技能

脚本是独立的，不依赖任何 Agent：

```bash
git clone https://github.com/hulili806327/project-delivery.git
chmod +x project-delivery/scripts/*.sh
```

### 依赖

| 依赖 | 是否必需 | 用途 |
| --- | --- | --- |
| `bash` 4.0+ | 必需 | 脚本运行时。Windows 用 Git Bash 或 WSL |
| `git` | 必需 | 版本控制 |
| `curl` | 仅 Release / Pages | 调 GitHub API |
| `python3` 或 `python` | 仅 Release / Pages | 生成 JSON 载荷，避免中文与换行被 shell 转义破坏 |
| `GITHUB_TOKEN` | 仅推送 / Release / Pages | 需要 `repo` 权限的 Personal Access Token |

> **目录名必须与 `name` 字段一致**：`SKILL.md` 的 frontmatter 里是 `name: project-delivery`，安装后的文件夹名也要叫 `project-delivery`，否则部分宿主会拒绝加载。

---

## 使用

### 一、自然语言触发（装好技能后）

直接说人话即可，Agent 会自行判断是否走这套流程：

| 你说 | Agent 会做什么 |
| --- | --- |
| 「做一个番茄钟网页」 | 走完整八阶段，产出可运行页面 + README + LICENSE |
| 「把这个 demo 上传到 GitHub」 | 从阶段 6 开始：审查 → 提交 → 推送 → 回读验证 |
| 「整理成能开源的项目」 | 补文档、清理隐私信息、规范目录、生成首个提交 |
| 「打个 v1.0.0 发个版本」 | 附注标签 + Release 说明 + 推送 + 核对 |
| 「部署到 GitHub Pages」 | 开启 Pages、轮询构建、探活、写回仓库主页 |

**不会触发**的情况：纯代码答疑、成熟仓库里改单个 bug、需要真实后端与数据库的生产系统上线。

### 二、直接调用脚本

**推送前自检**——不联网、不改文件，只扫描：

```bash
bash scripts/preflight_check.sh /path/to/project
```

输出六个分组的检查结果，退出码 `0` 表示可继续，`1` 表示存在必须修复项。

**豁免机制**：项目根可放 `.preflightignore`，每行一个相对路径 glob，`#` 开头为注释。用于「说明文档或规则文件本身必须出现被检测关键词」的场景。本仓库自带一份——因为 `SKILL.md` 和 `README.md` 不得不引用 `TODO`、`console.log`、`api_key` 这些词。豁免是显式声明、可被评审看到的，不是隐藏白名单。

```gitignore
# 例：跳过规则定义与测试固件
scripts/preflight_check.sh
tests/fixtures/*.js
```

**一条命令跑完提交流程**：

```bash
export GITHUB_TOKEN=<你的 PAT>

bash scripts/ship_github.sh /path/to/project \
  --repo <owner>/<name> \
  --message "feat: initial commit" \
  --tag v0.1.0 \
  --release --release-name "v0.1.0 — 首个公开版本" --release-notes notes.md \
  --pages
```

先确认会执行什么，再加 `--dry-run`；只做本地初始化不推送，用 `--no-push`。

#### 参数一览

| 参数 | 说明 |
| --- | --- |
| `--repo <owner>/<name>` | 远程仓库；已有 `origin` 时可省略（自动解析） |
| `--branch <name>` | 分支名，默认 `main` |
| `--message <text>` | 提交信息；有改动时必填 |
| `--message-file <path>` | 从 UTF-8 文件读提交信息（**中文推荐用这个**） |
| `--tag <vX.Y.Z>` | 创建并推送附注标签 |
| `--tag-message-file <path>` | 标签消息文件；**首行不要用 `#`** |
| `--release` | 创建 GitHub Release |
| `--release-name <text>` | Release 标题，默认用标签名 |
| `--release-notes <path>` | Release 说明（UTF-8 Markdown） |
| `--pages` / `--pages-path <p>` | 启用 Pages，发布目录默认 `/` |
| `--no-push` | 只做本地初始化与提交 |
| `--skip-check` | 跳过自检脚本 |
| `--respect-mirror` | 保留本机对 `github.com` 的 URL 重写（默认自动绕开，见下） |
| `--dry-run` | 只打印将执行的命令，不产生任何副作用 |

**可重复执行**：Release 已存在时自动转为 `PATCH` 更新；Pages 已启用时走 409 分支继续等构建。跑第二遍不会报错。

**关于 URL 重写**：如果你本机配置了 `url.https://<某镜像>/https://github.com/.insteadOf https://github.com/`，所有推送会被中转。这类中转在「更新已有分支」时可能误判为新建而拒绝，且**你的凭据会发给第三方**。脚本会自动检测到该规则，改用 `https://github.com:443/...` 直连官方（`:443` 不匹配重写前缀），并在输出里说明。确实需要走镜像时加 `--respect-mirror`。

---

## 示例

### 示例 1：从零做一个待办网页并发布

Agent 的实际推进过程（节选自一次真实交付）：

```
阶段 1 需求    核心动作定为 4 条：添加 / 完成 / 删除 / 筛选
               非目标明确写死：不做账号、不做后端、不做编辑、不做拖拽
阶段 2 设计    单文件 index.html；数据存 localStorage；上限 120 字符
阶段 4 编码    写完即检：new Function(code) 验证内联脚本语法
阶段 5 测试    真实浏览器操作 8 项，含中文输入法选词不误提交
阶段 6 审查    扫描发现预览图里含真实业务信息 → 换中性示例重出图
阶段 7 提交    5 个文件，README 写清输入输出的 11 条边界条件
阶段 8 发布    Pages 返回 200，远程 SHA 与本地一致
```

产物：一个单文件网页 + 完整文档 + 在线地址，双击即可运行。

### 示例 2：自检脚本拦截真实问题

```
$ bash scripts/preflight_check.sh ./my-project

== 1. 凭据与密钥 ==
  OK   无密码/口令字段
  OK   无 token/secret
  OK   无认证头/会话信息

== 2. 本地路径与环境标识 ==
  FAIL 无 Windows 绝对路径
  OK   无 Unix 家目录路径

== 4. 外部资源与调试残留 ==
  FAIL 无 TODO/FIXME
  FAIL 无调试输出

----------------------------------------------
 必须修复: 3   警告: 1
 结论: 不通过，修复后重跑
```

每一条 FAIL 都会指出文件与行号，改完重跑即可。

### 示例 3：推送全流程

```
$ bash scripts/ship_github.sh ./my-project --repo owner/demo \
    --message "feat: initial commit" \
    --tag v0.1.0 --release --release-notes notes.md --pages

>> 1/8 推送前自检
  ...
 结论: 通过（警告项请人工复核）
>> 2/8 初始化仓库
  已初始化，分支 main
>> 3/8 提交改动
  已提交
>> 4/8 配置远程
  origin -> https://github.com/owner/demo.git
>> 5/8 推送分支 main
  分支已推送，上游已设置
>> 6/8 标签
  已创建附注标签 v0.1.0
  标签已推送
>> 7/8 Release
  说明来源: notes.md
  Release 已创建: https://github.com/owner/demo/releases/tag/v0.1.0
>> 8/8 Pages
  构建完成
  站点: https://owner.github.io/demo/  HTTP 200
  可访问
  已写入仓库主页链接
```

（为便于阅读，自检部分只保留了结论行；实际会把六组检查逐条列出。）

---

## 八阶段与 Gate

| 阶段 | 目标 | 完成标志（Gate） |
| --- | --- | --- |
| 1 需求梳理 | 锁定做什么、不做什么 | 每条功能都能描述「点哪里 → 看到什么」；**非目标已列明** |
| 2 方案设计 | 定形态与技术边界 | 覆盖全部功能；无悬而未决的选型 |
| 3 任务拆分 | 拆成可独立验证的步骤 | 3–8 个任务，无循环依赖 |
| 4 编码实现 | 产出可运行代码 | 语法通过；无 `TODO` / `console.log` / `debugger` |
| 5 测试验证 | 在真实环境验证 | 核心动作有实际操作记录，不是「应该没问题」 |
| 6 代码审查 | 找出隐私与质量隐患 | 自检零告警 + 人工看截图与示例数据 |
| 7 版本提交 | 生成干净的首个提交 | `git status` 干净；`git ls-files` 每项都想公开 |
| 8 推送与发布 | 上线到 GitHub | 远程 SHA 与本地一致；站点返回 200 |

阶段 1 的「非目标清单」是最容易被跳过也最有用的一栏——写下「不做账号、不做后端、不做编辑」比列功能更能防止范围膨胀。

---

## 输入参数

Agent 接受以下输入；未提供的按缺省处理，但与公开性相关的三项**必须由人确认**：

| 参数 | 必填 | 缺省处理 |
| --- | --- | --- |
| 交付物描述 | 是 | 信息不足时先问，不猜 |
| 技术栈约束 | 否 | 零依赖、零构建 |
| 目标仓库 | 否 | 无则新建；**公开还是私有必须问** |
| 运行环境 | 否 | 双击可用 + 可选 Pages |
| 版本策略 | 否 | 首次交付用 `v0.1.0` |
| 作者署名 | 否 | **必须问**，不替用户编造 |

**绝不自行决定的三件事**：仓库公开还是私有、LICENSE 署名、提交用哪个邮箱——这三项都会永久写入公开记录。

---

## 提交信息规范

Conventional Commits，一行标题 + 可选正文：

```
feat(parser): support nested blocks

按 PR 反馈调整：
- 原来的实现只处理一层，遇到嵌套会静默丢内容
- 改用递归下降，与文档示例保持一致
```

| type | 用于 |
| --- | --- |
| `feat` | 新功能 |
| `fix` | 修缺陷 |
| `docs` | 只改文档 |
| `refactor` | 不改变行为的重构 |
| `test` | 测试相关 |
| `chore` | 构建、依赖、配置 |

标题 ≤50 字符、祈使句、结尾不加句号；正文写「为什么」而不是「改了什么」；一个提交只做一件事。

**Windows 下写中文提交信息**：命令行传中文可能被编码破坏，用 `--message-file` 传 UTF-8 文件，或改用英文。

---

## 已知限制

- **流程不能替代判断**：Gate 是检查点，不是自动化测试。阶段 5、6 仍需人（或 Agent）真正看一眼输出。
- **自检脚本是关键词扫描**，不理解语义。它能发现 `api_key = xxx`，但发现不了「这段示例数据其实来自真实客户」。所以阶段 6 强制要求人工复核截图与示例内容。
- **`.preflightignore` 可能被滥用**：把真实业务代码加进去，告警就消失了。评审时应要求每个豁免条目给出理由。
- **只覆盖静态与轻量项目**：需要数据库、鉴权、服务端的系统属于部署范畴，不在本项目范围内。
- **Release 幂等但不保留历史**：`--release` 会覆盖已有正文，手工润色过的说明要先存成文件再传。
- **依赖 POSIX 环境**：Windows 需 Git Bash 或 WSL，纯 CMD / PowerShell 不能直接跑。
- **不带撤销**：脚本会真实推送、创建标签、开 Pages，误操作需手工回滚（`git push --delete`、删除 Release、关闭 Pages）。

---

## 贡献

欢迎提 Issue 和 PR，尤其是**新的踩坑记录**——本项目最有价值的部分是「异常处理」表，里面每一条都来自真实撞过的墙。

### 提交前

```bash
# 1. 静态检查
shellcheck -S style scripts/*.sh

# 2. 自检（本仓库自身也应该通过）
bash scripts/preflight_check.sh .

# 3. 语法
bash -n scripts/*.sh
```

CI 会跑同样的三项，外加元数据与 dry-run 副作用检查。

### 约定

1. **一个 PR 只做一件事**。修 bug 和加功能分开提。
2. **改了流程就同步改文档**：`SKILL.md` 的阶段、`references/` 的细节、`scripts/` 的参数，三者要对得上。
3. **新增异常处理条目**请在表格里写清三列：现象（含真实报错原文）→ 判断依据 → 处理方式。只写「报错了就重试」没有价值。
4. **提交信息**遵循上面的 Conventional Commits。
5. **不要提交**：真实 token、内网地址、本机绝对路径、带业务信息的截图。

### 目录结构调整时

`SKILL.md` 的 `references/` 与 `scripts/` 引用路径、`ci.yml` 的文件存在性校验，两处都要一起改。

---

## License

[MIT](LICENSE) © 2026 Leehu
