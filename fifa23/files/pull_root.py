"""Takes small files that lie beside the game's big packages (their exact names), for the owner's private repository. Prints no contents: this runs in a public repository's log.
Usage: pull_root.py <touchline23 checkout> <nxrom library> <base> <update> <keys> <output folder> <name>..."""
import sys
from pathlib import Path
tl, library, base, update, keys, out, *names = sys.argv[1:]
sys.path.insert(0, str(Path(tl, 'tools/nxrom').resolve()))
from resourcefs import ResourceFS
Path(out).mkdir(parents=True, exist_ok=True)
with ResourceFS(library, base=base, update=update, keys=keys, title=0x01001C8016B4E000) as fs:
    for n in names:
        assert '/' not in n; size = fs.stat(n).size; assert size < 4 << 20
        with fs.open(n, buffering=0) as f:
            b = bytearray()
            while len(b) < size:
                piece = f.read(size - len(b)); assert piece; b += piece
        Path(out, n).write_bytes(b); print('taken:', len(b), 'bytes')
