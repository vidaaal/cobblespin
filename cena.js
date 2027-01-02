// Movimento do site: abertura, amanhecer, entradas ao rolar e categorias. Sem biblioteca.
{
const R = document.documentElement, $ = i => document.getElementById(i), todos = (q, d = document) => [...d.querySelectorAll(q)];
const anima = R.classList.contains('anima'), SUAVE = 'cubic-bezier(.16,1,.3,1)', CORTE = 'cubic-bezier(.76,0,.18,1)';
const entre = (a, b, x) => Math.max(0, Math.min(1, (x - a) / (b - a)));

/* ---------- nome gigante atrás da skin ---------- */
const N = $('nomao'), cena = document.querySelector('.cena'), regua = document.createElement('canvas').getContext('2d');
let nome = '';
function mede(e, n) {
  regua.font = '800 100px Figtree, system-ui, sans-serif';
  const larga = regua.measureText(n).width - n.length * 4.5 + 14;
  e.style.fontSize = Math.min(N.clientWidth * .87 / larga * 100, N.clientHeight * .86) + 'px';
}
function troca(n, cor) {
  cena.style.setProperty('--aura', cor); if (n === nome) return; nome = n;
  for (const v of todos('div', N)) { if (v.className === 'vai') { v.remove(); continue; } v.className = 'vai'; anima ? setTimeout(() => v.remove(), 900) : v.remove(); }
  const d = document.createElement('div'); d.className = 'vem'; d.dataset.n = n;
  [...n].forEach((l, i) => { const b = document.createElement('b'); b.textContent = l === ' ' ? '\u00a0' : l; b.style.setProperty('--i', i); d.append(b); });
  mede(d, n); N.append(d);
}
Palco.troca = troca; if (!Palco.espera && Palco.agora) troca(...Palco.agora);
const remede = () => todos('div', N).forEach(d => mede(d, d.dataset.n));
addEventListener('resize', remede); document.fonts.ready.then(remede);

/* ---------- rolagem: a noite vira dia e o palco desce ---------- */
const inicio = $('inicio'), mundo = $('mundo'), cabeca = document.querySelector('header'), raids = $('raids'), filme = $('filme'), fim = $('fim');
let pedido = 0;
const poe = (e, k, v) => e.style.setProperty(k, v.toFixed(4));
function rola() {
  pedido = 0; const alto = innerHeight, p = entre(0, inicio.offsetHeight - alto, scrollY), some = scrollY > inicio.offsetHeight;
  if (!some) {
    poe(cena, '--ato', 1 - entre(.16, .46, p)); poe(cena, '--sai', anima ? entre(0, .5, p) : 0); poe(cena, '--escuro', 1 - entre(.2, .68, p));
    poe(cena, '--zoom', anima ? 1.14 - .1 * entre(0, 1, p) : 1.04); poe(cena, '--mundo', entre(.52, .76, p));
  }
  mundo.classList.toggle('fora', p < .52); $('ato1').style.visibility = p > .47 ? 'hidden' : '';
  if (Palco.liga) { Palco.longe = anima ? entre(0, .5, p) * 2.4 : 0; Palco.liga(p < .47 && !some); }
  cabeca.classList.toggle('cheio', scrollY > inicio.offsetHeight - 80);
  pausaLugares();
  const f = fim.getBoundingClientRect(); if (anima && f.top < alto) poe(fim, '--fim', entre(alto, alto - f.height, f.top));
  const r = raids.getBoundingClientRect(); if (anima && r.top < alto && r.bottom > 0) poe(filme, '--abre', .72 + .28 * entre(alto, alto * .25, r.top));
}
addEventListener('scroll', () => { pedido ||= requestAnimationFrame(rola); }, { passive: true }); addEventListener('resize', rola);

/* ---------- lugares passam sozinhos até alguém escolher ---------- */
const L = $('lugares'); let emCima = false;
function pausaLugares() { const r = cena.getBoundingClientRect(); L.classList.toggle('para', emCima || document.hidden || mundo.classList.contains('fora') || r.bottom < innerHeight * .5); }
if (anima) {
  L.classList.add('auto');
  L.addEventListener('animationend', e => { if (e.animationName !== 'enche' || !L.classList.contains('auto')) return; const n = (+e.target.dataset.i + 1) % totalLugares, b = L.children[n]; lugar(n); L.scrollTo({ left: b.offsetLeft - L.offsetLeft - 20, behavior: 'smooth' }); });
  L.addEventListener('click', () => L.classList.remove('auto'));
  L.addEventListener('pointerenter', e => { if (e.pointerType === 'mouse') { emCima = true; pausaLugares(); } }); L.addEventListener('pointerleave', () => { emCima = false; pausaLugares(); });
  document.addEventListener('visibilitychange', pausaLugares);
}

/* ---------- câmera segue o mouse, devagar ---------- */
if (anima && matchMedia('(hover:hover) and (pointer:fine)').matches) {
  let mx = 0, my = 0, ax = 0, ay = 0, q = 0;
  const passo = () => { q = 0; mx += (ax - mx) * .06; my += (ay - my) * .06; poe(cena, '--mx', mx); poe(cena, '--my', my); Palco.lado = mx; Palco.alto = my; if (Math.abs(ax - mx) + Math.abs(ay - my) > .002) q = requestAnimationFrame(passo); };
  cena.addEventListener('pointermove', e => { ax = e.clientX / innerWidth * 2 - 1; ay = e.clientY / innerHeight * 2 - 1; q ||= requestAnimationFrame(passo); });
  // os cartões do VIP inclinam pro lado do mouse
  for (const c of todos('.tres article')) {
    c.addEventListener('pointermove', e => { const r = c.getBoundingClientRect(); poe(c, '--gx', (e.clientX - r.left) / r.width * 2 - 1); poe(c, '--gy', Math.min(1, (e.clientY - r.top) / r.height * 2 - 1)); c.style.setProperty('--g', 1); });
    c.addEventListener('pointerleave', () => ['--gx', '--gy', '--g'].forEach(k => c.style.removeProperty(k)));
  }
}
if (anima) $('pingos').innerHTML = Array.from({ length: innerWidth < 700 ? 9 : 20 }, (_, i) => `<i style="--x:${(i * 61.8) % 100}%;--t:${4 + i * 7 % 8}px;--d:${11 + i * 5 % 9}s;--w:${-(i * 3.7 % 18)}s;--v:${(i * 37 % 120) - 60}px;--c:${['#ffc76a', '#ffe2a8', '#8fb8ff'][i % 3]}"></i>`).join('');

/* ---------- cada parte entra quando aparece ---------- */
if (anima) {
  for (const h of todos('.topo h2')) { const w = h.textContent.split(' '); h.textContent = ''; w.forEach((x, i) => { const a = document.createElement('span'), b = document.createElement('span'); a.className = 'pal'; b.textContent = x; b.style.setProperty('--i', i); a.append(b); h.append(a, i < w.length - 1 ? ' ' : ''); }); h.classList.add('tit'); }
  const conta = e => { const t = e.textContent, m = t.match(/[\d.]+/); if (!m) return; const fim = +m[0].replace(/\./g, ''), t0 = performance.now(); const f = a => { const q = Math.min(1, (a - t0) / 1300), v = Math.round(fim * (1 - (1 - q) ** 4)); e.textContent = q < 1 ? t.replace(m[0], v.toLocaleString('pt-BR')) : t; if (q < 1) requestAnimationFrame(f); }; requestAnimationFrame(f); };
  const olho = new IntersectionObserver(l => { for (const { target: t, isIntersecting: s } of l) if (s) { olho.unobserve(t); t.classList.add('on'); if (t.parentNode.id === 'rank') todos('.um em, summary em', t.parentNode).filter(e => t.contains(e)).forEach(conta); if (t.classList.contains('r')) t.addEventListener('animationend', e => { if (e.target === t && !e.pseudoElement) setTimeout(() => t.classList.remove('r', 'on'), 900); }); } }, { rootMargin: '0px 0px -9% 0px' });
  const marca = (q, n) => todos(q).forEach((e, i) => { if (n) e.style.setProperty('--i', i % n); e.classList.add('r'); olho.observe(e); });
  todos('.tit').forEach(h => olho.observe(h));
  marca('.topo p'); marca('#novas h3'); marca('#novas .grade button'); marca('.lista details', 1); marca('.tres article', 3); marca('.liga li', 7); marca('.rank>*', 1); marca('.patch details', 1); marca('.passos li', 4);
} else todos('.liga li').forEach((e, i) => e.style.setProperty('--i', i));

/* ---------- categorias abrem e fecham com movimento ---------- */
todos('details[name]').forEach(d => { d.dataset.grupo = d.getAttribute('name'); d.removeAttribute('name'); });
const andando = new WeakMap();
function dobra(d, abre) {
  const indo = andando.get(d); if (indo ? indo.abre === abre : d.open === abre) return;
  const de = d.offsetHeight; indo?.a.cancel(); d.classList.toggle('fechando', !abre);
  if (!anima) { d.open = abre; return; }
  d.open = true; const borda = d.offsetHeight - d.clientHeight, ate = abre ? d.offsetHeight : d.querySelector('summary').offsetHeight + borda;
  const a = d.animate({ height: [de + 'px', ate + 'px'] }, { duration: abre ? 620 : 420, easing: abre ? SUAVE : CORTE }); andando.set(d, { a, abre });
  if (abre) todos('dl>div, ol>li, ul>li, h4, :scope>p, .patch img, h3', d).forEach((e, i) => e.animate([{ opacity: 0, transform: 'translateY(18px)' }, { opacity: 1, transform: 'none' }], { duration: 600, delay: 60 + Math.min(i, 12) * 38, fill: 'backwards', easing: SUAVE }));
  a.onfinish = () => { andando.delete(d); d.open = abre; d.classList.remove('fechando'); };
}
let foto = 'raids', vezFoto = 0;
function mostraFoto(f) {
  if (!f || f === foto) return; foto = f; const v = ++vezFoto, J = $('janela'), i = new Image(960, 720); i.alt = ''; i.src = `img/f-${f}.webp`;
  i.decode().catch(() => {}).then(() => { if (v !== vezFoto) return; J.append(i); const limpa = () => { while (J.firstChild !== i && J.contains(i)) J.firstChild.remove(); }; if (!anima) return limpa(); i.animate([{ clipPath: 'inset(100% 0 0 0)', transform: 'scale(1.25)' }, { clipPath: 'inset(0)', transform: 'none' }], { duration: 900, easing: CORTE }).onfinish = limpa; });
}
document.addEventListener('click', e => {
  const s = e.target.closest('summary'); if (!s) return; e.preventDefault();
  const d = s.parentNode, abre = andando.has(d) ? !andando.get(d).abre : !d.open, G = d.getAttribute('name') || d.dataset.grupo;
  // no PC os três VIPs abrem juntos, pra comparar
  if (d.closest('#tres') && innerWidth > 960) return todos('#tres details').forEach(x => dobra(x, abre));
  if (abre && G) todos(`details[data-grupo="${G}"]`).forEach(x => { if (x !== d) dobra(x, false); });
  dobra(d, abre); if (abre) mostraFoto(d.dataset.foto);
});

/* ---------- abas: o traço desliza e as skins entram em fila ---------- */
let antes = null, carta = null;
document.addEventListener('click', e => {
  const b = e.target.closest('#abas button'), c = e.target.closest('.grade button'); antes = b && $('abas').querySelector('[aria-pressed=true]').getBoundingClientRect(); carta = c && c.getBoundingClientRect();
}, true);
document.addEventListener('click', e => {
  const novas = e.composedPath().find(x => ['antigas', 'velhas', 'mais', 'abas', 'subs'].includes(x.id))?.id;
  if (novas === 'antigas') todos('details[name]').forEach(d => { d.dataset.grupo = d.getAttribute('name'); d.removeAttribute('name'); });
  if (!anima) return;
  const fila = (l, de) => l.forEach((x, i) => x.animate([{ opacity: 0, transform: de }, { opacity: 1, transform: 'none' }], { duration: 700, delay: Math.min(i, 14) * 42, fill: 'backwards', easing: SUAVE }));
  if (novas === 'antigas') fila(todos('#patch details').slice(5), 'translateY(30px)');
  if (['velhas', 'abas', 'subs'].includes(novas)) fila(todos('#grade button'), 'translateY(46px) scale(.86)');
  if (novas === 'velhas' || novas === 'abas') fila(todos('#subs button'), 'translateX(24px)');
  if (novas === 'mais') fila(todos('#grade button').slice(innerWidth < 600 ? 6 : innerWidth < 961 ? 8 : 10), 'translateY(46px) scale(.86)');
  if (antes && novas === 'abas') { const b = $('abas').querySelector('[aria-pressed=true]'), r = b.getBoundingClientRect(); b.animate([{ transform: `translateX(${antes.left - r.left}px) scaleX(${antes.width / r.width})` }, { transform: 'none' }], { duration: 600, easing: SUAVE, pseudoElement: '::after' }); }
  if (carta && $('ver').open) { const r = $('ver').getBoundingClientRect(); $('ver').animate([{ opacity: 0, transform: `translate(${carta.left + carta.width / 2 - r.left - r.width / 2}px,${carta.top + carta.height / 2 - r.top - r.height / 2}px) scale(${carta.width / r.width})` }, { opacity: 1, offset: .35 }, { opacity: 1, transform: 'none' }], { duration: 650, easing: SUAVE }); }
});

{ const C = $('creditos'); $('ver-creditos').onclick = () => C.showModal(); C.querySelector('button').onclick = () => C.close(); C.onclick = e => { if (e.target === C) C.close(); }; }

/* ---------- abertura da primeira visita ---------- */
if (R.classList.contains('abrindo')) {
  try { sessionStorage.abriu = 1; } catch {}
  const A = document.createElement('div'); A.className = 'abre'; A.setAttribute('aria-hidden', 'true');
  A.innerHTML = '<i></i><i></i><img src="img/logo.webp" alt=""><span></span>'; document.body.append(A); R.classList.add('cortina');
  const [b1, b2, g, linha] = A.children, t0 = performance.now(); let fase = 0;
  g.animate([{ clipPath: 'inset(0 100% 0 0)', transform: 'scale(1.16)', filter: 'brightness(2.2)' }, { clipPath: 'inset(-10% -5% -10% 0)', transform: 'scale(1)', filter: 'brightness(1)' }], { duration: 1100, easing: CORTE, fill: 'both' });
  const fim = () => { if (fase === 2) return; fase = 2; A.remove(); R.classList.remove('abrindo', 'cortina'); R.classList.add('aberto'); nome = ''; N.textContent = ''; if (Palco.agora) troca(...Palco.agora); setTimeout(() => R.classList.remove('aberto'), 1500); ['wheel', 'keydown', 'touchmove'].forEach(x => removeEventListener(x, pula)); };
  const abre = () => {
    if (fase) return; fase = 1; clearInterval(olha); Palco.solta(); linha.remove();
    const a = g.getBoundingClientRect(), d = $('logo').getBoundingClientRect(), op = { duration: 1250, easing: CORTE, fill: 'forwards' };
    // as barras abrem até o corte de cinema, seguram, e somem
    const faixa = [{ height: '50.2%', easing: CORTE }, { height: '12%', offset: .55 }, { height: '12%', offset: .68, easing: CORTE }, { height: '0%' }];
    b1.animate(faixa, { duration: 2300, fill: 'forwards' }); b2.animate(faixa, { duration: 2300, fill: 'forwards' });
    g.animate({ transform: ['none', `translate(${d.left + d.width / 2 - a.left - a.width / 2}px,${d.top + d.height / 2 - a.top - a.height / 2}px) scale(${d.width / a.width})`] }, { ...op, delay: 850 });
    cena.animate({ transform: ['scale(1.12)', 'none'] }, { duration: 2300, easing: SUAVE });
    setTimeout(fim, 2200);
  };
  const pula = () => { if (!fase) Palco.solta(); fim(); };
  const olha = setInterval(() => { const n = Palco.prontos(), t = performance.now() - t0; linha.style.setProperty('--q', Math.max(.08, n / 5)); if (fase === 2) clearInterval(olha); else if ((t > 1500 && n >= 4) || t > 4200) abre(); }, 100);
  A.onclick = pula; ['wheel', 'keydown', 'touchmove'].forEach(x => addEventListener(x, pula, { passive: true }));
}
rola();
}
