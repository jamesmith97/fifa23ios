"""Takes the career mode's calendar files, the balls with their menu pictures and the league and club crest pictures out of the owner's game files, for the owner's own season mod.
Usage: pull.py <touchline23 checkout> <nxrom library> <base> <update> <keys> <output folder>
With a list of names as a last argument it takes those files instead (a name that ends with * stands for all that begin so, from all the big packages; <package>.big.head gives its list, size and .bh) and adds all.tsv: package, size and name of every file.
Prints no names: this runs in a public repository's log."""
import struct, sys
from pathlib import Path

tl, library, base, update, keys, out, *more = sys.argv[1:]
sys.path.insert(0, str(Path(tl, 'tools/nxrom').resolve()))
from resourcefs import ResourceFS

WANT = {'data1.big': ('dlc/', 'data/ui/imgassets/settingsimg/ball_', 'data/ui/imgassets/league', 'data/ui/imgassets/trophy/', 'data/ui/imgassets/crest/l'), 'data3.big': ('data/sceneassets/ball/', 'data/sceneassets/leaguelogo/')}

if more:
    names = tuple(Path(more[0]).read_text().split('\n')[:-1]); listed = {x for x in names if x[-1:] != '*'}; begin = tuple(x[:-1] for x in names if x[-1:] == '*')
    WANT = {f'data{i}.big': names for i in [*range(10), 'x']} | {'patch.big': names}; every = []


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
        if more:
            try: fs.stat(big)
            except OSError: continue
        with fs.open(big, buffering=0) as f:
            count, size = struct.unpack('>II', read(f, 8, 8)); head = read(f, 0, size); p = 16
            for _ in range(count):
                o, s = struct.unpack_from('>II', head, p); e = head.index(b'\0', p + 8); name = head[p + 8:e].decode('latin1'); p = e + 1
                if more: every.append(f'{big}\t{s}\t{name}')
                if '..' in name or (name not in listed and not name.startswith(begin or '\0') if more else not name.startswith(want)): continue
                t = Path(out, name); t.parent.mkdir(parents=True, exist_ok=True); t.write_bytes(read(f, o, s)); n += 1
        if f'{big}.head' in want:
            Path(out, big + '.head').write_bytes(head); Path(out, big + '.size').write_text(str(fs.stat(big).size)); bh = big.replace('.big', '.bh')
            with fs.open(bh, buffering=0) as f: Path(out, bh).write_bytes(read(f, 0, fs.stat(bh).size))
        if more: continue
        bh = big.replace('.big', '.bh')
        with fs.open(bh, buffering=0) as f: Path(out, bh).write_bytes(read(f, 0, fs.stat(bh).size))
if more: Path(out, 'all.tsv').write_text('\n'.join(every))
print(n, 'files')
