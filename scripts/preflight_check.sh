#!/usr/bin/env bash
# 推送前自检：敏感信息 / 本地路径 / 调试残留 / 垃圾文件
# 用法: bash preflight_check.sh <项目目录>
# 退出码: 0 = 通过(可含警告)  1 = 发现必须修复的问题  2 = 用法错误

set -uo pipefail

DIR="${1:-}"
if [[ -z "$DIR" || ! -d "$DIR" ]]; then
  echo "用法: bash preflight_check.sh <项目目录>" >&2
  exit 2
fi

cd "$DIR" || exit 2

FAILS=0
WARNS=0

# 跳过目录
EXCLUDES=(--exclude-dir=.git --exclude-dir=node_modules --exclude-dir=dist
          --exclude-dir=build --exclude-dir=.next --exclude-dir=vendor)

# 跳过文件：项目根可放的 .preflightignore，每行一个 glob（相对路径），# 开头为注释。
# 用于「规则文件、测试固件、说明文档本身必须出现被检测关键词」的场景。
IGNORE=()
if [[ -f .preflightignore ]]; then
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    [[ -n "$line" ]] && IGNORE+=("$line")
  done < .preflightignore
fi

# 已知不含秘密的占位写法，避免误报（放的是「字面量」，不是规则）
SAFE_PATTERNS=(
  'x-access-token:'   # GitHub 认证头的用户名字面量
  'ghp_xxx'           # 文档里的占位符
  'github_pat_xxx'
)

is_ignored() {
  local f="${1#./}" pat
  for pat in "${IGNORE[@]+"${IGNORE[@]}"}"; do
    # shellcheck disable=SC2053  # 此处需要 glob 语义，不能加引号
    [[ "$f" == $pat ]] && return 0
  done
  return 1
}

# 从 grep 输出 "路径:行号:内容" 中过滤掉被忽略的文件与安全占位符
filter_hits() {
  local line skip p
  while IFS= read -r line; do
    is_ignored "${line%%:*}" && continue
    skip=0
    for p in "${SAFE_PATTERNS[@]+"${SAFE_PATTERNS[@]}"}"; do
      case "$line" in *"$p"*) skip=1; break ;; esac
    done
    [[ "$skip" -eq 1 ]] || printf '%s\n' "$line"
  done
}

section() { printf '\n\033[1m== %s ==\033[0m\n' "$1"; }
ok()      { printf '  \033[32mOK\033[0m   %s\n' "$1"; }
fail()    { printf '  \033[31mFAIL\033[0m %s\n' "$1"; FAILS=$((FAILS+1)); }
warn()    { printf '  \033[33mWARN\033[0m %s\n' "$1"; WARNS=$((WARNS+1)); }

# scan <标签> <正则> <严重级别: fail|warn>
scan() {
  local label="$1" pattern="$2" level="${3:-fail}"
  local hits
  hits=$(grep -rInE --binary-files=without-match "${EXCLUDES[@]}" -e "$pattern" . 2>/dev/null | filter_hits)
  if [[ -z "$hits" ]]; then
    ok "$label"
  else
    if [[ "$level" == "fail" ]]; then fail "$label"; else warn "$label"; fi
    echo "$hits" | head -8 | sed 's/^/         /'
    local n; n=$(echo "$hits" | wc -l | tr -d ' ')
    [[ "$n" -gt 8 ]] && echo "         … 共 ${n} 处"
  fi
}

echo "=============================================="
echo " 推送前自检: $(pwd)"
echo "=============================================="

section "1. 凭据与密钥"
scan "无密码/口令字段"   '(password|passwd|passphrase|pwd[[:space:]]*[:=])' fail
scan "无 token/secret"   '(access[_-]?token|auth[_-]?token|api[_-]?key|secret[_-]?key|private[_-]?key|client[_-]?secret)' fail
scan "无认证头/会话信息" '(bearer[[:space:]]+[A-Za-z0-9._-]{20,}|authorization[[:space:]]*:|session[_-]?id|ghp_[A-Za-z0-9]{20,}|github_pat_)' fail

section "2. 本地路径与环境标识"
scan "无 Windows 绝对路径" '(^|[^A-Za-z0-9])[A-Za-z]:[\\/]' fail
scan "无 Unix 家目录路径"  '(/Users/[A-Za-z0-9._-]+|/home/[A-Za-z0-9._-]+|file:///)' fail
scan "无 AppData/临时目录" '(AppData|Local Settings|/tmp/[A-Za-z0-9._-]{3,})' warn

USER_TOKEN="${USERNAME:-${USER:-}}"
if [[ -n "$USER_TOKEN" ]]; then
  scan "无当前机器用户名" "$USER_TOKEN" warn
fi

section "3. 联系方式与网络地址"
scan "无真实邮箱"  '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' warn
scan "无手机号"    '(^|[^0-9])1[3-9][0-9]{9}([^0-9]|$)' warn
scan "无内网 IP"   '(^|[^0-9])(10\.[0-9]+\.[0-9]+\.[0-9]+|192\.168\.[0-9]+\.[0-9]+|172\.(1[6-9]|2[0-9]|3[01])\.[0-9]+\.[0-9]+)' warn

section "4. 外部资源与调试残留"
scan "无第三方资源引用" '(src|href)[[:space:]]*=[[:space:]]*"https?://|@import[[:space:]]+url' warn
scan "无 TODO/FIXME"    '(^|[^A-Za-z])(TODO|FIXME|XXX|HACK)([^A-Za-z]|$)' fail
scan "无调试输出"       '(console\.(log|debug|trace)\(|debugger[[:space:]]*;|var_dump\(|print_r\()' fail

section "5. 垃圾文件与产物"
JUNK=$(find . -path ./.git -prune -o \
        \( -name '_*' -o -name '*.tmp' -o -name '*.bak' -o -name '*.orig' \
           -o -name '.DS_Store' -o -name 'Thumbs.db' -o -name 'desktop.ini' \
           -o -name '*.log' -o -name '.env' -o -name '.env.*' \) \
        -print 2>/dev/null)
if [[ -z "$JUNK" ]]; then
  ok "无临时/系统文件"
else
  fail "发现临时/系统文件"
  echo "$JUNK" | head -10 | sed 's/^/         /'
fi

if [[ -d node_modules || -d dist || -d build ]]; then
  warn "存在 node_modules / dist / build（确认未被跟踪）"
fi

section "6. Git 状态"
if [[ -d .git ]]; then
  if [[ -z "$(git status --porcelain 2>/dev/null)" ]]; then
    ok "工作区干净"
  else
    warn "工作区有未提交改动"
    git status --short | head -10 | sed 's/^/         /'
  fi
  if [[ -n "$(git ls-files 2>/dev/null | grep -E '^(node_modules|dist|build|\.env)' || true)" ]]; then
    fail "有产物/密钥文件已被 Git 跟踪"
    git ls-files | grep -E '^(node_modules|dist|build|\.env)' | head -6 | sed 's/^/         /'
  else
    ok "无产物被跟踪"
  fi
else
  warn "尚未初始化 Git 仓库"
fi

echo ""
echo "----------------------------------------------"
printf ' 必须修复: %d   警告: %d\n' "$FAILS" "$WARNS"
if [[ "$FAILS" -gt 0 ]]; then
  printf ' \033[31m结论: 不通过，修复后重跑\033[0m\n'
  exit 1
else
  printf ' \033[32m结论: 通过\033[0m（警告项请人工复核）\n'
  exit 0
fi
