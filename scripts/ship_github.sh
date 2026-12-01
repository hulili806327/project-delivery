#!/usr/bin/env bash
# 初始化 / 提交 / 推送 / 打标签 / 发 Release / 开 Pages 的封装脚本
# 用法: bash ship_github.sh <项目目录> --repo <owner>/<name> [选项]
# 需要: git；Release 与 Pages 需要 curl + GITHUB_TOKEN（含 repo 权限）
# 退出码: 0 成功  1 失败  2 用法错误

set -uo pipefail

DIR=""; REPO=""; BRANCH="main"; MSG=""; MSGFILE=""; TAG=""; TAGMSG=""
RELEASE=0; RELNAME=""; NOTES=""
PAGES=0; PAGES_PATH="/"
DRY=0; NOPUSH=0; SKIPCHECK=0; MIRROR=1

usage() {
  cat <<'U'
用法: bash ship_github.sh <项目目录> --repo <owner>/<name> [选项]

仓库与提交:
  --repo <owner>/<name>      远程仓库，已有 origin 时可省略
  --branch <name>            分支名，默认 main
  --message <text>           提交信息（有改动时必填）
  --message-file <path>      从 UTF-8 文件读提交信息（中文推荐）

版本发布:
  --tag <vX.Y.Z>             创建并推送附注标签
  --tag-message-file <path>  标签消息文件（UTF-8，首行勿用 #）
  --release                  创建 GitHub Release（需 --tag 或已有标签）
  --release-name <text>      Release 标题，默认用标签名
  --release-notes <path>     Release 说明文件（UTF-8 markdown）

托管:
  --pages                    启用 GitHub Pages
  --pages-path <path>        发布目录，默认 /

其他:
  --no-push                  只做本地初始化与提交
  --skip-check               跳过 preflight_check.sh
  --respect-mirror           保留本机对 github.com 的 URL 重写（默认自动绕开）
  --dry-run                  只打印将执行的命令
U
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo) REPO="${2:-}"; shift 2 ;;
    --branch) BRANCH="${2:-}"; shift 2 ;;
    --message) MSG="${2:-}"; shift 2 ;;
    --message-file) MSGFILE="${2:-}"; shift 2 ;;
    --tag) TAG="${2:-}"; shift 2 ;;
    --tag-message-file) TAGMSG="${2:-}"; shift 2 ;;
    --release) RELEASE=1; shift ;;
    --release-name) RELNAME="${2:-}"; shift 2 ;;
    --release-notes) NOTES="${2:-}"; shift 2 ;;
    --pages) PAGES=1; shift ;;
    --pages-path) PAGES_PATH="${2:-}"; shift 2 ;;
    --no-push) NOPUSH=1; shift ;;
    --skip-check) SKIPCHECK=1; shift ;;
    --respect-mirror) MIRROR=0; shift ;;
    --dry-run) DRY=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "未知选项: $1" >&2; usage; exit 2 ;;
    *) DIR="$1"; shift ;;
  esac
done

[[ -z "$DIR" || ! -d "$DIR" ]] && { echo "错误: 项目目录不存在" >&2; usage; exit 2; }
command -v git >/dev/null || { echo "错误: 未找到 git" >&2; exit 1; }

# 先解析脚本自身所在目录（绝对路径），因为后面会 cd 进项目目录
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PY_BIN="$(command -v python3 || command -v python || true)"

cd "$DIR" || exit 2

# 临时文件统一用 POSIX 风格路径：部分环境会拒绝删除带盘符前缀的路径
[[ -d /tmp ]] && export TMPDIR=/tmp

TMPFILES=()
TMPFILE=""
# 直接给 TMPFILE 赋值，不要用 $(newtmp)——命令替换会开子 shell，
# 数组加不进父进程，退出时的清理就找不到文件。
newtmp() {
  TMPFILE=$(mktemp 2>/dev/null) || { echo "无法创建临时文件" >&2; exit 1; }
  TMPFILES+=("$TMPFILE")
}
cleanup() {
  local f
  for f in "${TMPFILES[@]:-}"; do
    [[ -n "$f" && -f "$f" ]] && rm -f "$f" 2>/dev/null
  done
  return 0
}
trap cleanup EXIT

