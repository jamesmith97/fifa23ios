"""The Thai translation as a mod: changed parts of the game's packages (.splice, see fifa23/splice) with the translated texts and the fonts that can show them.
Usage: make_mod.py <folder pull.py made> <new folder for the mod> <translation.csv>...
A translation is a CSV with the columns id and thai. English is the language replaced: the game shows Thai while it is set to English.
Needs: pip install fonttools uharfbuzz pyooz pythainlp"""
import csv, re, struct, sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
import ea, fonts, length, t3db

KANIT = Path(__file__).parent / 'kanit'
NAMES = {'CM_DefaultFirstName': 'คุณ', 'CM_DefaultLastName': 'ผู้จัดการ'}   # the manager's until the player types one: a save keeps 32 bytes of each, ten Thai letters (names/names.h)
RUN = re.compile('[\u0e01-\u0e5b]{12,}')


class Package:
    """Files replaced in a .big: the new ones go to the end, and its list and the .bh, which repeats the list, point there."""
    def __init__(self, names, size):
        self.size = size; self.big, self.bh = {}, {}; self.at = {}; p = 16
        for i, n in enumerate(names):
            self.at[n] = (i, p); p += 9 + len(n)
        self.old = size

    def put(self, name, data):
        i, p = self.at[name]; to = -(-self.size // 2048) * 2048
        if to > self.size: self.big[self.size] = bytes(to - self.size)
        self.big[to] = data; self.size = to + len(data)
        self.big[p] = self.bh[16 + 20 * i] = struct.pack('>II', to, len(data))
        self.big[4] = struct.pack('<I', self.size)


def splice(parts, base, size):
    head, body = b'', b''; src = 32 + 24 * len(parts)
    for at, d in sorted(parts.items()):
        head += struct.pack('<3Q', at, len(d), src + len(body)); body += d
    return b'TLSPLIC1' + struct.pack('<QQII', base, size, len(parts), 0) + head + body


def translate(rows, thai, thaifont, used):
    from pythainlp import word_tokenize
    out = []
    for h, i, t in rows:
        k = (i or b'').decode()
        if k in NAMES and k in thai:
            new = thaifont.spell(NAMES[k]).encode(); assert len(new) < 32, k
            used.add(k); t = new
        elif k in thai:
            new = thai[k].replace('\r\n', '\n').strip('\n')
            new = RUN.sub(lambda m: '\u200b'.join(word_tokenize(m[0], engine='newmm')), new)   # Thai has no spaces: where a line may break
            new = thaifont.spell(new)
            if b'\r\n' in (t or b''): new = new.replace('\n', '\r\n') + ('\r\n' if t.endswith(b'\r\n') else '')
            new = length.fit(new, t)
            assert new, f'{k}: too long for the game, shorten the translation (length.py)'
            used.add(k); t = new
        out.append((h, i, t))
    return out


def weight(name):
    return 'Bold' if 'heavy' in name or 'extrabold' in name else 'SemiBold' if 'bold' in name else 'Medium' if 'medium' in name and not name.startswith('ea') else 'Regular'


def font(path):
    return fonts.add(ea.unpack(path.read_bytes()), KANIT / f'Kanit-{weight(path.name)}.ttf', fonts.Thai(KANIT / 'Kanit-Medium.ttf'), size=0.9)


if __name__ == '__main__':
    game, target, *files = sys.argv[1:]
    thai = {r['id']: r['thai'] for f in files for r in csv.DictReader(open(f, encoding='utf-8-sig', newline='')) if r['thai'].strip()}
    letters = fonts.Thai(KANIT / 'Kanit-Medium.ttf'); used = set(); out = {}
    for big, table in (('locale.big', 'data/loc/eng_us.db'), ('patch.big', 'data/loc/eng_us_upd.db')):
        data = Path(game, big).read_bytes(); listed = t3db.big_list(data); pack = Package([n for n, _, _ in listed], len(data))
        at, size = next((o, s) for n, o, s in listed if n == table); old = data[at:at + size]
        rows = translate(t3db.read(old), thai, letters, used); new = t3db.write(old, rows)
        assert t3db.read(new) == rows
        pack.put(table, new)
        out['data/loc/locale.big' if big == 'locale.big' else big] = (pack.big, len(data), pack.size)
        bh = Path(game, big[:-3] + 'bh')
        if bh.exists(): out[bh.name] = (pack.bh, bh.stat().st_size, bh.stat().st_size)
    sizes, *names = Path(game, 'data1.tsv').read_text().splitlines(); size, index = map(int, sizes.split('\t'))
    pack = Package(names, size)
    chosen = sorted(f for f in Path(game, 'fonts').iterdir() if not re.search('digits|caps', f.name))   # those have figures or capitals alone
    with ProcessPoolExecutor() as pool:
        for f, data in zip(chosen, pool.map(font, chosen)): pack.put('data/ui/fonts/' + f.name, data)
    out['data1.big'] = (pack.big, size, pack.size); out['data1.bh'] = (pack.bh, index, index)
    for name, (parts, base, size) in out.items():
        to = Path(target, name + '.splice'); to.parent.mkdir(parents=True, exist_ok=True); to.write_bytes(splice(parts, base, size))
    print(f'{len(used)} of {len(thai)} lines are in the game, {len(chosen)} fonts')
