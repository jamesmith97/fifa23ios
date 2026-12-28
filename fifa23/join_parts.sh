#!/bin/bash
# Join split game files (name.xci.001, .002, ..., or ByteCutter's name-1.bcut, name-2.bcut, ...) in a folder and unpack archives, removing each piece once it is used
# so that the disk never holds the game twice. Prints no file names: this runs in a public repository's log.
# Usage: join_parts.sh <folder>
set -euo pipefail
cd "$1"
shopt -s nullglob nocaseglob
for first in *.001; do
  whole=${first%.*}; n=1
  mv -- "$first" "$whole"
  while n=$((n + 1)); next="$whole.$(printf %03d "$n")"; [ -f "$next" ]; do
    cat -- "$next" >> "$whole"; rm -- "$next"
  done
  left=("$whole".[0-9][0-9][0-9])
  [ ${#left[@]} -eq 0 ] || { echo "::error::Part $n of a split file is missing"; exit 1; }
  echo "joined $((n - 1)) parts: $(($(wc -c < "$whole") / 1048576)) MB"
done
orphans=(*.[0-9][0-9][0-9])
[ ${#orphans[@]} -eq 0 ] || { echo "::error::A split file has no part 001"; exit 1; }
# ByteCutter starts each piece with the length of a JSON note (4 bytes) and the note: part number, number of parts, checksum. Take it off, checking each piece
strip_note() {   # <piece> <its number>
  python3 -I - "$1" "$2" <<'PY'
import hashlib, json, os, sys
path, number = sys.argv[1], int(sys.argv[2])
with open(path, 'rb') as f:
    n = int.from_bytes(f.read(4), 'little')
    raw = f.read(n) if 2 <= n <= 65536 else b''
    if raw[:1] != b'{': sys.exit(0)   # a piece of plain bytes
    try: note = json.loads(raw)
    except ValueError: sys.exit(0)
    if note.get('partNumber') != number: sys.exit('::error::A piece of a split file has another number in it than in its name')
    if number == 1: open('.parts', 'w').write(str(note.get('totalParts', '')))
    h = hashlib.sha256()
    with open(path + '.plain', 'wb') as out:
        while b := f.read(1 << 22): h.update(b); out.write(b)
if note.get('sha256') and h.hexdigest() != note['sha256'].lower(): sys.exit('::error::A piece of a split file is damaged: upload it again')
os.replace(path + '.plain', path)
PY
}
for first in *.bcut; do
  [[ $first =~ ^(.*[^0-9])(0*1)(\.[A-Za-z]+)$ ]] || continue
  name=${BASH_REMATCH[1]}; width=${#BASH_REMATCH[2]}; tail=${BASH_REMATCH[3]}; n=1
  whole=${name}joined; rm -f .parts
  strip_note "$first" 1
  mv -- "$first" "$whole"
  while n=$((n + 1)); next="$name$(printf "%0${width}d" "$n")$tail"; [ -f "$next" ]; do
    strip_note "$next" "$n"
    cat -- "$next" >> "$whole"; rm -- "$next"
  done
  if [ -s .parts ] && [ "$(cat .parts)" -ne $((n - 1)) ]; then echo "::error::A piece of a split file is missing"; exit 1; fi
  rm -f .parts
  if [ "$(head -c 4 -- "$whole" | tr -d '\0')" = PFS0 ]; then kind=nsp
  elif [ "$(tail -c +257 -- "$whole" | head -c 4 | tr -d '\0')" = HEAD ]; then kind=xci
  else echo "::error::A joined file is neither .nsp nor .xci"; exit 1; fi
  mv -- "$whole" "$whole.$kind"
  echo "joined $((n - 1)) parts into an .$kind: $(($(wc -c < "$whole.$kind") / 1048576)) MB"
done
orphans=(*.bcut)
[ ${#orphans[@]} -eq 0 ] || { echo "::error::A piece of a split file is missing"; exit 1; }
for archive in *.zip *.7z; do
  7z x -y -- "$archive" > /dev/null
  rm -f -- "$archive" "${archive%.*}".z[0-9][0-9]
  echo "unpacked an archive"
done
compressed=(*.nsz *.xcz *.ncz)
[ ${#compressed[@]} -eq 0 ] || { echo "::error::The game is still compressed (.nsz or .xcz): convert it to .nsp or .xci first"; exit 1; }