step() { printf '\n\033[1m>> %s\033[0m\n' "$1"; }
die()  { printf '\033[31m失败: %s\033[0m\n' "$1" >&2; exit 1; }
note() { printf '  %s\n' "$1"; }

run() {
  if [[ "$DRY" -eq 1 ]]; then
    printf '  [dry-run] %s\n' "$*"
  else
    "$@"
  fi
}

# 认证头（只在内存里，不落盘）
B64=""
PUSH_OPTS=()
if [[ -n "${GITHUB_TOKEN:-}" ]]; then
  B64=$(printf "x-access-token:%s" "$GITHUB_TOKEN" | base64 -w0 2>/dev/null \
        || printf "x-access-token:%s" "$GITHUB_TOKEN" | base64)
  PUSH_OPTS=(-c "http.extraheader=AUTHORIZATION: basic $B64")
fi

# 调 API：api_call <METHOD> <PATH> [JSON 文件]
# 输出最后一行是 HTTP 状态码，其余是响应体
api_call() {
  local method="$1" path="$2" body="${3:-}"
  local url="https://api.github.com${path}"
  if [[ -n "$body" ]]; then
    curl -s -w $'\n%{http_code}' -X "$method" \
      -H "Authorization: token $GITHUB_TOKEN" \
      -H "Accept: application/vnd.github+json" \
      -H "Content-Type: application/json" \
      --data-binary "@$body" "$url"
  else
    curl -s -w $'\n%{http_code}' -X "$method" \
      -H "Authorization: token $GITHUB_TOKEN" \
      -H "Accept: application/vnd.github+json" "$url"
  fi
}

# 从 JSON 里取字段
jget() {
  local json="$1" key="$2"
  if [[ -n "$PY_BIN" ]]; then
    printf '%s' "$json" | "$PY_BIN" -c "
import sys, json
try:
    d = json.load(sys.stdin)
except Exception:
    print(''); raise SystemExit
v = d.get('$key', '')
print(v if not isinstance(v, (dict, list)) else '')
" 2>/dev/null
  else
    printf '%s' "$json" | grep -o "\"$key\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" | head -1 | sed 's/.*:[[:space:]]*"//; s/"$//'
  fi
}

# 生成 JSON（用 python 处理中文与换行，避免手写转义出错）
make_json() {
  local out="$1"; shift
  [[ -n "$PY_BIN" ]] || die "需要 python3 或 python 来生成 JSON"
  "$PY_BIN" - "$out" "$@" <<'PY'
import json, sys
out, pairs = sys.argv[1], sys.argv[2:]
data = {}
for p in pairs:
    k, _, v = p.partition('=')
    if v.startswith('@file:'):
        v = open(v[6:], encoding='utf-8').read()
    elif v == 'true':
        v = True
    elif v == 'false':
        v = False
    data[k] = v
json.dump(data, open(out, 'w', encoding='utf-8'), ensure_ascii=False)
PY
}

# 解析 owner/slug
resolve_slug() {
  if [[ -n "$REPO" ]]; then
    SLUG="$REPO"
  elif git remote get-url origin >/dev/null 2>&1; then
    SLUG=$(git remote get-url origin \
      | sed -E 's#.*github\.com(:[0-9]+)?[:/]([^/]+/[^/]+?)(\.git)?$#\2#')
  else
    SLUG=""
  fi
}

echo "=============================================="
echo " 交付脚本"
echo " 目录: $(pwd)"
echo " 模式: $([[ $DRY -eq 1 ]] && echo 'dry-run（不实际执行）' || echo '执行')"
echo "=============================================="

# ---- 1. 自检 ----
if [[ "$SKIPCHECK" -eq 0 ]]; then
  step "1/8 推送前自检"
  if [[ -f "$SCRIPT_DIR/preflight_check.sh" ]]; then
    if ! bash "$SCRIPT_DIR/preflight_check.sh" . ; then
      echo ""
      die "自检未通过，修复后重跑；确认无碍可用 --skip-check 跳过"
    fi
  else
    note "未找到 preflight_check.sh，跳过"
  fi
