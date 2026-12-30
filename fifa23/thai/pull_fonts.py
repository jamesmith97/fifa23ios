"""The list of files inside the game's .big packages, and its fonts, for the Thai translation.
Usage: pull_fonts.py <touchline23 checkout> <nxrom library> <base> <update> <keys> <output folder>
Prints counts only: this runs in a public repository's log."""
import sys
from pathlib import Path
import struct

tl, library, base, update, keys, out = sys.argv[1:]
sys.path.insert(0, str(Path(tl, 'tools/nxrom').resolve()))
from resourcefs import ResourceFS

out = Path(out); (out / 'fonts').mkdir(parents=True, exist_ok=True)
with ResourceFS(library, base=base, update=update, keys=keys, title=0x01001C8016B4E000) as fs, open(out / 'files.tsv', 'w') as names:
    for big in ('data0', 'data1', 'data2', 'data3', 'cards0', 'itembgs', 'patch', 'eng_us_2'):
        try:
            f = fs.open(big + '.big', buffering=0)
        except OSError:
            print(f'{big}: not there'); continue
        with f:
            def read(at, n):
                f.seek(at); b = bytearray()
                while len(b) < n:
                    piece = f.read(min(n - len(b), 1 << 20))
                    if not piece: raise EOFError(big)
                    b += piece
                return bytes(b)
            count, size = struct.unpack('>II', read(8, 8))
            head = read(0, size); p = 16; fonts = 0
            for _ in range(count):
                o, s = struct.unpack_from('>II', head, p); e = head.index(b'\0', p + 8); name = head[p + 8:e].decode('latin1'); p = e + 1
                names.write(f'{big}\t{o}\t{s}\t{name}\n')
                if 'font' in name.lower() or name.lower().endswith(('.ttf', '.otf')):
                    fonts += 1; to = out / 'fonts' / f'{big}__{name.replace("/", "__")}'; to.write_bytes(read(o, s))
            print(f'{big}: {count} files, {fonts} fonts')
