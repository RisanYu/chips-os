#!/bin/bash
set -eu
: "${GTOKEN:?GTOKEN not set}"
API=https://api.github.com/repos/RisanYu/chips-os
UP=https://uploads.github.com/repos/RisanYu/chips-os
ZIP="/mnt/f/smartisan duo/.work/chips-os-appicons.zip"

python3 - > /tmp/aprel.json <<'PY'
import json
body = (
    "Chips OS 应用图标主题包：按 bundleName 匹配锤子重绘图标。\n\n"
    "## 安装\n"
    "把 zip 内容解压到设备 `/data/chips-os/appicons/`（文件名即包名，如 `com.tencent.mobileqq.png`）。\n\n"
    "## 生效逻辑\n"
    "launcher 的 `appIcon()` 顺序：系统/自家映射 → **本主题包** → 应用自带图标 → 首字母占位；\n"
    "未命中会记 `R3ICON icon-miss <bundleName>` 便于后续补图。\n\n"
    "## 数据\n"
    "- 3,407 个 PNG，78,895,067 B\n"
    "- sha256 `7b6778793efafbe5752e9e40bf2b647d274d75223535830c1b7e0562f7f33f9d`\n"
    "- 来源：github.com/RANH-F/Smartisan-original-launcher 的 `icons/drawable`（5,198 个 / 290 MB），"
    "已剔除 `.9.png`、framework 资源、启动图，并按 ≤40KB 限制体积\n"
    "- 构建脚本：`scripts/icons/build-appicon-pack-wsl.sh [maxKB]`\n"
)
print(json.dumps({
    "tag_name": "appicons-20261220",
    "name": "Chips OS · 应用图标主题包（锤子重绘 3407 个）",
    "body": body, "draft": False, "prerelease": False,
    "target_commitish": "release/revolution-iii",
}))
PY

curl -sS --http1.1 -4 --max-time 60 -o /tmp/aprel-resp.json -w 'release http=%{http_code}\n' \
  -X POST "$API/releases" -H "Authorization: Bearer $GTOKEN" \
  -H 'Accept: application/vnd.github+json' -H 'Content-Type: application/json' \
  --data-binary @/tmp/aprel.json

RID=$(python3 -c "
import json
d = json.load(open('/tmp/aprel-resp.json'))
print(d.get('id') or '')")
if [ -z "$RID" ]; then
  RID=$(curl -sS --http1.1 -4 --max-time 40 "$API/releases/tags/appicons-20261220" \
        -H "Authorization: Bearer $GTOKEN" | python3 -c "import json,sys;print(json.load(sys.stdin).get('id',''))")
fi
echo "release id $RID"

curl -sS --http1.1 -4 --max-time 1800 -o /tmp/ap-asset.json -w 'asset http=%{http_code} up=%{size_upload}\n' \
  -T "$ZIP" "$UP/releases/$RID/assets?name=chips-os-appicons.zip" \
  -H "Authorization: Bearer $GTOKEN" -H 'Content-Type: application/zip'

python3 -c "
import json
d = json.load(open('/tmp/ap-asset.json'))
print(d.get('name'), d.get('size'), d.get('digest'), d.get('browser_download_url'))
"
