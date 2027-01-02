{
const $ = i => document.getElementById(i), C = CATALOGO, { mult, move, giraX, giraY, escala } = Visor;
const seguro = s => String(s).replace(/[&<>"']/g, c => `&#${c.charCodeAt(0)};`);
const calmo = matchMedia('(prefers-reduced-motion: reduce)').matches;
const RAR = { 'Comum': ['#b8c0cc', 45], 'Rara': ['#5aa8ff', 28], 'Épica': ['#b070ff', 16], 'Lendária': ['#ffc94a', 8], 'Mítica': ['#ff6a8a', 2.5], 'Soberana': ['#6af0d8', .5], 'Bônus': ['#97e23c', 0] };
const cor = r => RAR[r][0], numero = n => n.toLocaleString('pt-BR');
const baixados = {}, dados = g => baixados[g] ??= fetch(`dados/${g}.json`).then(r => { if (!r.ok) throw Error(r.status); return r.json(); }).catch(e => { delete baixados[g]; throw e; });
// cada grupo tem uma folha com 6 retratos por linha
const retrato = (g, i) => { const l = Math.ceil(C[g].s.length / 6); return `<span class="sprite" style="background-image:url(skins/${g}.webp);background-size:600% auto;background-position:${i % 6 * 20}% ${l > 1 ? Math.floor(i / 6) / (l - 1) * 100 : 0}%"></span>`; };

/* ponte entre o palco e cena.js: mira da câmera, abertura e quem está na frente */
const Palco = { lado: 0, alto: 0, longe: 0, espera: document.documentElement.classList.contains('abrindo'), troca: null, prontos: () => 0, solta: null, liga: null };

/* ---------- palco da abertura: todas as skins numa fila sem fim ---------- */
{
  // as da frente têm animação própria; as outras vêm atrás, coleção por coleção
  const P = [['jjk_gojo', 'jjk'], ['yk_shogun', 'yokai'], ['mc_garchomp', 'mecha'], ['pc_soberba', 'pecados'], ['star_platinum', 'p3'], ['jjk_sukuna', 'jjk'], ['yk_kitsune', 'yokai'], ['cs_ow_01', 'overworld'], ['cs_as_03', 'astralis'], ['neon_motoboy', 'neon'], ['cs_wi_02', 'whatif'], ['cs_as_02', 'astralis'], ['doces_rosquinha', 'doces'], ['cs_ow_03', 'overworld']];
  const VIVAS = new Set(P.map(x => x[0]));
  for (const g of ['jjk', 'yokai', 'mecha', 'pecados', 'brickmon', 'neon', 'p3', 'selva', 'astralis', 'op', 'circo', 'project', 'p5', 'doces', 'kny', 'joaillerie', 'relogio', 'p1', 'whatif', 'naruto', 'faroeste', 'p4', 'volta', 'db', 'overworld', 'torneio', 'p7', 'shrek', 'mares', 'sw', 'veu', 'p6', 'reino', 'boss', 'segredo']) for (const s of C[g].s) if (!VIVAS.has(s[0])) P.push([s[0], g]);
  const N = P.length, passo = Math.PI / 4, tela = $('palco'), V = Visor.cria(tela), modelos = new Map();
  let alvo = Palco.espera ? 4 : 0, onde = alvo, puxa = null, visto = true, mexeu = performance.now(), sombra, disco, aro, quadro = 0, antes = 0, escrita;
  const item = i => P[((i % N) + N) % N];
  function placa() {
    const i = Math.round(onde); if (i === escrita || (escrita !== undefined && Math.abs(alvo - onde) > 1.2)) return; escrita = i;
    const [id, g] = item(i), s = C[g].s.find(x => x[0] === id); Palco.agora = [s[1], C[g].c]; Palco.troca?.(s[1], C[g].c);
    $('placa').innerHTML = `<strong>${seguro(s[1])}</strong><span>${seguro(s[2])}, ${seguro(C[g].n)}</span>`; $('qual').textContent = `${((i % N) + N) % N + 1} de ${N} `;
  }
  const anda = n => { alvo = Math.round(alvo) + n; mexeu = performance.now(); pede(); };
  $('palco-vai').onclick = () => anda(1); $('palco-volta').onclick = () => anda(-1); placa();
  Palco.prontos = () => [0, 1, 2, 3, 4].filter(i => modelos.get(i)?.pronto).length;
  Palco.solta = () => { Palco.espera = false; alvo = 0; mexeu = performance.now() + 2200; pede(); };
  Palco.liga = sim => { if (visto !== sim) { visto = sim; mexeu = performance.now(); pede(); } };
  function pede() { if (!quadro && V && disco) quadro = requestAnimationFrame(pinta); }
  // só ficam na memória as skins perto da frente; as de trás são trocadas onde ninguém vê
  function busca() {
    const c = Math.round(onde), rumo = Math.sign(alvo - onde) || 1;
    for (const [i, m] of modelos) if (Math.abs(i - c) > 6) { modelos.delete(i); if (m.pronto) V.solta(m.pronto); m.fora = true; }
    for (const k of [0, rumo, -rumo, 2 * rumo, -2 * rumo, 3 * rumo, -3 * rumo, 4 * rumo, -4 * rumo]) {
      const i = c + k; if (modelos.has(i)) continue;
      const m = { nasceu: 0 }, [id, g] = item(i); modelos.set(i, m);
      (VIVAS.has(id) ? dados('palco-' + id) : dados(g).then(d => d[id])).then(d => m.fora ? null : V.malha(d)).then(x => { if (!x) return; if (m.fora) return V.solta(x); m.pronto = x; m.nasceu = performance.now(); pede(); })
        .catch(() => setTimeout(() => { if (modelos.get(i) === m) modelos.delete(i); }, 4000));
    }
  }
  function pinta(agora) {
    quadro = 0; if (!visto) return;
    const dt = Math.min(50, agora - antes); antes = agora;
    if (!calmo && !puxa && !Palco.espera && agora - mexeu > 4600 && document.visibilityState === 'visible') anda(1);
    onde += (alvo - onde) * (calmo ? 1 : 1 - Math.exp(-dt / (puxa ? 45 : 190))); if (Math.abs(alvo - onde) < .0005) onde = alvo;
    placa(); busca();
    V.limpa(.62, 1.6); const cam = mult(move(0, -.98 + Palco.alto * .3, -8.9 - Palco.longe), mult(giraX(.25 + Palco.alto * .06), giraY(Palco.lado * .14))), t = calmo ? 0 : agora / 1000; let nascendo = false;
    V.desenha(aro, mult(cam, mult(move(0, -.01, 0), escala(2.72, .3, 2.72))));
    V.desenha(disco, mult(cam, mult(giraY(-onde * passo), escala(2.72))));
    const L = [];
    for (const [i, { pronto: m, nasceu }] of modelos) {
      const longe = i - onde; if (!m || Math.abs(longe) > 4) continue;
      const a = longe * passo, z = Math.cos(a), p = Math.max(0, z) ** 6, idade = Math.min(1, (agora - nasceu) / 260); if (idade < 1) nascendo = true;
      const s = (1.05 + p * 1.5) / Math.max(m.h, m.w * .8) * Math.min(1, (4 - Math.abs(longe)) * 2.5) * (calmo ? 1 : .6 + .4 * idade), r = 2.12 - p * .72;
      if (s > 0) L.push({ m, a, z, p, s, x: Math.sin(a) * r, y: Math.cos(a) * r });
    }
    L.sort((x, y) => x.z - y.z);
    for (const o of L) V.desenha(sombra, mult(cam, mult(move(o.x, .012, o.y), escala(o.m.w * o.s * .62))));
    for (const o of L) V.desenha(o.m, mult(cam, mult(mult(move(o.x, .02, o.y), giraY(o.a * (1 - o.p) + o.p * (-.42 + Math.sin(t * .5) * .3))), escala(o.s))), t, .62 + .38 * Math.min(1, (o.z + 1) / 1.6));
    if (L.length) $('reserva').style.display = 'none';
    if (!calmo || nascendo || puxa || alvo !== onde) pede();
  }
  if (V) {
    const pincel = (w, h, f) => { const c = document.createElement('canvas'); c.width = w; c.height = h; f(c.getContext('2d')); return c; };
    Promise.resolve(pincel(512, 512, x => { x.fillStyle = '#16181d'; x.beginPath(); x.arc(256, 256, 255, 0, 7); x.fill(); x.lineWidth = 2; for (const [r, c] of [[250, '#e6bf6a'], [176, '#ffffff14'], [96, '#ffffff14']]) { x.strokeStyle = c; x.beginPath(); x.arc(256, 256, r, 0, 7); x.stroke(); } })).then(d => {
      sombra = V.chao(V.textura(pincel(64, 64, x => { const g = x.createRadialGradient(32, 32, 4, 32, 32, 32); g.addColorStop(0, '#0009'); g.addColorStop(1, '#0000'); x.fillStyle = g; x.fillRect(0, 0, 64, 64); }), true)); sombra.leve = true;
      aro = V.aro(V.textura(pincel(4, 16, x => { x.fillStyle = '#0a0b0d'; x.fillRect(0, 0, 4, 16); x.fillStyle = '#8d7646'; x.fillRect(0, 0, 4, 2); })));
      disco = V.chao(V.textura(d, true)); mexeu = performance.now(); pede();
    }).catch(() => {});
    // arrastar segue o dedo; um puxão rápido passa várias de uma vez; toque de lado anda uma
    tela.onpointerdown = e => { puxa = { x: e.clientX, a: alvo, vx: 0, ux: e.clientX, ut: e.timeStamp }; tela.setPointerCapture(e.pointerId); pede(); };
    tela.onpointermove = e => { if (!puxa) return; const q = 5 / tela.clientWidth, dt = e.timeStamp - puxa.ut; if (dt > 0) { puxa.vx = .6 * puxa.vx + .4 * (e.clientX - puxa.ux) / dt; puxa.ux = e.clientX; puxa.ut = e.timeStamp; } alvo = puxa.a - (e.clientX - puxa.x) * q; mexeu = performance.now(); pede(); };
    tela.onpointerup = tela.onpointercancel = e => {
      if (!puxa) return; const p = puxa; puxa = null; const andou = e.clientX - p.x, solto = e.timeStamp - p.ut < 80 ? p.vx : 0;
      if (e.type === 'pointerup' && Math.abs(andou) < 6) { const x = (e.clientX - tela.getBoundingClientRect().left) / tela.clientWidth; anda(x < .36 ? -1 : x > .64 ? 1 : 0); }
      else anda(-Math.max(-8, Math.min(8, Math.round(solto * 5 / tela.clientWidth * 320))));
    };
    const mede = new ResizeObserver(pede); mede.observe(tela);
  }
}

/* ---------- catálogo e visor 3D ---------- */
{
  const sala = g => `Sai do gacha ${C[g].n}, na Casa dos Gachas. Repetida vira ponto, e a cada 8 chaves uma skin nova é garantida.`;
  const NOVAS = ['jjk', 'yokai', 'mecha', 'pecados'];
  const ESPECIAIS = ["kid", "ace", "luffy_gear5", "might_guy", "madara", "tenshinhan", "gohan", "broly", "rui", "akaza", "yoriichi", "capitao_gancho", "lobo_mau", "morte", "stormtrooper", "grievous", "maul"]; // as que só saem no desafio
  const ABAS = [
    ['Altar Dimensional', ['overworld', 'whatif', 'astralis', 'brickmon', 'joaillerie', 'project'], g => ['overworld', 'whatif', 'brickmon'].includes(g) ? 'Coleção sempre aberta no altar do spawn. A Chave Dimensional vem de missões e capturas.' : 'Coleção que abre em rodízio, 14 dias por vez. A Chave Dourada vem de raids, colossos e da Mansão.'],
    ['Alameda das Lendas', ['neon', 'circo', 'doces', 'selva', 'relogio', 'faroeste'], g => `Tema inventado pro servidor, com casa própria na Alameda. ${sala(g)}`],
    ['JoJo', ['p3', 'p1', 'p4', 'p5', 'p6', 'p7', 'boss', 'segredo'], g => g === 'boss' ? 'Não sai de gacha: só vencendo o boss da vez.' : g === 'segredo' ? 'Skin secreta, pra quem junta as 10 flechas escondidas pelo mapa.' : sala(g)],
    ['Originais', ['volta', 'torneio', 'veu', 'mares', 'reino'], g => `Personagens criados pro CobbleSpin. ${sala(g)}`],
    ['Animes e filmes', ['op', 'naruto', 'db', 'kny', 'shrek', 'sw'], (g, s) => s && ESPECIAIS.includes(s[0]) ? `Especial: não sai de gacha. ${s[3] === 'Lendária' ? 'São 100 vitórias e uma raid' : s[3] === 'Épica' ? 'São 50 vitórias' : 'São 25 vitórias'} com o próprio pokémon.` : sala(g)]];
  const ganha = (g, s) => NOVAS.includes(g) ? `Sai do gacha ${C[g].n}, em /gachas. Repetida vira ponto, e a cada 8 chaves uma skin nova é garantida.` : ABAS.find(a => a[1].includes(g))[2](g, s);
  let aba = 0, g = 'overworld', aberto = 0, todas = false;
  function mostra() {
    $('abas').innerHTML = ABAS.map(([n], i) => `<button data-i="${i}" aria-pressed="${i === aba}">${n}</button>`).join('');
    $('subs').innerHTML = ABAS[aba][1].map(x => `<button class="chip" data-g="${x}" style="--cor:${C[x].c}" aria-pressed="${x === g}">${seguro(C[x].n)}</button>`).join('');
    $('como').textContent = ABAS[aba][2](g);
    const cabem = innerWidth < 600 ? 6 : innerWidth < 961 ? 8 : 10;
    $('grade').innerHTML = C[g].s.slice(0, todas ? 999 : cabem).map((s, i) => `<button data-n="${i}" style="--cor:${C[g].c};--i:${i % 10}">${retrato(g, i)}<strong>${seguro(s[1])}</strong><small>${s[3]}</small></button>`).join('');
    $('mais').hidden = todas || C[g].s.length <= cabem; $('mais').textContent = `Ver as ${C[g].s.length} de ${C[g].n}`;
  }
  $('abas').onclick = e => { const b = e.target.closest('button'); if (!b) return; aba = +b.dataset.i; g = ABAS[aba][1][0]; todas = false; mostra(); $('abas').children[aba].focus({ preventScroll: true }); };
  $('subs').onclick = e => { const b = e.target.closest('button'); if (!b) return; g = b.dataset.g; todas = false; mostra(); $('subs').querySelector(`[data-g=${g}]`).focus({ preventScroll: true }); };
  $('grade').onclick = e => { const b = e.target.closest('button'); if (b) { g = $('subs').querySelector('[aria-pressed=true]').dataset.g; D.showModal(); abre(+b.dataset.n); } };
  $('novas').innerHTML = NOVAS.map(x => `<h3 style="--cor:${C[x].c}"><span>${seguro(C[x].n)}</span></h3><div class="grade">${C[x].s.map((s, i) => `<button data-g="${x}" data-n="${i}" style="--cor:${C[x].c};--i:${i % 5}">${retrato(x, i)}<strong>${seguro(s[1])}</strong><small>${seguro(s[2])}</small></button>`).join('')}</div>`).join('');
  $('novas').onclick = e => { const b = e.target.closest('button'); if (b) { g = b.dataset.g; D.showModal(); abre(+b.dataset.n); } };
  $('velhas').textContent = `Ver as outras ${Object.entries(C).reduce((t, [k, v]) => t + (NOVAS.includes(k) ? 0 : v.s.length), 0)} skins`;
  $('velhas').onclick = () => { $('velhas').remove(); $('outras').hidden = false; $('outras').classList.add('entra'); $('abas').firstChild.focus({ preventScroll: true }); };
  $('mais').onclick = () => { const n = $('grade').children.length; todas = true; mostra(); $('grade').children[n].focus({ preventScroll: true }); };
  mostra();

  const D = $('ver'), T = $('ver-tela'); let V, m, vez = 0, lado = .5, cima = .16, puxa = null, quadro = 0, giro = 0;
  const pede = () => { if (!quadro && D.open && V && m) quadro = requestAnimationFrame(pinta); };
  function pinta() { quadro = 0; if (!D.open || !m) return; if (!puxa && !calmo) { lado += .006 + giro; giro *= .93; } V.limpa(.6); const s = 1 / Math.max(m.h, m.w * .86); V.desenha(m, mult(mult(mult(move(0, 0, -2.15), giraX(cima)), giraY(lado)), mult(escala(s), move(0, -m.h / 2, 0)))); pede(); }
  async function abre(n) {
    const l = C[g].s; aberto = (n + l.length) % l.length; const s = l[aberto], v = ++vez;
    D.style.setProperty('--cor', cor(s[3])); D.style.setProperty('--aura', C[g].c); $('ver-nome').textContent = s[1]; $('ver-rar').textContent = `${s[3]}, skin de ${s[2]}`; $('ver-texto').textContent = (s[4] ? s[4] + ' ' : '') + (s[3] === 'Bônus' ? 'Vem de presente pra quem completa a coleção.' : ganha(g, s));
    V ??= Visor.cria(T); if (!V) { T.style.display = 'none'; return; }
    if (m) { V.solta(m); m = null; } V.limpa(.6); lado = .5; cima = .16;
    try { const novo = await V.malha((await dados(g))[s[0]]); if (v !== vez) return V.solta(novo); m = novo; if (!calmo) { lado = -2.6; giro = .21; } pede(); } catch { if (v === vez) $('ver-texto').textContent = 'Não deu pra carregar essa skin em 3D. Confira a internet e tente de novo.'; }
  }
  $('ver-vai').onclick = () => abre(aberto + 1); $('ver-volta').onclick = () => abre(aberto - 1); $('ver-fecha').onclick = () => D.close();
  D.onclick = e => { if (e.target === D) D.close(); };
  D.onkeydown = e => { if (e.key === 'ArrowRight') abre(aberto + 1); if (e.key === 'ArrowLeft') abre(aberto - 1); };
  T.onpointerdown = e => { puxa = { x: e.clientX, y: e.clientY, l: lado, c: cima }; T.setPointerCapture(e.pointerId); };
  T.onpointermove = e => { if (!puxa) return; lado = puxa.l + (e.clientX - puxa.x) / 110; cima = Math.max(-.5, Math.min(1.2, puxa.c + (e.clientY - puxa.y) / 160)); pede(); };
  T.onpointerup = T.onpointercancel = () => { puxa = null; };
}

/* ---------- textos em lista ---------- */
const LUGARES = [
    ['chegada', 'Ilha do Anzol', 'A primeira das dez ilhas da Liga dos Animes.'],
  ['spawn', 'Vila do spawn', 'A cidade onde todo mundo se encontra.'],
  ['cairo', 'Cairo à Meia-Noite', 'A ilha do sexto líder da Liga.'],
  ['ginasio', 'Forja do Vulcão', 'Um dos cinco ginásios escondidos no Mundo de Exploração.'],
  ['museu', 'Museu das Skins', 'Quem ganha uma skin vê a estátua dela aparecer.'],
  ['alameda', 'Alameda das Lendas', 'Uma rua com seis mundos inventados.'],
];
$('lugares').innerHTML = LUGARES.map(([, t], i) => `<button data-i="${i}"><span>${t}</span></button>`).join('');
let noLugar = -1;
const lugar = n => {
  if (n === noLugar) return; const [i, t, d] = LUGARES[n], primeiro = noLugar < 0; noLugar = n;
  $('foto-texto').textContent = d; [...$('lugares').children].forEach((b, k) => b.setAttribute('aria-pressed', k === n));
  const nova = new Image(1920, 1080); nova.src = `img/${i}.webp`; nova.alt = '';
  if (primeiro) return;
  nova.decode().catch(() => {}).then(() => {
    if (noLugar !== n) return; const F = $('fundo'); F.append(nova);
    const limpa = () => { while (F.firstChild !== nova && F.contains(nova)) F.firstChild.remove(); };
    if (calmo) return limpa();
    nova.animate([{ clipPath: 'inset(0 0 0 100%)', transform: 'scale(1.18)' }, { clipPath: 'inset(0)', transform: 'none' }], { duration: 1100, easing: 'cubic-bezier(.76,0,.18,1)' }).onfinish = limpa;
    $('foto-texto').animate([{ opacity: 0, transform: 'translateY(14px)' }, { opacity: 1, transform: 'none' }], { duration: 700, delay: 250, fill: 'backwards', easing: 'cubic-bezier(.2,.8,.2,1)' });
  });
};
$('lugares').onclick = e => { const b = e.target.closest('button'); if (b) { lugar(+b.dataset.i); b.scrollIntoView({ block: 'nearest', inline: 'center', behavior: calmo ? 'auto' : 'smooth' }); } };
lugar(0);

/* kits do VIP: mesmo conteúdo de partes/kits/Periodo.java (1.15.0); a Chave Lendária segue o que está no servidor */
const KITS = {
  lume: [
    [['Bola Grande', 32], ['Bola Ultra', 10], ['Hiper Poção', 10], ['Reanimador', 5], ['Doce Raro', 2], ['Bife', 16]],
    [['Bola Ultra', 64], ['Doce Raro', 15], ['Vitamina à escolha', 5]],
    [['Chave Lendária', 1], ['Bola Mestra', 2], ['Doce Raro', 40], ['Pokémon inicial à escolha', 1], ['Ferramentas de diamante', 4], ['Armadura de diamante', 4]]],
  aurora: [
    [['Bola Grande', 32], ['Bola Ultra', 24], ['Hiper Poção', 15], ['Reanimador', 10], ['Doce Raro', 4], ['Bife', 24]],
    [['Bola Ultra', 96], ['Doce Raro', 30], ['Vitamina à escolha', 10], ['Pedra de evolução', 3]],
    [['Chave Lendária', 2], ['Bola Mestra', 4], ['Doce Raro', 80], ['Cápsula de Habilidade', 1], ['Ferramentas de diamante encantadas', 4], ['Armadura de diamante encantada', 4]]],
  zenite: [
    [['Bola Ultra', 64], ['Poção Máxima', 15], ['Reanimador Máximo', 10], ['Doce Raro', 4], ['Cenoura Dourada', 32]],
    [['Bola Ultra', 128], ['Doce Raro', 35], ['Vitamina à escolha', 20], ['Pedra de evolução', 5], ['Menta à escolha', 1]],
    [['Chave Lendária', 3], ['Bola Mestra', 7], ['Doce Raro', 105], ['Adesivo de Habilidade', 1], ['Ferramentas de netherite', 4], ['Armadura de netherite, só no 1º mês', 4]]],
};
/* ícones em img/itens.png, 16 px cada, nesta ordem */
const FIGURAS = ['Bola Grande', 'Bola Ultra', 'Bola Mestra', 'Pokémon inicial à escolha', 'Hiper Poção', 'Poção Máxima', 'Reanimador', 'Reanimador Máximo', 'Doce Raro', 'Cápsula de Habilidade', 'Adesivo de Habilidade', 'Vitamina à escolha', 'Pedra de evolução', 'Menta à escolha', 'Bife', 'Cenoura Dourada', 'casa', 'diamond pickaxe', 'diamond axe', 'diamond shovel', 'diamond sword', 'diamond helmet', 'diamond chestplate', 'diamond leggings', 'diamond boots', 'netherite pickaxe', 'netherite axe', 'netherite shovel', 'netherite sword', 'netherite helmet', 'netherite chestplate', 'netherite leggings', 'netherite boots', 'Chave Lendária'];
const figura = (n, magico) => { const q = /netherite/.test(n) ? 'netherite' : 'diamond', k = /^Ferramentas/.test(n) ? q + ' pickaxe' : /^Armadura/.test(n) ? q + ' chestplate' : n; return `<i class="fig${magico || /encantad/.test(n) ? ' magico' : ''}${/netherite/.test(n) ? ' neth' : ''}" style="--p:${FIGURAS.indexOf(k)}" aria-hidden="true"></i>`; };
/* total de 30 dias: 30 diários, 4 semanais e 1 mensal */
const noMes = (id, item) => KITS[id].reduce((t, l, i) => t + (l.find(x => x[0] === item) || [0, 0])[1] * [30, 4, 1][i], 0);
$('tres').innerHTML = [
  ['lume', 'Lume', '#e6b95c', 2, 'Ferramentas e armadura de diamante', 'Nome dourado, aura e rastro de luz.'],
  ['aurora', 'Aurora', '#6fcfa8', 4, 'Diamante encantado', 'Tudo do Lume, mais asas, diadema e aura nos seus pokémon.'],
  ['zenite', 'Zênite', '#b0a4ec', 6, 'Ferramentas de netherite', 'Tudo do Aurora, mais halo, entrada com luz e estátua no museu.'],
].map(([i, n, c, casas, eq, look]) => { const k = noMes(i, 'Chave Lendária'), ic = i === 'zenite' ? 'Ferramentas de netherite' : i === 'aurora' ? 'Armadura de diamante encantada' : 'Armadura de diamante'; return `<article style="--c:${c}"><img src="img/e-${i}.webp" alt="Emblema do VIP ${n}" width="640" height="640" loading="lazy"><h3>${n}</h3><p>${look}</p>
  <ul>${[['Chave Lendária', k, k > 1 ? 'lendários à sua escolha' : 'lendário à sua escolha'], ['Bola Ultra', numero(noMes(i, 'Bola Ultra')), 'Bolas Ultra'], ['Bola Mestra', noMes(i, 'Bola Mestra'), 'Bolas Mestras'], ['casa', '+' + casas, 'casas salvas']].map(([f, q, t]) => `<li>${figura(f)}<span><b>${q}</b> ${t}</span></li>`).join('')}<li>${figura(ic)}<span>${eq}</span></li></ul>
  <details><summary>Ver tudo que vem</summary>${KITS[i].map((l, v) => `<h4>${['Todo dia', 'Toda semana', 'Todo mês'][v]}</h4><dl>${l.map(([x, q]) => `<div><dt>${figura(x)}${x === 'Chave Lendária' ? 'Chave Lendária: ' + { lume: 'Bronze', aurora: 'Bronze e Prata', zenite: 'Bronze, Prata e Ouro' }[i] : x}</dt><dd>${q}</dd></div>`).join('')}</dl>`).join('')}</details></article>`; }).join('');
$('jeitos').innerHTML = [
  ['Raids e colossos', 'Chefes Mega, Tera e Gigantamax, e gigantes do tamanho de prédio', [['Raids', 'Quatro cristais, do fácil ao lendário, sozinho ou com os amigos. Venceu, aperte Y e o chefe é seu, sem sorteio.'], ['Colossos', 'Um pokémon de mais de 40 blocos aparece no Mundo de Exploração e o servidor inteiro bate junto. Quem ajuda leva dinheiro, chave de skin e o pokémon.']]],
  ['Batalhas', 'Liga, ginásios, arena, dupla e torre', [['Liga dos Animes', 'Dez líderes, cada um na sua ilha, com dois capangas antes. Vencer dá insígnia, dinheiro e chaves, e sobe o limite de nível do seu time.'], ['Ginásios', 'Cinco no Mundo de Exploração. Vença e o ginásio é seu: o seu time defende e você ganha dinheiro por hora.'], ['Arena', 'Ranqueada, com todo mundo no nível 50.'], ['Dupla', 'Chame um amigo com /dupla e lutem juntos nas raids, no Colosso e no coliseu.'], ['Mundo de JoJo', 'A Mansão do DIO, com cinco andares, e a Liga dos Stands, com oito líderes.'], ['Torre do Paraíso', 'Andares sem fim, cada vez mais difíceis, com ponto salvo a cada cinco.']]],
  ['Clãs', 'De 12 até 18 pessoas, com terreno e logo próprios', [['Terreno', 'O clã marca a sua área no Mundo de Exploração. Só vocês constroem, e dá pra abrir pra visita.'], ['Nível', 'São dez, e todo mundo soma XP jogando. Libera terreno maior, máquina de cura, PC e mais vagas.'], ['Missões', 'Quatro por semana, feitas em grupo.'], ['Cofre e conversa', 'Dinheiro em grupo e chat só do clã.']]],
  ['Explorar', 'Expedições, safári, rastreio e pesca', [['Expedições', 'O pokémon do PC viaja e volta com itens, mesmo com você fora.'], ['Safári', 'Um tema novo toda segunda, com um raro em destaque.'], ['Rastreio', 'Junte pistas e siga os rastros até um raro.'], ['Pesca', 'Torneio de 8 minutos: ganha quem fisgar o maior.'], ['Pokédex', 'Prêmio em 25, 50, 75 e 100% de cada região.']]],
  ['Criar e negociar', 'Mercado, leilão, fazenda e creche', [['Mercado e leilão', 'Venda pros outros jogadores, até com o jogo fechado.'], ['Fazenda', 'Seus pokémon cuidam da horta, da mina, da lenha, da pesca e da cozinha.'], ['Creche', 'Cruze pokémon e choque ovos. O filhote herda dos pais.']]],
  ['Classes', 'Oito profissões, cada uma com os seus kits', [['Quais são', 'Treinador, Agricultor, Artesão, Criador, Pesquisador, Explorador, Comerciante e Construtor.'], ['Níveis', 'Aprendiz, Profissional, Especialista e Mestre. Cada nível libera um kit melhor.']]],
].map(([n, r, l]) => `<details name="fazer" data-foto="${{ 'Raids e colossos': 'raids', Batalhas: 'batalhas', 'Clãs': 'cla', Explorar: 'explorar', 'Criar e negociar': 'negociar', Classes: 'classes' }[n]}"><summary><strong>${n}</strong><span>${r}</span></summary><dl>${l.map(([a, b]) => `<div><dt>${a}</dt><dd>${b}</dd></div>`).join('')}</dl></details>`).join('');

/* ---------- ranks da arena (iguais aos do jogo: Regras.java) ---------- */
const LIGA = [['poke', 'Poké', 0, '#ff6f6f'], ['grande', 'Grande', 1100, '#6fb1ff'], ['ultra', 'Ultra', 1250, '#ffd84a'], ['luxo', 'Luxo', 1400, '#ff9d5c'], ['mestre', 'Mestre', 1550, '#c98aff'], ['lenda', 'Lenda', 1750, '#6ff0e0'], ['campeao', 'Campeão', Infinity, '#ffc93c']];
const emblema = i => `<img class="emblema" src="img/liga/${LIGA[i][0]}.webp" alt="" width="420" height="420" loading="lazy">`;
$('liga').innerHTML = LIGA.map(([, n, p], i) => `<li>${emblema(i)}<strong>${n}</strong><small>${i === 6 ? 'top 3' : i ? numero(p) : 'começo'}</small></li>`).join('');

/* ---------- ranking: seis categorias, o líder à vista e os cinco primeiros ao abrir ---------- */
$('rank').innerHTML = [
  ['skins', 'Skins', n => `${numero(n)} skins`], ['capturas', 'Capturas', n => `${numero(n)} pokémon`], ['vitorias', 'Vitórias', n => `${numero(n)} vitórias`],
  ['dinheiro', 'Dinheiro', n => `$${numero(n)}`], ['elo', 'Arena', n => `${numero(n)} pontos`], ['tempo', 'Tempo de jogo', n => `${numero(Math.round(n))} horas`],
].map(([k, t, f]) => {
  const l = RANKING.jogadores.filter(j => j.v[k] > 0).sort((a, b) => b.v[k] - a.v[k]).slice(0, 5);
  const linha = j => `<strong>${j ? seguro(j.nick) : 'Vago'}</strong><em>${j ? f(j.v[k]) : ''}</em>`;
  return l.length > 1 ? `<details><summary><span>${t}</span>${linha(l[0])}</summary><ol start="2">${l.slice(1).map(j => `<li>${linha(j)}</li>`).join('')}</ol></details>` : `<div class="um"><span>${t}</span>${linha(l[0])}</div>`;
}).join('');
$('rank-em').textContent = `Números do servidor em ${RANKING.em}.`;

$('versao').textContent = VERSOES[0].v;
const notas = l => l.map(([{ v, d, h, n, f, ...m }, i]) => `<details name="patch"${i ? '' : ' open'}><summary><b>${v}</b><strong>${n}</strong><time>${d}, ${h}</time></summary><div${f ? '' : ' class="so"'}><div>${[['novo', 'Novo'], ['mudou', 'Mudou'], ['conserto', 'Consertado']].filter(([k]) => m[k]).map(([k, t]) => `<h3>${t}</h3><ul>${m[k].map(x => `<li>${x}</li>`).join('')}</ul>`).join('')}</div>${f ? `<img src="img/p-${f}.webp" alt="" width="720" height="405" loading="lazy">` : ''}</div></details>`).join('');
const TODAS = VERSOES.map((x, i) => [x, i]); $('patch').innerHTML = notas(TODAS.slice(0, 5));
$('antigas').textContent = `Ver as outras ${TODAS.length - 5} versões`;
$('antigas').onclick = () => { $('antigas').remove(); $('patch').insertAdjacentHTML('beforeend', notas(TODAS.slice(5))); $('patch').children[5].firstChild.focus({ preventScroll: true }); };

/* ---------- rolagem e vídeo ---------- */
{
  const v = $('filme'), b = $('pausa'); let parou = calmo;
  v.onplay = v.onpause = () => { b.textContent = v.paused ? 'Tocar' : 'Pausar'; };
  const toca = () => { if (!v.src) v.src = 'img/raids.mp4'; v.play().catch(() => {}); };
  b.onclick = () => { parou = !v.paused; if (parou) v.pause(); else toca(); };
  const olha = new IntersectionObserver(([e]) => { if (e.isIntersecting && !parou) toca(); else if (!e.isIntersecting) v.pause(); }, { threshold: .25 }); olha.observe(v);
}
Object.assign(window, { Palco, lugar, totalLugares: LUGARES.length });
}
