# GitHub 推送与发布

覆盖认证、建仓、推送、打标签、发 Release、开 Pages 的完整命令，以及在受限网络 / Windows 环境下会遇到的坑。

> 想跳过手工步骤，直接用 `scripts/ship_github.sh`：它封装了自检、提交、推送、标签、Release、Pages 六件事，支持 `--dry-run` 预览、可重复执行（Release 存在则 PATCH，Pages 已启用走 409 分支）。本文档保留手工命令，用于排障和脚本覆盖不到的场景。


## 1. 认证：三条路，按可用性降级

### 路径 A：gh 交互登录（网络正常时最省事）

```bash
gh auth login          # 选 GitHub.com → HTTPS → Login with a web browser
```

### 路径 B：gh 导入已有 token

```bash
echo "$GITHUB_TOKEN" | gh auth login --with-token
```

**前置条件**：token 必须含 `read:org`，只有 `repo` 会被拒：

```
error validating token: missing required scope 'read:org'
```

不要为此重新生成 token，直接走路径 C。

### 路径 C：PAT + REST API（受限网络下最稳）

不依赖 gh，只用 `curl` 和 `git`，适合：

- 设备码流程被封（换 token 端点返回伪造的 `{"error":"Not Found"}`）
- 无法交互
- token 只有 `repo` 权限

```bash
export GITHUB_TOKEN="ghp_xxx"
# 验证 token 与账号
curl -s --noproxy "*" -H "Authorization: token $GITHUB_TOKEN" https://api.github.com/user | jq -r .login
# 查看权限范围
curl -sI -H "Authorization: token $GITHUB_TOKEN" https://api.github.com/user | grep -i x-oauth-scopes
```

## 2. 建远程仓库

### 用 gh

```bash
gh repo create <name> --public --source=. --remote=origin --push
```

一条命令完成建仓 + 加 remote + 推送 + 设上游。

### 用 REST API（gh 不可用时）

`curl -d '{...}'` 在 Windows / PowerShell 下常被引号转义破坏，报 `Problems parsing JSON`。**把 JSON 写文件再传**：

```bash
cat > repo.json <<'JSON'
{
  "name": "todo-app",
  "description": "一句话描述",
  "private": false,
  "has_issues": true,
  "has_wiki": false,
  "auto_init": false
}
JSON

curl -s -X POST \
  -H "Authorization: token $GITHUB_TOKEN" \
  -H "Accept: application/vnd.github+json" \
  --data-binary "@repo.json" \
  https://api.github.com/user/repos | jq -r .html_url
```

`auto_init: false` 很重要——否则远程会带一个初始提交，与本地首提交冲突。

## 3. 推送

### 标准做法

```bash
git remote add origin https://github.com/<owner>/<repo>.git
git push -u origin main
```

### 非交互认证，且不把 token 写进 .git/config

```bash
B64=$(printf "x-access-token:%s" "$GITHUB_TOKEN" | base64 -w0)
GIT_TERMINAL_PROMPT=0 git -c http.extraheader="AUTHORIZATION: basic $B64" push -u origin main
```

token 只在这一次命令的内存里，不落盘。

### 镜像 / 代理重写导致推送失败

现象：

```
! [remote rejected] main -> main (cannot lock ref 'refs/heads/main': reference already exists)
```

原因：全局配置里有 URL 重写，把 github.com 改写到了第三方镜像，镜像把「更新分支」当成「新建分支」拒绝了。

```bash
git config --global --get-regexp "^url\."   # 查有没有 insteadOf 规则
```

处理：用不匹配重写前缀的地址绕开（`.git/config` 里永久生效，无需改全局配置）：

```bash
git remote set-url origin https://github.com:443/<owner>/<repo>.git
```

顺带好处：凭据不再经过第三方镜像。若日后删掉全局重写规则，可改回标准地址。

## 4. 打标签

```bash
git tag -a v0.1.0 -F notes.txt     # notes.txt 必须 UTF-8
B64=$(printf "x-access-token:%s" "$GITHUB_TOKEN" | base64 -w0)
git -c http.extraheader="AUTHORIZATION: basic $B64" push origin v0.1.0
```

两个必知行为：

- **`-F` 会剥离以 `#` 开头的行**（git 当成注释）。标签消息首行写纯文本 `v0.1.0 — 首个公开版本`，不要用 `## 标题`。
- **推送已存在的同名标签会被拒**。要改标签内容，必须 `git tag -d` 本地 + 删除远程 ref 后重推。

## 5. 创建 Release

```bash
cat > release.json <<'JSON'
{
  "tag_name": "v0.1.0",
  "name": "v0.1.0 — 首个公开版本",
  "body": "## 概述\n\n……",
  "draft": false,
  "prerelease": false
}
JSON

curl -s -X POST \
  -H "Authorization: token $GITHUB_TOKEN" \
  -H "Accept: application/vnd.github+json" \
  --data-binary "@release.json" \
  https://api.github.com/repos/<owner>/<repo>/releases
```

更新已有 Release：

```bash
curl -s -X PATCH --data-binary "@release.json" \
  -H "Authorization: token $GITHUB_TOKEN" \
  https://api.github.com/repos/<owner>/<repo>/releases/<release_id>
```

**警告**：删除远程标签 ref（`DELETE /git/refs/tags/<tag>`）会**连带删除关联的 Release**。要修标签内容，就得接受重建 Release 的代价；能不改标签就不改。

## 6. 启用 Pages

```bash
curl -s -X POST \
  -H "Authorization: token $GITHUB_TOKEN" \
  -H "Accept: application/vnd.github+json" \
  -d '{"source":{"branch":"main","path":"/"}}' \
  https://api.github.com/repos/<owner>/<repo>/pages
```

返回 `201` 即成功，`409` 表示已启用。

查询构建状态（首次约 30–90 秒）：

```bash
curl -s -H "Authorization: token $GITHUB_TOKEN" \
  https://api.github.com/repos/<owner>/<repo>/pages/builds/latest | jq -r .status
# building → built
```

站点地址固定为 `https://<owner>.github.io/<repo>/`。

顺带把地址填进仓库首页链接：

```bash
curl -s -X PATCH -H "Authorization: token $GITHUB_TOKEN" \
  -d '{"homepage":"https://<owner>.github.io/<repo>/"}' \
  https://api.github.com/repos/<owner>/<repo>
```

## 7. 推送后必须回读验证

```bash
# 远程最新提交
curl -s -H "Authorization: token $GITHUB_TOKEN" \
  "https://api.github.com/repos/<o>/<r>/commits?per_page=1" | jq -r '.[0].sha + "  " + .[0].commit.message'

# 远程文件清单
curl -s -H "Authorization: token $GITHUB_TOKEN" \
  "https://api.github.com/repos/<o>/<r>/git/trees/main?recursive=1" | jq -r '.tree[].path'

# 站点探活
curl -s -o /dev/null -w "%{http_code}\n" https://<owner>.github.io/<repo>/
```

本地 `git rev-parse HEAD` 与远程 SHA 一致才算推送成功。

## 8. 收尾

- **提醒用户撤销 token**：https://github.com/settings/tokens
- 检查 `.git/config` 与全局配置里没有残留明文 token
- 若 push 时用过 `http.extraheader`，确认没有 `credential.helper` 把凭据持久化到磁盘