else
  step "1/8 自检（已跳过）"
fi

# ---- 2. 初始化仓库 ----
step "2/8 初始化仓库"
if [[ ! -d .git ]]; then
  run git init -b "$BRANCH" || die "git init 失败"
  note "已初始化，分支 $BRANCH"
else
  CUR=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")
  note "已存在仓库，当前分支: ${CUR:-未确定}"
fi

# ---- 3. 提交 ----
step "3/8 提交改动"
if [[ -n "$(git status --porcelain 2>/dev/null)" ]]; then
  [[ -n "$MSG" || -n "$MSGFILE" ]] || die "有未提交改动，需要 --message 或 --message-file"
  run git add -A || die "git add 失败"
  if [[ -n "$MSGFILE" ]]; then
    [[ -f "$MSGFILE" ]] || die "提交信息文件不存在: $MSGFILE"
    run git commit -F "$MSGFILE" || die "git commit 失败"
  else
    run git commit -m "$MSG" || die "git commit 失败"
  fi
  [[ "$DRY" -eq 1 ]] || note "已提交"
else
  note "没有待提交改动"
fi

if [[ "$NOPUSH" -eq 1 ]]; then
  step "4/8 推送（已跳过 --no-push）"
  echo ""
  echo "本地已就绪。手动推送:"
  echo "  git remote add origin https://github.com/${REPO:-<owner>/<name>}.git"
  echo "  git push -u origin $BRANCH"
  exit 0
fi

# ---- 4. 远程地址 ----
step "4/8 配置远程"
if [[ -n "$REPO" ]]; then
  URL="https://github.com/${REPO}.git"

  # 本机若配置了 url.<host>/https://github.com/.insteadOf = https://github.com/，
  # 所有请求会被转发到第三方镜像；此时更新已有分支可能被误判为新建而拒绝。
  # :443 形式不匹配该重写前缀，可直连官方。
  if [[ "$MIRROR" -eq 1 ]] \
     && git config --get-regexp '^url\..*\.insteadof$' 2>/dev/null \
        | awk 'tolower($2) ~ /^https:\/\/github\.com\/?$/ {found=1} END {exit !found}'; then
    URL="https://github.com:443/${REPO}.git"
    note "检测到 github.com 的 URL 重写规则，改用 :443 形式直连"
    note "如确需走镜像，加 --respect-mirror"
  fi

  if git remote get-url origin >/dev/null 2>&1; then
    run git remote set-url origin "$URL"
  else
    run git remote add origin "$URL"
  fi
  note "origin -> $URL"
else
  git remote get-url origin >/dev/null 2>&1 || die "未提供 --repo，且仓库没有 origin"
  note "origin -> $(git remote get-url origin)"
fi

# ---- 5. 推送 ----
step "5/8 推送分支 $BRANCH"
if [[ -n "$B64" ]]; then
  GIT_TERMINAL_PROMPT=0 run git "${PUSH_OPTS[@]}" push -u origin "$BRANCH" \
    || die "推送失败（检查仓库是否存在、token 是否有 repo 权限）"
else
  note "未设置 GITHUB_TOKEN，走交互式认证"
  run git push -u origin "$BRANCH" || die "推送失败"
fi
[[ "$DRY" -eq 1 ]] || note "分支已推送，上游已设置"

# ---- 6. 标签 ----
step "6/8 标签"
if [[ -n "$TAG" ]]; then
  if git rev-parse "$TAG" >/dev/null 2>&1; then
    note "本地已存在标签 $TAG，跳过创建"
  elif [[ -n "$TAGMSG" ]]; then
    [[ -f "$TAGMSG" ]] || die "标签消息文件不存在: $TAGMSG"
    run git tag -a "$TAG" -F "$TAGMSG" || die "创建标签失败"
    [[ "$DRY" -eq 1 ]] || note "已创建附注标签 $TAG"
  else
    run git tag -a "$TAG" -m "$TAG" || die "创建标签失败"
    [[ "$DRY" -eq 1 ]] || note "已创建附注标签 $TAG（无说明）"
  fi
  if [[ "$DRY" -eq 1 ]]; then
    run git "${PUSH_OPTS[@]}" push origin "$TAG"
  elif ! git "${PUSH_OPTS[@]}" push origin "$TAG" >/dev/null 2>&1; then
    note "标签推送失败：远程可能已有同名标签，需先删远程 ref"
  else
    note "标签已推送"
  fi
