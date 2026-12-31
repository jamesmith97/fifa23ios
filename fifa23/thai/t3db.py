"""EA T3DB language tables (LanguageStrings: hashid, stringid, sourcetext), read and written whole."""
import collections, heapq, struct

_T = []
for i in range(256):
    c = i << 24
    for _ in range(8):
        c = ((c << 1) ^ 0x04C11DB7 if c & 0x80000000 else c << 1) & 0xffffffff
    _T.append(c)


def crc(b):
    c = 0xffffffff
    for x in b:
        c = ((c << 8) & 0xffffffff) ^ _T[(c >> 24) ^ x]
    return c


NONE = 0xffffffff
HEAD, RECORDS = 72, 120   # field descriptions, then 16-byte records: text offset, hash, id offset, 0


def read(d):
    """[(hash, id bytes, text bytes)] in the file's order."""
    assert d[:4] == b'DB\0\x08' and struct.unpack_from('<I', d, 8)[0] == len(d)
    for a, b in ((0, 20), (24, 32), (36, 68), (HEAD, len(d) - 4)):
        assert crc(d[a:b]) == struct.unpack_from('<I', d, b)[0], f'checksum at {b}'
    n = struct.unpack_from('<H', d, 52)[0]
    h = RECORDS + 16 * n
    recs = [struct.unpack_from('<IiII', d, RECORDS + 16 * i) for i in range(n)]
    tree = min(min(r[0], r[2]) for r in recs)
    nodes = [tuple(d[h + i:h + i + 4]) for i in range(0, tree, 4)]

    def text(off, wide):
        if off == NONE:
            return None
        p = h + off
        size = d[p] if not wide else d[p] << 8 | d[p + 1]
        p += 1 + wide
        out, node = bytearray(), 0
        while len(out) < size:
            byte = d[p]; p += 1
            for bit in range(7, -1, -1):
                l, lc, r, rc = nodes[node]
                nxt, ch = (r, rc) if byte >> bit & 1 else (l, lc)
                if nxt:
                    node = nxt
                else:
                    out.append(ch); node = 0
                    if len(out) == size:
                        break
        return bytes(out)
    return [(r[1], text(r[2], 0), text(r[0], 1)) for r in recs]


def write(old, rows):
    """`old` with its strings replaced by `rows` (same form as read gives)."""
    freq = collections.Counter()
    for _, i, t in rows:
        freq.update(i or b''); freq.update(t or b'')
    heap = [(f, k, c) for k, (c, f) in enumerate(sorted(freq.items()))]
    heapq.heapify(heap); k = len(heap)
    while len(heap) > 1:
        a, b = heapq.heappop(heap), heapq.heappop(heap)
        heapq.heappush(heap, (a[0] + b[0], k, (a[2], b[2]))); k += 1
    nodes, queue, codes = [], collections.deque([(heap[0][2], '')]), {}
    count = 1
    while queue:
        (l, r), code = queue.popleft()
        row = []
        for side, bit in ((l, '0'), (r, '1')):
            if isinstance(side, tuple):
                row += [count, 0]; count += 1; queue.append((side, code + bit))
            else:
                row += [0, side]; codes[side] = code + bit
        nodes.append(bytes(row))
    data = bytearray(b''.join(nodes)); recs = bytearray()

    def put(s, wide):
        if s is None:
            return NONE
        off = len(data)
        data.extend(struct.pack('>H' if wide else 'B', len(s)))
        bits = ''.join([codes[c] for c in s]); bits += '0' * (-len(bits) % 8)
        if bits:
            data.extend(int(bits, 2).to_bytes(len(bits) // 8, 'big'))
        return off
    for h, i, t in rows:
        a = put(t, 1); b = put(i, 0)
        recs += struct.pack('<IiII', a, h, b, 0)
    data.extend(b'\0' * (-len(data) % 4))
    head = bytearray(old[36:HEAD - 4])
    struct.pack_into('<I', head, 12, len(data)); struct.pack_into('<HH', head, 16, len(rows), len(rows))
    body = bytes(old[HEAD:RECORDS]) + recs + data
    total = 72 + len(body) + 4
    top = b'DB\0\x08\0\0\0\0' + struct.pack('<III', total, 0, old[16])
    return b''.join([top, struct.pack('<I', crc(top)), old[24:36], bytes(head), struct.pack('<I', crc(head)), body, struct.pack('<I', crc(body))])


def big_list(d):
    n = struct.unpack_from('>I', d, 8)[0]; p = 16; out = []
    for _ in range(n):
        o, s = struct.unpack_from('>II', d, p); e = d.index(b'\0', p + 8)
        out.append((d[p + 8:e].decode('latin1'), o, s)); p = e + 1
    return out
