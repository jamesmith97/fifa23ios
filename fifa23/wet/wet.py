#!/usr/bin/env python3
"""Water on the players: changes the source of the shaders that draw them (wet.h says how it gets there).
All of them share the same last steps, so three places are found by what is computed there: the roughness, the reflection at right angles and, for cloth, the colour.
Usage: wet.py <dmsh_build.py>   puts add_water() into the shader build of a touchline23 checkout"""
import re, struct, sys

CLOTH, SKIN, HAIR = 'cloth', 'skin', 'hair'
WET_SHADERS = {'3908caf7983de18b': CLOTH, 'dc784caa4233a5f0': CLOTH, '7e550e053a379b1c': CLOTH, 'e9c071d628520bcc': CLOTH, '65529dcea9a07832': CLOTH, '0665c400f89b22b3': CLOTH,   # jersey, shorts, socks, each near and far
               '3685e3be63471266': CLOTH, 'fa799f7a7f932cc2': CLOTH,   # the clothes of people beside the pitch, boots
               '52d3e86e232111f4': SKIN, '5d25835fb82424e6': SKIN, 'ff97e5950a6ee7da': SKIN, 'ece4983b7c50b16b': SKIN, 'de14387b5e1c9582': SKIN,   # body, face, far boots (no colour to find there)
               'a7f5835c05a8c8cb': HAIR, 'd7bd1b40da774cfb': HAIR, '4264f357ee50d834': HAIR}
WET_MARK = b'WET1'
# k: how wet (0..1), uv: the place on the cloth, up: 1 on top of the shoulders, -1 below
WET_MSL = '''
static inline float wet_cloth(float k, float2 uv, float up) {
    if (!(k > 0.0)) return 0.0;
    float n = sin(uv.x * 23.0 + 3.0 * sin(uv.y * 17.0)) * sin(uv.y * 29.0 + 2.0 * sin(uv.x * 19.0));
    return saturate(k * 1.25 - 0.30 + 0.22 * up + 0.16 * n);
}
// Wet cloth is darker and its colour deeper: what a colour lacks goes first, while white stays a light grey
static inline float wet_dye(float c, float k) { return c * mix(1.0, mix(0.34, 0.54, saturate(c)), k); }
'''

def add_water(key, msl, c1):
    """-> the shader's source and constants; those of a shader that is not a player's come back as they are"""
    kind = WET_SHADERS.get(key)
    if not kind: return msl, c1
    def one(pattern):
        m = re.findall(pattern, msl)
        if len(m) != 1: raise ValueError(f'water: {key}: {len(m)} places for {pattern}')
        return m[0]
    def wrap(name, form):   # its one definition
        nonlocal msl
        msl, n = re.subn(rf'(\n    float {name} = )([^;]+);', lambda m: m[1] + form.replace('@', m[2]) + ';', msl)
        if n != 1: raise ValueError(f'water: {key}: {n} definitions of {name}')
    last = len(c1) // 16 - 1
    if last < 1 or len(c1) % 16 or any(c1[-16:]) or f'fp_c1)._m0[{last}]' in msl: raise ValueError(f'water: {key}: no room in its constants')
    rough, shine = one(r'= fma\((\w+), 32\.0, 1\.0\);'), one(r'float (\w+) = \w+ \* 0\.15999999\d*;')
    square = one(r'float \w+ = (\w+) \* 0\.15999999\d*;')
    wrap(rough, {CLOTH: '(@) * mix(1.0, 0.30, wet_k)', SKIN: '(@) * mix(1.0, 0.36, wet_k)', HAIR: '(@) * mix(1.0, 0.36, wet_k)'}[kind])
    wrap(shine, {CLOTH: 'mix((@), max((@), 0.045), wet_k)', SKIN: 'mix((@), max((@) * 1.5, 0.050), wet_k)', HAIR: 'mix((@), max((@) * 1.4, 0.055), wet_k)'}[kind])
    if kind == CLOTH:
        minus = dict(re.findall(r'float (\w+) = -([^;]+);', msl)); colours = []
        for m in re.finditer(rf'= fma\({square}, (\w+), (\w+)\);', msl):
            at = re.search(r'fp_c1\)\._m0\[(\d+)\]\.([xyzw])', minus.get(m[1], ''))
            if at and abs(struct.unpack_from('<f', c1, 16 * int(at[1]) + 4 * 'xyzw'.index(at[2]))[0] - .16) < 1e-6: colours.append(m[2])
        if len(set(colours)) != 3: raise ValueError(f'water: {key}: {len(set(colours))} colours')
        for c in colours: wrap(c, 'wet_dye(@, wet_k)')
    elif kind == HAIR:   # wet hair is darker: the step from the picture's colours to light
        msl, n = re.subn(r'(\* )(2\.2000000476837158203125);', r'\1(\2 * (1.0 + 0.50 * wet_k));', msl)
        if n != 3: raise ValueError(f'water: {key}: {n} colours')
    uv, up = one(r'float4 (\w+) \[\[user\(locn5\)\]\]'), one(r'float4 (\w+) \[\[user\(locn1\)\]\]')
    level = f'(*spvDescriptorSet0.fp_c1)._m0[{last}].x'
    start = f'    float wet_k = ' + (f'wet_cloth({level}, in.{uv}.xy, clamp(in.{up}.y, -1.0, 1.0))' if kind == CLOTH else level) + ';\n'
    if kind == CLOTH and '[[center_perspective]]' in msl: raise ValueError(f'water: {key}: inputs of another kind')
    msl, n = re.subn(r'(\{\n    main0_out out = \{\};\n)', lambda m: m[1] + start, msl)
    if n != 1: raise ValueError(f'water: {key}: {n} starts')
    i = msl.index('fragment main0_out main0('); return msl[:i] + WET_MSL.lstrip('\n') + '\n' + msl[i:], c1[:-4] + WET_MARK

if __name__ == '__main__':
    p = sys.argv[1]; s = open(p).read(); me = open(__file__).read()
    part = me[me.index('CLOTH, SKIN, HAIR'):me.index("if __name__")]
    def put(at, new):
        global s
        if s.count(at) != 1: sys.exit(f'{p}: {s.count(at)} places for water')
        s = s.replace(at, new)
    put('def finish(key, w, j, c1):\n', part + '\ndef finish(key, w, j, c1):\n')
    at = "    except ValueError as e: return 'bindless lowering failed', str(e), None\n    open(msl, 'w').write(src)\n    pad = []\n"
    put(at, at.replace("    open(msl, 'w')", "    src, c1 = add_water(key, src, c1)   # players in the rain (fifa23/wet)\n    open(msl, 'w')", 1))
    open(p, 'w').write(s)