else
  note "未指定 --tag，跳过"
fi

# ---- 7. Release ----
step "7/8 Release"
if [[ "$RELEASE" -eq 1 ]]; then
  [[ -n "${GITHUB_TOKEN:-}" || "$DRY" -eq 1 ]] || die "--release 需要 GITHUB_TOKEN"
  command -v curl >/dev/null || die "需要 curl"

  # 确定标签：优先 --tag，其次本地最新 v* 标签
  REL_TAG="$TAG"
  if [[ -z "$REL_TAG" ]]; then
    REL_TAG=$(git describe --tags --abbrev=0 2>/dev/null || echo "")
    [[ -n "$REL_TAG" ]] || die "没有可用标签，请先 --tag v0.1.0"
    note "使用已有标签 $REL_TAG"
  fi

  RELNAME="${RELNAME:-$REL_TAG}"

  # 说明来源：--release-notes > --tag-message-file > 标签自身消息
  NOTES_TMP=""
  if [[ -n "$NOTES" ]]; then
    [[ -f "$NOTES" ]] || die "说明文件不存在: $NOTES"
    NOTES_TMP="$NOTES"
    note "说明来源: $NOTES"
  elif [[ -n "$TAGMSG" && -f "$TAGMSG" ]]; then
    NOTES_TMP="$TAGMSG"
    note "说明来源: $TAGMSG"
  else
    newtmp; NOTES_TMP="$TMPFILE"
    git tag -l --format='%(contents)' "$REL_TAG" > "$NOTES_TMP" 2>/dev/null || true
    if [[ ! -s "$NOTES_TMP" ]]; then
      printf '## %s\n' "$REL_TAG" > "$NOTES_TMP"
      note "无说明文件，使用最小标题"
    else
      note "说明来源: 标签消息"
    fi
  fi

  resolve_slug
  [[ -n "$SLUG" ]] || die "无法确定仓库，请加 --repo owner/name"

  if [[ "$DRY" -eq 1 ]]; then
    echo "  [dry-run] POST /repos/$SLUG/releases  {tag_name=$REL_TAG, name=$RELNAME}"
  else
    newtmp; PAYLOAD="$TMPFILE"
    make_json "$PAYLOAD" "tag_name=$REL_TAG" "name=$RELNAME" "body=@file:$NOTES_TMP" "draft=false" "prerelease=false"

    RESP=$(api_call POST "/repos/$SLUG/releases" "$PAYLOAD")
    CODE=$(printf '%s\n' "$RESP" | tail -1)
    BODY=$(printf '%s\n' "$RESP" | sed '$d')

    if [[ "$CODE" == "201" ]]; then
      note "Release 已创建: $(jget "$BODY" html_url)"
    elif [[ "$CODE" == "422" ]]; then
      note "已存在同标签 Release，改为更新"
      EXIST=$(api_call GET "/repos/$SLUG/releases/tags/$REL_TAG")
      RID=$(jget "$(printf '%s\n' "$EXIST" | sed '$d')" id)
      if [[ -n "$RID" ]]; then
        make_json "$PAYLOAD" "name=$RELNAME" "body=@file:$NOTES_TMP"
        RESP=$(api_call PATCH "/repos/$SLUG/releases/$RID" "$PAYLOAD")
        CODE=$(printf '%s\n' "$RESP" | tail -1)
        BODY=$(printf '%s\n' "$RESP" | sed '$d')
        if [[ "$CODE" == "200" ]]; then
          note "Release 已更新: $(jget "$BODY" html_url)"
        else
          note "更新失败 HTTP $CODE: $(jget "$BODY" message)"
        fi
      else
        note "取不到 Release ID，跳过更新"
      fi
    else
      note "创建失败 HTTP $CODE: $(jget "$BODY" message)"
      die "Release 创建失败"
    fi
  fi
