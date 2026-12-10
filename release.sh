#!/bin/bash
# 发版：构建 -> 打包 -> 打 tag -> 推送 -> 把安装包上传到 GitHub Release
#
#   1. 改 version.env 里的 MARKETING_VERSION / BUILD_NUMBER
#   2. 在 CHANGELOG.md 补一条 "## [版本号] - 日期"
#   3. git commit -am "release: v版本号"
#   4. ./release.sh
#
# 依赖：git（已配置 origin）、gh（brew install gh && gh auth login）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

# shellcheck disable=SC1091
. ./version.env

APP_NAME="Trace"
TAG="v${MARKETING_VERSION}"
# 上传前统一整理到暂存目录：Release 附件名必须是 ASCII，
# 中文文件名会被 GitHub 改成 default.txt
STAGE="$HOME/tmp/trace_release_${MARKETING_VERSION}"
ASSETS=("${STAGE}/${APP_NAME}-${MARKETING_VERSION}.dmg"
        "${STAGE}/${APP_NAME}-${MARKETING_VERSION}.zip"
        "${STAGE}/${APP_NAME}-${MARKETING_VERSION}-INSTALL.txt")

# ---------- 1. 前置检查 ----------
git rev-parse --git-dir >/dev/null 2>&1 || { echo "错误：当前目录不是 git 仓库"; exit 1; }

if [ -z "$(git remote 2>/dev/null)" ]; then
  echo "错误：还没有配置远程仓库，先执行："
  echo "  git remote add origin git@github.com:<用户名>/<仓库名>.git"
  exit 1
fi

if ! command -v gh >/dev/null 2>&1; then
  echo "错误：缺少 gh（GitHub CLI），先执行："
  echo "  brew install gh && gh auth login"
  exit 1
fi

if ! gh auth status >/dev/null 2>&1; then
  echo "错误：gh 未登录，先执行：gh auth login"
  exit 1
fi

if [ -n "$(git status --porcelain)" ]; then
  echo "错误：工作区有未提交改动，发版前先提交："
  git status --short
  exit 1
fi

if git rev-parse -q --verify "refs/tags/${TAG}" >/dev/null; then
  echo "错误：tag ${TAG} 已存在。发新版本请先改 version.env"
  exit 1
fi

if ! grep -q "^## \[${MARKETING_VERSION}\]" CHANGELOG.md 2>/dev/null; then
  echo "提醒：CHANGELOG.md 里没有 ${MARKETING_VERSION} 的条目，Release 说明将为空"
fi

echo "==> 版本 ${MARKETING_VERSION}（build ${BUILD_NUMBER}）"

# ---------- 2. 构建与打包 ----------
"$ROOT/package.sh"

# 整理成 ASCII 文件名的上传清单
rm -rf "$STAGE"
mkdir -p "$STAGE"
cp "dist/${APP_NAME}-${MARKETING_VERSION}.dmg" "${STAGE}/"
cp "dist/${APP_NAME}-${MARKETING_VERSION}.zip" "${STAGE}/"
cp "dist/安装说明.txt" "${STAGE}/${APP_NAME}-${MARKETING_VERSION}-INSTALL.txt"

for f in "${ASSETS[@]}"; do
  [ -f "$f" ] || { echo "错误：打包产物缺失 $f"; exit 1; }
done

# ---------- 3. 打 tag 并推送 ----------
git tag -a "${TAG}" -m "${APP_NAME} ${MARKETING_VERSION}"
git push origin HEAD
git push origin "${TAG}"

# ---------- 4. 生成 Release 说明（截取 CHANGELOG 对应段落） ----------
NOTES="$HOME/tmp/trace_release_notes.md"
: > "$NOTES"
awk -v v="[${MARKETING_VERSION}]" '
  index($0, "## " v) == 1 { f = 1; next }
  f && /^## \[/ { exit }
  f { print }
' CHANGELOG.md | sed '/./,$!d' > "$NOTES"

if [ ! -s "$NOTES" ]; then
  printf 'Trace %s\n\n安装包见下方 Assets：.dmg 适合直接安装，.zip 备用。\n' "${MARKETING_VERSION}" > "$NOTES"
fi

# ---------- 5. 上传到 GitHub Release ----------
gh release create "${TAG}" "${ASSETS[@]}" \
  --title "${APP_NAME} ${MARKETING_VERSION}" \
  --notes-file "$NOTES"

echo
echo "发布完成：$(gh release view "${TAG}" --json url -q .url)"
