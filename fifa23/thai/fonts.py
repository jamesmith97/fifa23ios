"""Thai letters for the game's fonts, and Thai text spelled for them.
The game draws each character on its own, so a vowel or tone mark would land in the same place over every consonant. HarfBuzz works out here where Kanit (OFL) puts each mark in each
combination; every distinct place becomes a character of its own in the private use area, and `spell` writes the translation with those."""
import io
import struct
import uharfbuzz as hb
from fontTools.pens.recordingPen import DecomposingRecordingPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont, newTable
from fontTools.ttLib.tables._c_m_a_p import CmapSubtable

BASES = [chr(c) for c in range(0xE01, 0xE2F)]
BELOW, ABOVE, TONES, AM = 'ฺุู', 'ัิีึื็ํ', '่้๊๋์', 'ำ'
FIRST = 0xF100   # private use from here on; none of the game's fonts has characters there
NIKHAHIT, AA = 'ํ', 'า'


class Shaper:
    def __init__(self, path):
        self.tt = TTFont(path); self.names = self.tt.getGlyphOrder()
        self.font = hb.Font(hb.Face(open(path, 'rb').read()))

    def marks(self, base, rest):
        """What Kanit draws for base + rest: the base's glyph, then (glyph, x from the end of the base, y) of each mark, with a sara am's aa left out."""
        b = hb.Buffer(); b.add_str(base + rest); b.script = 'Thai'; b.direction = 'ltr'; b.language = 'th'
        hb.shape(self.font, b)
        out, pen, first = [], 0, None
        aa = self.tt.getBestCmap()[ord(AA)]
        for g, p in zip(b.glyph_infos, b.glyph_positions):
            name = self.names[g.codepoint]
            if first is None: first = (name, p.x_advance)
            elif not (AM in rest and name.split('.')[0] == aa.split('.')[0]): out.append((name, pen + p.x_offset - first[1], p.y_offset))
            pen += p.x_advance
        return first, out


def clusters():
    """Every base with the marks that can follow it, in the order they are typed."""
    for c in BASES:
        for low in ('', *BELOW):
            for up in ('', *ABOVE):
                if low and up: continue
                for tone in ('', *TONES):
                    if low or up or tone: yield c, low + up + tone
        for tone in ('', *TONES[:4]): yield c, tone + AM


class Thai:
    """The private characters: one plan for all fonts, made from one weight; every font then draws them from its own weight."""
    def __init__(self, path):
        s = Shaper(path); plan = {}; self.text = {}; self.need = []   # need: (base, rest, which mark; -1 is the base itself)
        plain = {c: s.marks(c, '')[0][0] for c in BASES}
        for c, rest in clusters():
            (first, _), marks = s.marks(c, rest)
            typed = (NIKHAHIT + rest[:-1]) if rest.endswith(AM) else rest
            assert len(marks) == len(typed), (c, rest, marks)
            def code(key, need):
                if key not in plan: plan[key] = chr(FIRST + len(plan)); self.need.append(need)
                return plan[key]
            out = c if first == plain[c] else code((first,), (c, rest, -1))
            for i, (g, x, y) in enumerate(marks): out += code((g, round(x / 24), round(y / 24)), (c, rest, i))
            self.text[c + rest] = out + (AA if rest.endswith(AM) else '')
        assert FIRST + len(plan) <= 0xF8FF, len(plan)
        self.longest = max(map(len, self.text))

    def spell(self, text):
        out, i = [], 0
        while i < len(text):
            if text[i] in BASES:
                for n in range(self.longest, 1, -1):
                    if text[i:i + n] in self.text:
                        out.append(self.text[text[i:i + n]]); i += n; break
                else: out.append(text[i]); i += 1
            else: out.append(text[i]); i += 1
        return ''.join(out)


