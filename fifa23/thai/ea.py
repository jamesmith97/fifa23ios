"""EA's chunked packing ('chunoodl': pieces packed with Oodle). Unpacking needs pyooz; a game that finds a file unpacked reads it as it is."""
import struct


def unpack(b):
    if b[:8] != b'chunoodl':
        return b
    import ooz
    _, total, piece = struct.unpack_from('>III', b, 8)
    align = struct.unpack_from('>I', b, 24)[0]
    out, p = bytearray(), 40
    while len(out) < total:
        # each piece starts at the alignment after its own 8-byte head: packed size, kind
        size, kind = struct.unpack_from('>II', b, p); p += 8
        want = min(piece, total - len(out)); data = b[p:p + size]
        out += data[:want] if kind == 4 else ooz.decompress(data, want)
        p += size
        while (p + 8) % align: p += 1
    return bytes(out)
