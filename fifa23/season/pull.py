"""Takes the career mode's calendar files, the balls with their menu pictures and the league and club crest pictures out of the owner's game files, for the owner's own season mod.
Usage: pull.py <touchline23 checkout> <nxrom library> <base> <update> <keys> <output folder>
Prints no names: this runs in a public repository's log."""
import struct, sys
from pathlib import Path

tl, library, base, update, keys, out = sys.argv[1:]
sys.path.insert(0, str(Path(tl, 'tools/nxrom').resolve()))
from resourcefs import ResourceFS

WANT = {'data1.big': ('dlc/', 'data/ui/imgassets/settingsimg/ball_', 'data/ui/imgassets/league', 'data/ui/imgassets/trophy/', 'data/ui/imgassets/crest/l'), 'data3.big': ('data/sceneassets/ball/', 'data/sceneassets/leaguelogo/')}


def read(f, at, n):
    f.seek(at); b = bytearray()
    while len(b) < n:
        piece = f.read(min(n - len(b), 1 << 20))
        if not piece: raise EOFError
        b += piece
    return bytes(b)


n = 0
with ResourceFS(library, base=base, update=update, keys=keys, title=0x01001C8016B4E000) as fs:
    for big, want in WANT.items():
        with fs.open(big, buffering=0) as f:
            count, size = struct.unpack('>II', read(f, 8, 8)); head = read(f, 0, size); p = 16
            for _ in range(count):
                o, s = struct.unpack_from('>II', head, p); e = head.index(b'\0', p + 8); name = head[p + 8:e].decode('latin1'); p = e + 1
                if not name.startswith(want) or '..' in name: continue
                t = Path(out, name); t.parent.mkdir(parents=True, exist_ok=True); t.write_bytes(read(f, o, s)); n += 1
        bh = big.replace('.big', '.bh')
        with fs.open(bh, buffering=0) as f: Path(out, bh).write_bytes(read(f, 0, fs.stat(bh).size))
print(n, 'files')