def characters(b, order):
    form = struct.unpack_from('>H', b)[0]; out = {}
    if form == 4:
        n = struct.unpack_from('>H', b, 6)[0] // 2
        ends, starts, deltas, ranges = ([*struct.unpack_from(f'>{n}H', b, 14 + 2 * n * k + 2 * (k > 0))] for k in range(4))
        for i in range(n):
            for u in range(starts[i], min(ends[i], 0xfffe) + 1):
                g = u if not ranges[i] else struct.unpack_from('>H', b, 16 + 6 * n + 2 * i + ranges[i] + 2 * (u - starts[i]))[0]
                if g or not ranges[i]: g = (g + deltas[i]) & 0xffff
                if g: out[u] = order[g]
    elif form == 12:
        for k in range(struct.unpack_from('>I', b, 12)[0]):
            first, last, g = struct.unpack_from('>3I', b, 16 + 12 * k)
            out.update({u: order[g + u - first] for u in range(first, last + 1)})
    else: raise ValueError(f'cmap format {form}')
    return out


def add(data, path, thai, narrow=True, size=1.0):
    """The game's font `data` with the Thai of the Kanit weight at `path`."""
    t = TTFont(io.BytesIO(data), recalcTimestamp=False); order = [f'g{i}' for i in range(t['maxp'].numGlyphs)]; t.setGlyphOrder(order)   # the fonts name no glyphs, and their Mac cmap is cut short
    raw = t.reader['cmap']; cmap = {}
    for i in range(struct.unpack_from('>H', raw, 2)[0]):
        platform, enc, at = struct.unpack_from('>HHI', raw, 4 + 8 * i)
        if platform != 1: cmap.update(characters(raw[at:], order))
    s = Shaper(path); src = s.tt; sc, sg = src.getBestCmap(), src.getGlyphSet()

    def box(font_glyf, name): g = font_glyf[name]; return g.xMax - g.xMin, g.yMax
    kw, kh = box(src['glyf'], sc[ord('H')]); w, h = box(t['glyf'], cmap[ord('H')])
    sy = h / kh * size
    sx = min(max(w / kw, sy * 0.72), sy * 1.08) if narrow else sy

    def put(name, glyph, advance, x=0, y=0):
        rec = DecomposingRecordingPen(sg); sg[glyph].draw(rec)
        pen = TTGlyphPen(None); rec.replay(TransformPen(pen, (sx, 0, 0, sy, x * sx, y * sy)))
        g = pen.glyph(); g.recalcBounds(t['glyf']); t['glyf'][name] = g   # joins the glyph order too
        t['hmtx'][name] = (round(advance * sx), g.xMin if g.numberOfContours else 0)

    for u in [*range(0xE01, 0xE3B), *range(0xE3F, 0xE5C)]:
        if u in cmap or u not in sc: continue
        name = f'uni{u:04X}'; put(name, sc[u], src['hmtx'][sc[u]][0]); cmap[u] = name
    for i, (c, rest, which) in enumerate(thai.need):
        assert FIRST + i not in cmap
        (first, adv), marks = s.marks(c, rest); name = f'uni{FIRST + i:04X}'
        if which < 0: put(name, first, adv)
        else: put(name, marks[which][0], 0, *marks[which][1:])
        cmap[FIRST + i] = name
    table = newTable('cmap'); table.tableVersion = 0; table.tables = []
    for fmt, platform, enc in ((4, 0, 3), (4, 3, 1)):
        sub = CmapSubtable.newSubtable(fmt); sub.platformID, sub.platEncID, sub.language = platform, enc, 0
        sub.cmap = {u: n for u, n in cmap.items() if u < 0xffff}; table.tables.append(sub)
    if any(u > 0xffff for u in cmap):
        sub = CmapSubtable.newSubtable(12); sub.platformID, sub.platEncID, sub.language, sub.reserved, sub.length, sub.nGroups = 3, 10, 0, 0, 0, 0
        sub.cmap = dict(cmap); table.tables.append(sub)
    t['cmap'] = table
    out = io.BytesIO(); t.save(out); return out.getvalue()