else
  note "未指定 --release，跳过"
fi

# ---- 8. Pages ----
step "8/8 Pages"
if [[ "$PAGES" -eq 1 ]]; then
  [[ -n "${GITHUB_TOKEN:-}" || "$DRY" -eq 1 ]] || die "--pages 需要 GITHUB_TOKEN"
  command -v curl >/dev/null || die "需要 curl"
  resolve_slug
  [[ -n "$SLUG" ]] || die "无法确定仓库，请加 --repo owner/name"

  OWNER="${SLUG%%/*}"; NAME="${SLUG##*/}"
  SITE="https://${OWNER}.github.io/${NAME}/"

  if [[ "$DRY" -eq 1 ]]; then
    echo "  [dry-run] POST /repos/$SLUG/pages  {source={branch=$BRANCH, path=$PAGES_PATH}}"
    echo "  [dry-run] 站点地址: $SITE"
  else
    newtmp; PAYLOAD="$TMPFILE"
    "$PY_BIN" - "$PAYLOAD" "$BRANCH" "$PAGES_PATH" <<'PY'
import json, sys
out, branch, path = sys.argv[1:4]
json.dump({"source": {"branch": branch, "path": path}},
          open(out, 'w', encoding='utf-8'))
PY

    RESP=$(api_call POST "/repos/$SLUG/pages" "$PAYLOAD")
    CODE=$(printf '%s\n' "$RESP" | tail -1)
    BODY=$(printf '%s\n' "$RESP" | sed '$d')

    case "$CODE" in
      201) note "Pages 已启用，源: $BRANCH $PAGES_PATH" ;;
      409) note "Pages 已启用过，继续等待构建" ;;
      *)   note "启用失败 HTTP $CODE: $(jget "$BODY" message)"; die "Pages 启用失败" ;;
    esac

    # 等待构建完成（最多约 2 分钟）
    BUILT=0
    for i in $(seq 1 20); do
      B=$(api_call GET "/repos/$SLUG/pages/builds/latest")
      ST=$(jget "$(printf '%s\n' "$B" | sed '$d')" status)
      case "$ST" in
        built) note "构建完成"; BUILT=1; break ;;
        errored) note "构建失败，去 Actions 页看日志"; break ;;
        "") sleep 4 ;;
        *)  printf '  … 构建中 (%s/%s)\n' "$i" "20"; sleep 6 ;;
      esac
    done

    if [[ "$BUILT" -eq 1 ]]; then
      HTTP=$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 "$SITE" 2>/dev/null || echo "000")
      note "站点: $SITE  HTTP $HTTP"
      if [[ "$HTTP" == "200" ]]; then
        note "可访问"
      else
        note "刚构建完可能还在生效，稍等再刷"
      fi
    else
      note "站点地址（构建可能仍在进行）: $SITE"
    fi

    # 顺手把地址写进仓库主页字段
    newtmp; HP="$TMPFILE"
    "$PY_BIN" - "$HP" "$SITE" <<'PY'
import json, sys
out, site = sys.argv[1:3]
json.dump({"homepage": site}, open(out, 'w', encoding='utf-8'))
PY
    api_call PATCH "/repos/$SLUG" "$HP" >/dev/null 2>&1 && note "已写入仓库主页链接"
  fi
else
  note "未指定 --pages，跳过"
fi

# ---- 汇总 ----
resolve_slug
echo ""
echo "----------------------------------------------"
echo " 完成。验证方式:"
echo "  git rev-parse HEAD        # 与远程提交 SHA 对比"
[[ -n "$SLUG" ]] && echo "  https://github.com/$SLUG"
if [[ "$RELEASE" -eq 1 ]]; then
  RT="${TAG:-$REL_TAG}"
  [[ -n "$SLUG" && -n "$RT" ]] && echo "  https://github.com/$SLUG/releases/tag/$RT"
fi
if [[ "$PAGES" -eq 1 && -n "$SLUG" ]]; then
  echo "  https://${SLUG%%/*}.github.io/${SLUG##*/}/"
fi
echo " 提醒: 用完请撤销临时 token"
