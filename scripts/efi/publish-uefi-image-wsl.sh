#!/bin/bash
# Publish the UEFI-fixed deliverable image: create the release, then upload SHA256SUMS.txt
# and the five 1800 MB parts as assets (uploads.github.com, HTTP/1.1, per-asset retry).
# Token from $GTOKEN. Run from WSL, detached (setsid nohup) because it takes ~30-90 min.
set -u
: "${GTOKEN:?GTOKEN not set}"
OWNER=RisanYu
REPO=openharmony-tnt-desktop
TAG=v0.3.1-revolution-iii-uefi
API="https://api.github.com/repos/$OWNER/$REPO"
UP="https://uploads.github.com/repos/$OWNER/$REPO"
DIR="/mnt/f/smartisan duo/.work/release-uefi"
BODY="/mnt/f/smartisan duo/.work/efi/release-body-uefi-image.md"
LOG=/home/duo/uefi-upload.log

log() { echo "$(date +%m-%d_%H:%M:%S) $*" | tee -a "$LOG"; }

python3 - "$BODY" > /tmp/uefi-rel.json <<'PY'
import json, sys
body = open(sys.argv[1], encoding='utf-8').read()
print(json.dumps({"tag_name": "v0.3.1-revolution-iii-uefi",
                  "name": "Revolution III · x86_64 UEFI 引导修复镜像 v0.3.1",
                  "body": body, "draft": False, "prerelease": False,
                  "target_commitish": "release/revolution-iii"}))
PY

curl -sS --http1.1 -4 --max-time 60 -o /tmp/uefi-rel-resp.json -w 'release http=%{http_code}\n' \
  -X POST "$API/releases" -H "Authorization: Bearer $GTOKEN" \
  -H 'Accept: application/vnd.github+json' -H 'Content-Type: application/json' \
  --data-binary @/tmp/uefi-rel.json >> "$LOG" 2>&1
RID=$(python3 -c "
import json
d=json.load(open('/tmp/uefi-rel-resp.json'))
print(d.get('id') or [a for a in []] or '')
" 2>/dev/null)
if [ -z "$RID" ]; then
  # already exists -> look it up
  RID=$(curl -sS --http1.1 -4 --max-time 40 "$API/releases/tags/$TAG" -H "Authorization: Bearer $GTOKEN" \
        | python3 -c "import json,sys;print(json.load(sys.stdin).get('id',''))")
fi
log "release id $RID"
[ -n "$RID" ] || { log "NO_RELEASE_ID"; exit 1; }

existing() {
  curl -sS --http1.1 -4 --max-time 40 "$API/releases/$RID" -H "Authorization: Bearer $GTOKEN" \
    | python3 -c "import json,sys;print(' '.join(a['name'] for a in json.load(sys.stdin).get('assets',[])))" 2>/dev/null
}

upload() {
  local f="$1" name="$2" sz
  sz=$(stat -c %s "$f")
  # -T streams the file (PUT); --data-binary would load the whole 1.8 GiB part into RAM and die
  for try in 1 2 3 4 5 6; do
    code=$(curl -sS --http1.1 -4 --max-time 3000 -o /tmp/uefi-asset-resp.json -w '%{http_code}' \
      -T "$f" "$UP/releases/$RID/assets?name=$name" -H "Authorization: Bearer $GTOKEN" \
      -H 'Content-Type: application/octet-stream')
    if [ "$code" = "201" ]; then log "UPLOADED $name ($sz B) attempt $try"; return 0; fi
    if [ "$code" = "422" ]; then log "EXISTS $name"; return 0; fi
    log "retry $name attempt $try http=$code"
    sleep 30
  done
  log "FAILED $name"
  return 1
}

have=$(existing)
log "existing assets: $have"
cd "$DIR" || exit 1
for name in SHA256SUMS.txt rev3-uefi-x86_64.img.part0 rev3-uefi-x86_64.img.part1 \
            rev3-uefi-x86_64.img.part2 rev3-uefi-x86_64.img.part3 rev3-uefi-x86_64.img.part4; do
  case " $have " in *" $name "*) log "skip $name (already present)"; continue;; esac
  [ -f "$name" ] || { log "missing local file $name"; continue; }
  ct='application/octet-stream'
  [ "$name" = "SHA256SUMS.txt" ] && ct='text/plain'
  upload "$name" "$name" || break
done

# final verification against the public digests
curl -sS --http1.1 -4 --max-time 60 "$API/releases/tags/$TAG" -H "Authorization: Bearer $GTOKEN" \
  | python3 -c "
import json,sys
d=json.load(sys.stdin)
for a in d.get('assets',[]):
    print(a['name'], a['size'], a.get('digest'))
" >> "$LOG" 2>&1
log "UPLOAD_LOOP_DONE"
