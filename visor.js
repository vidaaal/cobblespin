// Desenha as skins em WebGL2, sem biblioteca. Cada skin é uma lista de quadrados já na pose do jogo.
const Visor = (() => {
  const VS = `#version 300 es
in vec3 a; in vec3 b; in vec2 uv; uniform mat4 mv, pj; uniform float f, k; out vec3 v; out vec2 t;
void main(){ vec4 p = mv * vec4(mix(a, b, f) * k, 1.); v = p.xyz; t = uv; gl_Position = pj * p; }`;
  const FS = `#version 300 es
precision highp float; in vec3 v; in vec2 t; uniform sampler2D T, E; uniform float modo, tom; out vec4 o;
void main(){ vec4 c = texture(T, t);
  if (modo > .5) { o = vec4(c.rgb * tom, 1.) * c.a; return; }
  if (c.a < .1) discard;
  vec3 n = normalize(cross(dFdx(v), dFdy(v))); if (n.z < 0.) n = -n;
  float l = min(.5 + .42 * max(dot(n, normalize(vec3(-.45, .75, .5))), 0.) + .2 * max(dot(n, normalize(vec3(.7, .35, .6))), 0.), 1.04);
  vec4 e = texture(E, t); o = vec4(mix(c.rgb * l * tom, e.rgb, e.a), 1.); }`;
  const bytes = s => { const r = atob(s), u = new Uint8Array(r.length); for (let i = 0; i < r.length; i++) u[i] = r.charCodeAt(i); return u; };
  const mult = (a, b) => { const r = new Float32Array(16); for (let i = 0; i < 4; i++) for (let j = 0; j < 4; j++) { let s = 0; for (let q = 0; q < 4; q++) s += a[q * 4 + j] * b[i * 4 + q]; r[i * 4 + j] = s; } return r; };
  const move = (x, y, z) => new Float32Array([1,0,0,0, 0,1,0,0, 0,0,1,0, x,y,z,1]);
  const giraY = a => { const c = Math.cos(a), s = Math.sin(a); return new Float32Array([c,0,-s,0, 0,1,0,0, s,0,c,0, 0,0,0,1]); };
  const giraX = a => { const c = Math.cos(a), s = Math.sin(a); return new Float32Array([1,0,0,0, 0,c,s,0, 0,-s,c,0, 0,0,0,1]); };
  const escala = (x, y = x, z = x) => new Float32Array([x,0,0,0, 0,y,0,0, 0,0,z,0, 0,0,0,1]);
  const perspectiva = (alto, asp, n = .1, l = 60) => { const f = 1 / Math.tan(alto / 2); return new Float32Array([f/asp,0,0,0, 0,f,0,0, 0,0,(l+n)/(n-l),-1, 0,0,2*l*n/(n-l),0]); };

  function cria(tela) {
    const gl = tela.getContext('webgl2', { antialias: true, premultipliedAlpha: true }); if (!gl) return null;
    const P = gl.createProgram();
    for (const [t, s] of [[gl.VERTEX_SHADER, VS], [gl.FRAGMENT_SHADER, FS]]) { const x = gl.createShader(t); gl.shaderSource(x, s); gl.compileShader(x); gl.attachShader(P, x); }
    ['a', 'b', 'uv'].forEach((n, i) => gl.bindAttribLocation(P, i, n)); gl.linkProgram(P);
    if (!gl.getProgramParameter(P, gl.LINK_STATUS)) return null;
    gl.useProgram(P); const U = {}; for (const n of ['mv', 'pj', 'f', 'k', 'T', 'E', 'modo', 'tom']) U[n] = gl.getUniformLocation(P, n);
    gl.uniform1i(U.T, 0); gl.uniform1i(U.E, 1); gl.enable(gl.DEPTH_TEST); gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
    const textura = (img, liso) => { const t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, t);
      if (img) gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, img); else gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, 1, 1, 0, gl.RGBA, gl.UNSIGNED_BYTE, new Uint8Array(4));
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, liso ? gl.LINEAR_MIPMAP_LINEAR : gl.NEAREST); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, liso ? gl.LINEAR : gl.NEAREST);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE); if (liso) gl.generateMipmap(gl.TEXTURE_2D); return t; };
    const vazia = textura(null);
    const png = async s => textura(await createImageBitmap(new Blob([bytes(s)], { type: 'image/png' }), { premultiplyAlpha: 'none' }));
    const guarda = (tipo, dado) => { const b = gl.createBuffer(); gl.bindBuffer(tipo, b); gl.bufferData(tipo, dado, gl.STATIC_DRAW); return b; };
    const indices = n => { const i = new Uint16Array(n * 6); for (let q = 0; q < n; q++) i.set([q*4, q*4+1, q*4+2, q*4, q*4+2, q*4+3], q * 6); return i; };
    async function malha(m) {
      const [T, E, L] = await Promise.all([png(m.t), m.e ? png(m.e) : vazia, m.l ? png(m.l) : null]);
      gl.bindVertexArray(null);
      return { n: m.n, f: m.f, d: m.d, k: m.k, h: m.h, w: m.w, T, E, L, p: guarda(gl.ARRAY_BUFFER, bytes(m.p)), u: guarda(gl.ARRAY_BUFFER, bytes(m.u)), i: guarda(gl.ELEMENT_ARRAY_BUFFER, indices(m.n)) };
    }
    function solta(m) { for (const b of [m.p, m.u, m.i]) gl.deleteBuffer(b); for (const t of [m.T, m.E, m.L]) if (t && t !== vazia) gl.deleteTexture(t); }
    // plano deitado no chão, de -1 a 1
    const chao = (T) => ({ n: 1, f: 1, d: 1, k: 1, T, E: vazia, plano: true, p: guarda(gl.ARRAY_BUFFER, new Int16Array([-32767,0,-32767, 32767,0,-32767, 32767,0,32767, -32767,0,32767])), u: guarda(gl.ARRAY_BUFFER, new Uint16Array([0,0, 65535,0, 65535,65535, 0,65535])), i: guarda(gl.ELEMENT_ARRAY_BUFFER, indices(1)) });
    // faixa em volta do disco
    const aro = (T, lados = 72) => { const p = [], u = []; for (let i = 0; i < lados; i++) { const a = i / lados * 2 * Math.PI, b = (i + 1) / lados * 2 * Math.PI, q = 32767; p.push(Math.cos(a)*q,0,Math.sin(a)*q, Math.cos(b)*q,0,Math.sin(b)*q, Math.cos(b)*q,-q,Math.sin(b)*q, Math.cos(a)*q,-q,Math.sin(a)*q); u.push(0,0, 65535,0, 65535,65535, 0,65535); }
      return { n: lados, f: 1, d: 1, k: 1, T, E: vazia, plano: true, p: guarda(gl.ARRAY_BUFFER, new Int16Array(p)), u: guarda(gl.ARRAY_BUFFER, new Uint16Array(u)), i: guarda(gl.ELEMENT_ARRAY_BUFFER, indices(lados)) }; };
    let pj;
    function limpa(alto, teto = 2) {
      const r = Math.min(devicePixelRatio || 1, teto), w = Math.round(tela.clientWidth * r), h = Math.round(tela.clientHeight * r);
      if (tela.width !== w || tela.height !== h) { tela.width = w; tela.height = h; }
      gl.viewport(0, 0, w, h); gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT); pj = perspectiva(alto, w / Math.max(h, 1)); gl.uniformMatrix4fv(U.pj, false, pj);
    }
    function desenha(m, mv, tempo = 0, tom = 1) {
      // vai e volta entre os quadros, pra emenda não aparecer
      let i = 0, j = 0, f = 0; if (m.f > 1) { const c = 2 * (m.f - 1), x = (tempo / m.d * m.f) % c, q = Math.floor(x), v = y => y < m.f ? y : c - y; i = v(q); j = v((q + 1) % c); f = x - q; }
      const tam = m.n * 24; gl.bindBuffer(gl.ARRAY_BUFFER, m.p); gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 3, gl.SHORT, true, 6, i * tam); gl.enableVertexAttribArray(1); gl.vertexAttribPointer(1, 3, gl.SHORT, true, 6, j * tam);
      gl.bindBuffer(gl.ARRAY_BUFFER, m.u); gl.enableVertexAttribArray(2); gl.vertexAttribPointer(2, 2, gl.UNSIGNED_SHORT, true, 4, 0); gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, m.i);
      gl.uniformMatrix4fv(U.mv, false, mv); gl.uniform1f(U.f, f); gl.uniform1f(U.k, m.k); gl.uniform1f(U.tom, tom);
      const passa = (T, E, modo) => { gl.activeTexture(gl.TEXTURE1); gl.bindTexture(gl.TEXTURE_2D, E); gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, T); gl.uniform1f(U.modo, modo); gl.drawElements(gl.TRIANGLES, m.n * 6, gl.UNSIGNED_SHORT, 0); };
      if (m.plano) { gl.enable(gl.BLEND); gl.depthMask(!m.leve); passa(m.T, vazia, 1); gl.depthMask(true); gl.disable(gl.BLEND); return; }
      passa(m.T, m.E, 0);
      if (m.L) { gl.enable(gl.BLEND); gl.depthMask(false); gl.depthFunc(gl.LEQUAL); passa(m.L, vazia, 1); gl.depthMask(true); gl.depthFunc(gl.LESS); gl.disable(gl.BLEND); }
    }
    return { gl, malha, solta, textura, chao, aro, limpa, desenha };
  }
  return { cria, mult, move, giraX, giraY, escala };
})();
