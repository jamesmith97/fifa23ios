"""The game writes a text with its values filled in into 2,048 bytes and ends it one byte too far when it is longer, which closes the game (career news: LocalizationServiceImpl::LocImpl::LocalizeVString).
Thai takes three bytes a letter and three more for every place where a line may break, so long texts get fewer such places; what still does not fit has to be shortened in the translation."""
import re
LIMIT, VALUE, NUMBER = 2000, 70, 12   # room kept for each %s and %d
SMALL = set('\u0e31\u0e34\u0e35\u0e36\u0e37\u0e38\u0e39\u0e3a\u0e47\u0e48\u0e49\u0e4a\u0e4b\u0e4c\u0e4d\u0e4e')


def room(english):
    return LIMIT - sum(VALUE if f[-1:] == b's' else NUMBER for f in re.findall(rb'%[0-9$.]*[a-zA-Z]', english or b''))


def thin(text, every):
    """Break marks at least so many letters apart, and none beside a space."""
    out, n = [], 0; words = text.split('\u200b')
    for i, w in enumerate(words):
        out.append(w); parts = re.split('[ \r\n]', w)
        n = sum(c not in SMALL and not 0xf100 <= ord(c) < 0xf800 for c in parts[-1]) + (n if len(parts) == 1 else 0)
        if i + 1 < len(words) and n >= every and not words[i + 1].startswith((' ', '\r', '\n')): out.append('\u200b'); n = 0
    return ''.join(out)


def fit(text, english):
    """The text in as many bytes as there is room for, or None."""
    for every in (0, 8, 14, 20):
        t = (thin(text, every) if every else text).encode()
        if len(t) <= room(english): return t
