#!/bin/bash
# Checks join_parts.sh on small made-up files.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fresh() { rm -rf "$t/g"; mkdir "$t/g"; }
head -c 2500000 /dev/urandom > "$t/game"
fresh; split -b 200000 -a 3 --numeric-suffixes=1 "$t/game" "$t/g/My Game.xci."; cp "$t/game" "$t/g/update.nsp"
bash "$here/join_parts.sh" "$t/g"
cmp "$t/game" "$t/g/My Game.xci"; cmp "$t/game" "$t/g/update.nsp"; [ "$(ls "$t/g" | wc -l)" -eq 2 ]
fresh; for n in 001 003; do echo x > "$t/g/a.xci.$n"; done
! bash "$here/join_parts.sh" "$t/g" > /dev/null || { echo 'a missing middle part was accepted'; exit 1; }
fresh; echo x > "$t/g/a.xci.002"
! bash "$here/join_parts.sh" "$t/g" > /dev/null || { echo 'a missing first part was accepted'; exit 1; }
fresh; echo x > "$t/g/a.nsz"
! bash "$here/join_parts.sh" "$t/g" > /dev/null || { echo 'a compressed game was accepted'; exit 1; }
cut() {   # the way ByteCutter names its pieces
  local n=0 f; split -b 200000 -a 3 -d "$1" "$t/piece."; for f in "$t"/piece.*; do n=$((n + 1)); mv "$f" "$t/g/$2-$n.bcut"; done
}
{ printf 'PFS0'; cat "$t/game"; } > "$t/nsp"; { head -c 256 /dev/zero; printf 'HEAD'; cat "$t/game"; } > "$t/xci"
fresh; cut "$t/xci" 'FIFA.23'; cut "$t/nsp" update
bash "$here/join_parts.sh" "$t/g"
cmp "$t/xci" "$t/g/FIFA.23-joined.xci"; cmp "$t/nsp" "$t/g/update-joined.nsp"; [ "$(ls "$t/g" | wc -l)" -eq 2 ]
fresh; cut "$t/xci" game; rm "$t/g/game-3.bcut"
! bash "$here/join_parts.sh" "$t/g" > /dev/null || { echo 'a missing ByteCutter piece was accepted'; exit 1; }
fresh; cut "$t/game" game
! bash "$here/join_parts.sh" "$t/g" > /dev/null || { echo 'an unknown file was accepted'; exit 1; }
note() {   # ByteCutter's newer pieces: each starts with a note
  cut "$1" "$2"
  python3 - "$t/g" "$2" <<'PY'
import glob, hashlib, json, sys
fs = glob.glob(f'{sys.argv[1]}/{sys.argv[2]}-*.bcut')
for p in fs:
    b = open(p, 'rb').read(); j = json.dumps({'partNumber': int(p[:-5].rsplit('-', 1)[1]), 'totalParts': len(fs), 'sha256': hashlib.sha256(b).hexdigest()}).encode()
    open(p, 'wb').write(len(j).to_bytes(4, 'little') + j + b)
PY
}
fresh; note "$t/nsp" game; bash "$here/join_parts.sh" "$t/g"; cmp "$t/nsp" "$t/g/game-joined.nsp"; [ "$(ls -A "$t/g" | wc -l)" -eq 1 ]
fresh; note "$t/nsp" game; last=$(ls "$t/g" | sort -t- -k2 -n | tail -1); rm "$t/g/$last"
! bash "$here/join_parts.sh" "$t/g" > /dev/null || { echo 'a missing last piece was accepted'; exit 1; }
fresh; note "$t/nsp" game; printf x >> "$t/g/game-2.bcut"
! bash "$here/join_parts.sh" "$t/g" > /dev/null 2>&1 || { echo 'a damaged piece was accepted'; exit 1; }
echo 'join_parts: ok'
