"""Takes what the Thai translation is made from out of the owner's game files: the text packages, the fonts and the list of files that data1.big holds.
Usage: pull.py <touchline23 checkout> <nxrom library> <base> <update> <keys> <output folder>
Prints no names: this runs in a public repository's log."""
import struct, sys
from pathlib import Path

tl, library, base, update, keys, out = sys.argv[1:]
sys.path.insert(0, str(Path(tl, 'tools/nxrom').resolve()))
from resourcefs import ResourceFS

out = Path(out); (out / 'fonts').mkdir(parents=True, exist_ok=True)


def read(f, at, n):
    f.seek(at); b = bytearray()
    while len(b) < n:
        piece = f.read(min(n - len(b), 1 << 20))
        if not piece: raise EOFError
        b += piece
    return bytes(b)


with ResourceFS(library, base=base, update=update, keys=keys, title=0x01001C8016B4E000) as fs:
    for name in ('data/loc/locale.big', 'patch.big', 'patch.bh'):
        with fs.open(name, buffering=0) as f: (out / name.split('/')[-1]).write_bytes(read(f, 0, fs.stat(name).size))
    with fs.open('data1.big', buffering=0) as f, open(out / 'data1.tsv', 'w') as names:
        names.write(f'{fs.stat("data1.big").size}\t{fs.stat("data1.bh").size}\n')
        count, size = struct.unpack('>II', read(f, 8, 8)); head = read(f, 0, size); p = 16; fonts = 0
        for _ in range(count):
            o, s = struct.unpack_from('>II', head, p); e = head.index(b'\0', p + 8); name = head[p + 8:e].decode('latin1'); p = e + 1
            names.write(name + '\n')
            if name.startswith('data/ui/fonts/') and name.count('/') == 3 and name.endswith('.ttf'):
                fonts += 1; (out / 'fonts' / name.split('/')[-1]).write_bytes(read(f, o, s))
print(f'{count} files listed, {fonts} fonts')
