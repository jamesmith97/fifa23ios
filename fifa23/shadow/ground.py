#!/usr/bin/env python3
"""The shadow under a player, which makes them stand on the pitch instead of floating over it.
The game draws it flat from above (fs_bindless*, "blobshadows", 480x270 or less), blurs it (blur_h, blur_v) and darkens pitch and grass by it. In the app almost nothing was left of it:
 - the game asks the GPU for conservative rasterization there, so that legs thinner than a dot of that small picture still count; Metal has none, and most of them fell between the dots
 - its own values are low (0.3 under an overcast sky, 0.2 in rain; by floodlight only the lowest 50 cm of a player) and the blur takes more than half of them away
 - seen from a camera near the ground the ground under a player is only one or two rows of that small picture high, which the blur spreads over a dozen (build 63 still did, and hardly anything was seen)
So here: a player's shadow has at least a certain strength whatever the weather, is at least two rows high (higher parts of a player are drawn up to a row up, lower ones a row down), and the blurs
soften its edge but keep the strength inside it. By floodlight (more than one light) the four shadows
thrown over the grass only took away a part of the light too, which could not be seen; they now darken the rest of it as well.
Usage: ground.py <dmsh_build.py>   puts add_ground() into the shader build of a touchline23 checkout"""
import re, sys

GROUND_SHADERS = {'64879206e7d5ef1e': 'draw', 'a1feb9dd02bc6e19': 'draw',   # fs_bindless, fs_bindless_skinned
                  'abd1f369694e8a3b': 'blur_h', '82d8498474e2cb2f': 'blur_v',
                  'd8c012581ef53702': 'pitch', 'c4e6b2e72ef8cfb5': 'pitch', '70ac94ced0af35bf': 'grass'}   # hdr_pitch, hdr_pitchnoline, grass_draw
GROUND_LEAST, GROUND_FADE, GROUND_MOST, GROUND_FLOODLIGHT = 0.75, 0.002, 0.85, 0.6   # strength at the ground, less for each cm above it, upper limit; share of the floodlight shadows
GROUND_ROW = 2.0 / 270   # a row of the shadow's picture

def add_ground(key, msl):
    """-> the shader's source; that of a shader that has nothing to do with it comes back as it is"""
    kind = GROUND_SHADERS.get(key)
    if not kind: return msl
    def sub(pattern, new, at_least=1):   # the same in every copy of main0 there is
        nonlocal msl
        copies = len(re.findall(r'^(?:vertex|fragment) \w+ main0\w*\(', msl, re.M))
        msl, n = re.subn(pattern, new, msl)
        if n != copies or n < at_least: raise ValueError(f'ground: {key}: {n} places in {copies} copies for {pattern}')
    if kind == 'draw':
        z = re.findall(r'out\.(m_\d+)\.z = (\w+);\n', msl); y = re.findall(r'= precise::min\((\w+), 1\.0\);', msl)
        out = [m for m in set(re.findall(r'float (\w+) = precise::min\(\w+, 1\.0\);', msl))]
        if len(out) != 1 or not y: raise ValueError(f'ground: {key}: the strength')
        to = set(re.findall(rf'out\.(m_\d+)\.y = {out[0]};', msl)); up = {h for m, h in z if m in to}
        if len(to) != 1 or len(up) != 1: raise ValueError(f'ground: {key}: the height')
        h = up.pop()
        sub(rf'float {out[0]} = precise::min\((\w+), 1\.0\);', lambda m: f'float {out[0]} = as_type<int>((*spvDescriptorSet0.vp_c3)._m0[7].x) != 0 ? precise::min(precise::max({m[1]}, '
            f'{GROUND_LEAST} * (1.0 - {GROUND_FADE} * precise::max({h}, 0.0))), {GROUND_MOST}) : precise::min({m[1]}, 1.0);')
        sub(r'    out\.gl_Position\.w = (_\w+);', lambda m: f'{m[0]}\n    if (as_type<int>((*spvDescriptorSet0.vp_c3)._m0[7].x) != 0) '
            f'out.gl_Position.y += {GROUND_ROW} * {m[1]} * precise::clamp(({h} - 90.0) / 90.0, -1.0, 1.0);')
    elif kind in ('blur_h', 'blur_v'):
        sub(r'(float \w+ = )(fma\(\w+, \(\*spvDescriptorSet0\.fp_c1\)\._m0\[0\]\.y, 0\.5\));', r'\1precise::min(\2 + 0.35, 1.0);')
        tex = re.findall(r'spvDescriptorSet0\.(fp_t_\w+)\.sample\(spvDescriptorSet0\.(\w+), select\((\w+), ', msl)
        a = re.search(rf'float2 {tex[0][2]} = float2\((\w+), (\w+)\);', msl)
        u, v = (re.search(rf'float {n} = fma\(\w+, \w+, (\w+)\);', msl)[1] for n in a.groups())
        t, s = (f'spvDescriptorSet0.{n}' for n in tex[0][:2])
        x, y = (1, 0) if kind == 'blur_h' else (0, 1)
        at = lambda k: f'{t}.sample({s}, float2({u}, {v}) + float2({k * x}, {k * y}) * dm_dot).x'
        sub(r'    float (\w+) = (\w+ \* 0\.14285714\d+);', lambda m: f'    float2 dm_dot = 1.0 / float2({t}.get_width(), {t}.get_height());\n'
            f'    float {m[1]} = precise::max({m[2]}, precise::max(0.9 * {at(0)}, 0.6 * precise::max({at(-1)}, {at(1)})));')
    else:
        many, thrown = (r'(*spvDescriptorSet0.fp_c4)._m0[11].y', r'float (\w+) = -(\w+);\n    float (\w+) = fma\((\w+), \1, \4\);') if kind == 'pitch' else \
                       (r'(*spvDescriptorSet0.fp_c6)._m0[0].z', r'float (\w+) = -(\w+);\n    float (\w+) = fma\((\w+), \1, \(\*spvDescriptorSet0\.fp_c1\)\._m0\[1\]\.z\);')
        if not re.search(r'bool \w+ = 0 == as_type<int>\(' + re.escape(many) + r'\);', msl): raise ValueError(f'ground: {key}: the number of lights')
        s = {m[1] for m in re.findall(thrown, msl)}; e = set(re.findall(r'float \w+ = fma\((\w+), 0\.75, \w+\);', msl))
        if len(s) != 1 or len(e) != 1: raise ValueError(f'ground: {key}: {len(s)} thrown, {len(e)} under')
        s, e = s.pop(), e.pop()
        sub(rf'(float \w+ = )(fma\(\w+, \w+, {e}\));', rf'\g<1>1.0 - (1.0 - \2) * (as_type<int>({many}) != 0 ? 1.0 - {GROUND_FLOODLIGHT} * precise::clamp({s}, 0.0, 1.0) : 1.0);')
    return msl

if __name__ == '__main__':
    p = sys.argv[1]; s = open(p).read(); me = open(__file__).read()
    part = me[me.index('GROUND_SHADERS = '):me.index("if __name__")]
    def put(at, new):
        global s
        if s.count(at) != 1: sys.exit(f'{p}: {s.count(at)} places for the ground shadow')
        s = s.replace(at, new)
    put('def finish(key, w, j, c1):\n', part + '\ndef finish(key, w, j, c1):\n')
    at = "    src, c1 = add_water(key, src, c1)   # players in the rain (fifa23/wet)\n"
    put(at, at + "    src = add_ground(key, src)   # the shadow under players (fifa23/shadow/ground.py)\n")
    open(p, 'w').write(s)
