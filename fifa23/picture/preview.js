// The same shader text run in a browser (WebGL2), to look at a picture without a phone: node preview.js <picture.png> <out dir> [glow]
const fs = require('fs'), path = require('path'), { chromium } = require('playwright');
const text = f => fs.readFileSync(path.join(__dirname, f), 'utf8').split('\n').filter(l => l.startsWith('"')).map(l => JSON.parse(l.slice(0, l.lastIndexOf('"') + 1))).join('');
const glsl = (src, name) => {
    let i = src.indexOf('fragment half4 ' + name + '('), body = src.slice(src.indexOf('{\n', i) + 2); body = body.slice(0, body.indexOf('\n}\n') + 1);
    body = body.replace(/(\d)h\b/g, '$1').replace(/half([234])/g, 'vec$1').replace(/float([234])/g, 'vec$1').replace(/\bhalf\(/g, 'float(').replace(/\bhalf\b/g, 'float')
        .replace(/\b([tg])\.sample\(s, /g, 'texture($1, ').replace(/in\.uv/g, 'uv_').replace(/c\.([a-z0-9]+)/g, 'c_$1').replace(/return ([^;]+);/g, '{ out_ = $1; return; }').replace(/saturate\(/g, 'sat(');
    const fix = s => s.replace(/: (-?\d)(?=[,;)])/g, ': $1.0');
    return '#version 300 es\nprecision highp float; in vec2 uv_; out vec4 out_; uniform sampler2D t, g; uniform vec4 c_rect, c_edge; uniform vec2 c_d; uniform float c_bright, c_contrast, c_colour, c_warm, c_sharp, c_dx, c_dy, c_on, c_glow;\n'
        + 'float sat(float x) { return clamp(x, 0.0, 1.0); } vec3 sat(vec3 x) { return clamp(x, 0.0, 1.0); }\nvoid main() {\n' + fix(body) + '}\n';
};
(async () => {
    const [, , pic, out, glow = '0.35'] = process.argv, X = text('pes_extra_msl.h'), P = text('pes_picture.h');
    const sh = { edges: glsl(X, 'edges'), bright: glsl(X, 'bright'), blur: glsl(X, 'blur') };
    const b = await chromium.launch(), pg = await b.newPage(); pg.on('console', m => console.log(m.text()));
    const r = await pg.evaluate(async ({ src, sh, glow }) => {
        const im = new Image(); im.src = src; await im.decode(); const W = im.width, H = im.height, cv = document.createElement('canvas'), G = cv.getContext('webgl2', { preserveDrawingBuffer: true }); cv.width = W; cv.height = H;
        const mk = (k, s) => { const o = G.createShader(k); G.shaderSource(o, s); G.compileShader(o); if (!G.getShaderParameter(o, G.COMPILE_STATUS)) throw new Error(G.getShaderInfoLog(o) + s); return o; };
        const vs = '#version 300 es\nout vec2 uv_; void main() { vec2 u = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2); uv_ = u; gl_Position = vec4(u * 2.0 - 1.0, 0, 1); }';
        const prog = f => { const p = G.createProgram(); G.attachShader(p, mk(G.VERTEX_SHADER, vs)); G.attachShader(p, mk(G.FRAGMENT_SHADER, f)); G.linkProgram(p); return p; };
        const tex = (w, h, d) => { const t = G.createTexture(); G.bindTexture(G.TEXTURE_2D, t); d ? G.texImage2D(G.TEXTURE_2D, 0, G.RGBA, G.RGBA, G.UNSIGNED_BYTE, d) : G.texImage2D(G.TEXTURE_2D, 0, G.RGBA8, w, h, 0, G.RGBA, G.UNSIGNED_BYTE, null);
            for (const k of [G.TEXTURE_MIN_FILTER, G.TEXTURE_MAG_FILTER]) G.texParameteri(G.TEXTURE_2D, k, G.LINEAR); for (const k of [G.TEXTURE_WRAP_S, G.TEXTURE_WRAP_T]) G.texParameteri(G.TEXTURE_2D, k, G.CLAMP_TO_EDGE); return { t, w, h }; };
        const run = (p, from, to, d, extra) => { const f = G.createFramebuffer(); G.bindFramebuffer(G.FRAMEBUFFER, f); G.framebufferTexture2D(G.FRAMEBUFFER, G.COLOR_ATTACHMENT0, G.TEXTURE_2D, to.t, 0); G.viewport(0, 0, to.w, to.h); G.useProgram(p);
            G.activeTexture(G.TEXTURE0); G.bindTexture(G.TEXTURE_2D, from.t); G.uniform1i(G.getUniformLocation(p, 't'), 0); G.uniform4f(G.getUniformLocation(p, 'c_rect'), 0, 0, 1, 1); G.uniform2f(G.getUniformLocation(p, 'c_d'), ...d);
            if (extra) { G.activeTexture(G.TEXTURE1); G.bindTexture(G.TEXTURE_2D, extra.t); G.uniform1i(G.getUniformLocation(p, 'g'), 1); } G.drawArrays(G.TRIANGLES, 0, 3); };
        const shot = t => { const px = new Uint8Array(W * H * 4), c = document.createElement('canvas'); c.width = W; c.height = H; G.readPixels(0, 0, W, H, G.RGBA, G.UNSIGNED_BYTE, px); for (let i = 3; i < px.length; i += 4) px[i] = 255; c.getContext('2d').putImageData(new ImageData(new Uint8ClampedArray(px), W, H), 0, 0); return c.toDataURL('image/png').split(',')[1]; };
        const raw = tex(W, H, im), A = tex(W, H), Q = tex(W >> 2, H >> 2), E = tex(W >> 3, H >> 3), F = tex(W >> 3, H >> 3), O = tex(W, H);
        run(prog(sh.edges), raw, A, [1 / W, 1 / H]); const edges = shot();
        run(prog(sh.bright), raw, Q, [1 / W, 1 / H]); const blur = prog(sh.blur); run(blur, Q, E, [3 / Q.w, 0]); run(blur, E, F, [0, 1.5 / E.h]); run(blur, F, E, [3.5 / E.w, 0]); run(blur, E, F, [0, 3.5 / E.h]);
        run(prog('#version 300 es\nprecision highp float; in vec2 uv_; out vec4 o; uniform sampler2D t, g; void main() { vec3 x = texture(t, uv_).rgb; o = vec4(x + texture(g, uv_).rgb * ' + glow + ' * (1.0 - x), 1); }'), A, O, [0, 0], F);
        return { edges, glow: shot() };
    }, { src: 'data:image/png;base64,' + fs.readFileSync(pic, 'base64'), sh, glow: (+glow).toFixed(3) });
    for (const k in r) fs.writeFileSync(path.join(out, k + '.png'), Buffer.from(r[k], 'base64')); await b.close();
})();
