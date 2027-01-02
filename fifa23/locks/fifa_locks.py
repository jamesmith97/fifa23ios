"""The locks of FIFA 23's own program, made to hold on an iPhone's processor.
EA's locks take the lock with a plain exclusive load and store (ldxr, stxr) and put no barrier after it. A processor may then read what the lock guards before the lock is really held. The Switch's does so
rarely if ever; an iPhone's looks much further ahead. In a log of 2 January 2027 one block of an allocator had been given out twice (main+0xf7dc, its lock at 0xf838 and 0xf86c), and the game closed
itself in the next animation. With ldaxr in place of ldxr nothing behind the load is read before it; the rest of the instruction is the same, one bit differs."""
import array

ACQUIRE = 1 << 15


def acquire(image, end):
    """Every ldxr (also of a byte or half) in the first `end` bytes of image, a bytearray, that has its stxr of the same size and address register nearby. Returns how many were changed"""
    code = array.array('I', bytes(image[:end & ~3])); found = []
    for i, w in enumerate(code):
        if w & 0x3FFFFC00 != 0x085F7C00: continue
        # the store may stand before the load: loops are laid out either way
        if any(x & 0xFFE07C00 == 0x08007C00 | w & 0xC0000000 and not (x ^ w) & 0x3E0 for x in code[max(0, i - 24):i + 32]): found.append(i * 4)
    for at in found: image[at + 1] |= ACQUIRE >> 8
    return len(found)
