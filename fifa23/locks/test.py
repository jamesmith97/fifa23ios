"""python3 fifa23/locks/test.py"""
import struct
from fifa_locks import acquire

NOP, LDXR, STXR, LDAXR = 0xD503201F, 0xC85F7E88, 0xC8097E88, 0xC85FFE88   # ldxr x8,[x20]; stxr w9,x8,[x20]; ldaxr x8,[x20]
STLXR, OTHER, LDXRB, STXRB, LDXP = 0xC809FE88, 0xC8097EA8, 0x085F7E88, 0x08097E88, 0xC87F2688
pack = lambda *w: bytearray(struct.pack(f'<{len(w)}I', *w))
words = lambda b: list(struct.unpack(f'<{len(b) // 4}I', b))


def check(before, after, n):
    b = pack(*before); assert acquire(b, len(b)) == n and words(b) == list(after), [hex(w) for w in words(b)]


check([LDXR, NOP, STXR], [LDAXR, NOP, STXR], 1)
check([STXR, NOP, LDXR], [STXR, NOP, LDAXR], 1)   # a loop laid out the other way round
check([LDXR, STLXR][:1] + [NOP], [LDXR, NOP], 0)  # no store: left alone
check([LDXR, OTHER], [LDXR, OTHER], 0)            # another address
check([LDXR, STXRB], [LDXR, STXRB], 0)            # another size
check([LDXRB, STXRB], [LDXRB | 1 << 15, STXRB], 1)
check([LDAXR, STXR], [LDAXR, STXR], 0)
check([LDXP, STXR], [LDXP, STXR], 0)
b = pack(LDXR, STXR, LDXR, STXR); assert acquire(b, 8) == 1 and words(b) == [LDAXR, STXR, LDXR, STXR]   # only the code
print('locks: ok')
