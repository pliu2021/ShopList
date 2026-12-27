#!/usr/bin/env bash
# 免费个人开发者团队（Personal Team）描述文件 7 天续期辅助脚本（不含任何密钥）
# 用法：
#   1. 先在 Mac 上用 Xcode 对真机（同一 Team 和 Bundle ID）构建运行一次，让 Xcode 生成新的描述文件。
#   2. 运行本脚本：./scripts/refresh-personal-team-profile.sh
#   3. 脚本会把新的 BUILD_PROVISION_PROFILE_BASE64 复制到你的剪贴板。
#   4. 在 GitHub 仓库 Settings → Secrets and variables → Actions 中点编辑
#      BUILD_PROVISION_PROFILE_BASE64，粘贴新值并保存，然后重跑 iOS Signed Build。

set -euo pipefail

if [ "${1:-}" != "" ] && [ -f "$1" ]; then
  PP_FILE="$1"
else
  # 自动从本机 Xcode DerivedData 查找 ShopList 最新的 embedded.mobileprovision
  PP_FILE=$(ls -t "$HOME"/Library/Developer/Xcode/DerivedData/ShopList-*/Build/Products/Debug-iphoneos/ShopList.app/embedded.mobileprovision 2>/dev/null | head -1 || true)
  if [ -z "$PP_FILE" ] || [ ! -f "$PP_FILE" ]; then
    echo "找不到本机已构建 ShopList.app 中的 embedded.mobileprovision。" >&2
    echo "请先用 Xcode 在真机上构建一次，或手动指定路径：" >&2
    echo "  $0 /path/to/embedded.mobileprovision" >&2
    exit 1
  fi
fi

TMP_PLIST=$(mktemp /tmp/shoplist-profile-check.XXXXXX.plist)
trap 'rm -f "$TMP_PLIST"' EXIT
security cms -D -i "$PP_FILE" > "$TMP_PLIST"

python3 - "$TMP_PLIST" <<'PY'
import datetime, plistlib, sys

with open(sys.argv[1], "rb") as f:
    d = plistlib.load(f)
exp = d["ExpirationDate"]
now = datetime.datetime.utcnow()
days = (exp - now).total_seconds() / 86400.0
app_id = d.get("Entitlements", {}).get("application-identifier", "")
print(f"描述文件：{d.get('Name')}")
print(f"AppID：{app_id}")
print(f"到期时间：{exp.strftime('%Y-%m-%d %H:%M UTC')}（剩余 {days:.2f} 天）")
if days <= 0:
    sys.exit("错误：该描述文件已经过期，请先在 Xcode 中重新构建一次获取新的描述文件！")
PY

base64 -i "$PP_FILE" | tr -d '\n' | pbcopy

echo ""
echo "已把新的 BUILD_PROVISION_PROFILE_BASE64 复制到剪贴板（长度 $(base64 -i "$PP_FILE" | tr -d '\n' | wc -c | tr -d ' ') 字符）。"
echo "请打开：https://github.com/pliu2021/ShopList/settings/secrets/actions"
echo "点击 BUILD_PROVISION_PROFILE_BASE64 右侧的铅笔图标（Edit）→ 在 Secret 框里 Cmd+V 粘贴并覆盖旧值 → 保存。"
echo "然后到 Actions → iOS Signed Build 点击 Run workflow 重新生成签名包即可。"
