// One set of dots draws every picture on this page. Each section only gives them somewhere to go.
(() => {
const $ = (s, el = document) => el.querySelector(s), $$ = (s, el = document) => [...el.querySelectorAll(s)];
const canvas = $('#dots'), gl = canvas.getContext('webgl', { alpha: false, antialias: false, powerPreference: 'low-power' });
const reduce = matchMedia('(prefers-reduced-motion: reduce)');
let W = 0, H = 0, D = 1, N = 0, cols = 1, gap = 20, small = false, still = reduce.matches;
let px, py, vx, vy, ps, pa, pw, r1, r2, r3, data, order;
const tones = { strained: [.95, .55, .49], fair: [.97, .76, .42], good: [.47, .93, .75] };
let tone = [...tones.strained], toneTo = tones.strained;
const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v)), mix = (a, b, t) => a + (b - a) * t, ease = t => t * t * (3 - 2 * t);

// ---- drawing
let buf, uSize, uTone;
if (gl) {
  const make = (type, src) => { const s = gl.createShader(type); gl.shaderSource(s, src); gl.compileShader(s); return s; };
  const p = gl.createProgram();
  gl.attachShader(p, make(gl.VERTEX_SHADER, 'attribute vec2 p;attribute vec3 q;uniform vec3 s;varying vec2 v;void main(){gl_Position=vec4(p.x/s.x*2.-1.,1.-p.y/s.y*2.,0.,1.);gl_PointSize=q.x*2.*s.z+1.5;v=q.yz;}'));
  gl.attachShader(p, make(gl.FRAGMENT_SHADER, 'precision mediump float;varying vec2 v;uniform vec3 t;void main(){float d=length(gl_PointCoord-.5)*2.;float a=smoothstep(1.,.78,d)*v.x;vec3 c=mix(t,vec3(.97,.76,.42),v.y);gl_FragColor=vec4(c*a,a);}'));
  gl.linkProgram(p); gl.useProgram(p); buf = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, buf);
  for (const [name, n, at] of [['p', 2, 0], ['q', 3, 8]]) { const l = gl.getAttribLocation(p, name); gl.enableVertexAttribArray(l); gl.vertexAttribPointer(l, n, gl.FLOAT, false, 20, at); }
  uSize = gl.getUniformLocation(p, 's'); uTone = gl.getUniformLocation(p, 't');
  gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA); gl.clearColor(.043, .075, .067, 1);
}

function size() {
  const w = innerWidth, h = innerHeight;
  if (N && w === W && Math.abs(h - H) < 120) return; // a phone's address bar coming and going isn't a new size
  W = w; H = h; D = Math.min(devicePixelRatio || 1, 2); small = W < 1000;
  canvas.width = W * D; canvas.height = H * D; if (gl) gl.viewport(0, 0, canvas.width, canvas.height);
  gap = clamp(Math.sqrt(W * H / (small ? 2200 : 4600)), 11, 24); cols = Math.ceil(W / gap) + 1; N = cols * (Math.ceil(H / gap) + 1);
  [px, py, vx, vy, ps, pa, pw, r1, r2, r3] = Array.from({ length: 10 }, () => new Float32Array(N)); data = new Float32Array(N * 5);
  order = Int32Array.from({ length: N }, (_, i) => i);
  for (let i = N - 1; i > 0; i--) { const j = Math.random() * (i + 1) | 0; [order[i], order[j]] = [order[j], order[i]]; }
  for (let i = 0; i < N; i++) { r1[i] = Math.random(); r2[i] = Math.random(); r3[i] = Math.random(); px[i] = Math.random() * W; py[i] = Math.random() * H; }
  icons = null;
}

// ---- pictures, drawn small and read back as dots
let icons = null;
const art = [
  c => { for (const [x, y] of [[4, 4], [26, 4], [4, 26]]) { c.beginPath(); c.roundRect(x, y, 18, 18, 5); c.fill(); } c.lineWidth = 3; c.beginPath(); c.roundRect(27.5, 27.5, 15, 15, 4); c.stroke(); },
  c => { c.lineWidth = 3.2; c.beginPath(); c.roundRect(3, 8, 42, 33, 5); c.stroke(); c.fillRect(3, 16, 42, 3); c.fillRect(8, 10.5, 12, 6); c.beginPath(); c.moveTo(18, 25); c.lineTo(30, 35); c.moveTo(30, 25); c.lineTo(18, 35); c.stroke(); },
  c => { c.beginPath(); c.arc(21, 27, 17, 0, 7); c.fill(); c.globalCompositeOperation = 'destination-out'; c.beginPath(); c.arc(29, 20, 15, 0, 7); c.fill(); c.globalCompositeOperation = 'source-over'; c.font = '900 15px sans-serif'; c.fillText('z', 27, 22); c.font = '900 20px sans-serif'; c.fillText('z', 35, 15); },
  c => { c.lineWidth = 3.4; c.beginPath(); c.roundRect(3, 8, 42, 32, 6); c.stroke(); c.beginPath(); c.moveTo(11, 17); c.lineTo(19, 24); c.lineTo(11, 31); c.stroke(); c.fillRect(23, 29, 13, 3.4); },
  c => { c.lineWidth = 2.8; c.beginPath(); c.arc(24, 24, 20, 0, 7); c.stroke(); c.beginPath(); c.ellipse(24, 24, 8.5, 20, 0, 0, 7); c.stroke(); c.fillRect(4, 22.6, 40, 2.8); c.beginPath(); c.moveTo(8, 13.5); c.lineTo(40, 13.5); c.moveTo(8, 34.5); c.lineTo(40, 34.5); c.stroke(); },
  c => { c.save(); c.translate(24, 24); c.rotate(.7); c.fillRect(-3, -8, 6, 30); c.beginPath(); c.roundRect(-15, -20, 26, 13, 3); c.fill(); c.beginPath(); c.moveTo(11, -20); c.lineTo(19, -13); c.lineTo(11, -7); c.fill(); c.restore(); },
  c => { c.lineWidth = 3.4; c.beginPath(); c.roundRect(12, 2, 24, 44, 6); c.stroke(); c.fillRect(20, 6.5, 8, 2.6); c.fillRect(18, 39, 12, 2); },
  c => { for (const [x, y] of [[4, 25], [15, 25], [26, 25], [15, 14], [26, 14], [26, 3]]) c.fillRect(x, y, 9, 9); c.beginPath(); c.moveTo(2, 37); c.lineTo(46, 37); c.quadraticCurveTo(42, 47, 26, 47); c.lineTo(16, 47); c.quadraticCurveTo(4, 47, 2, 37); c.fill(); },
  c => { c.lineWidth = 3.4; c.beginPath(); c.moveTo(13, 12); c.lineTo(13, 36); c.moveTo(13, 30); c.bezierCurveTo(13, 21, 35, 27, 35, 15); c.stroke(); for (const [x, y] of [[13, 8], [13, 40], [35, 11]]) { c.beginPath(); c.arc(x, y, 5.6, 0, 7); c.fill(); } },
];
function pictures() {
  if (icons) return icons;
  const k = document.createElement('canvas'); k.width = k.height = 48; const c = k.getContext('2d', { willReadFrequently: true });
  c.lineCap = c.lineJoin = 'round'; c.fillStyle = c.strokeStyle = '#fff';
  return icons = art.map(draw => {
    c.clearRect(0, 0, 48, 48); draw(c);
    const d = c.getImageData(0, 0, 48, 48).data, out = [];
    for (let y = 0; y < 48; y++) for (let x = 0; x < 48; x++) if (d[(y * 48 + x) * 4 + 3] > 110) out.push(x, y);
    return out;
  });
}

// ---- formations. Each sets tx, ty, size, light and amber for dot i.
let tx = 0, ty = 0, ts = 1, ta = 1, tw = 0, kind = 0;
let mess = 1, before = 1, wave = { x: 0, y: 0, r: 1e5 };
const pointer = { x: -999, y: -999, on: 0 };
const cell = i => { tx = (i % cols) * gap; ty = (i / cols | 0) * gap; };
const quiet = (i, light = .16) => { cell(i); ts = 1; ta = light; tw = 0; };
const text = () => small ? (scene === 'mess' ? .34 : 1) : clamp((tx / W - .42) * 3.2, .22, 1); // keeps the dots faint behind words

const scenes = {
  mess(i, t) {
    cell(i);
    const here = Math.hypot(tx - wave.x, ty - wave.y), edge = clamp((wave.r - here) / 160), m = mix(before, mess, ease(edge));
    const ring = Math.exp(-(((wave.r - here - 40) / 55) ** 2));
    const near = pointer.on * Math.exp(-(((tx - pointer.x) ** 2 + (ty - pointer.y) ** 2) / 26000)), k = m * (1 - near);
    const a = r1[i] * 6.28 + t * (.25 + r2[i] * .5), far = 14 + r3[i] * r3[i] * 150;
    tx += Math.cos(a) * far * k; ty += Math.sin(a * 1.3) * far * k;
    const swell = Math.sin(tx * .006 + ty * .009 - t * 1.4) * .5 + .5;
    ts = 1.5 + 1.7 * swell * (1 - m * .5) + r2[i] * m * 1.8 + ring * 3 + near * 2; ta = (.3 + .5 * swell + ring) * mix(text(), 1, ring * .6); tw = 0;
  },
  icons(i, t) {
    const pts = pictures()[kind], n = pts.length / 2, k = order[i], fold = small ? Math.min(W * .74, H * .4) : Math.min(W * .4, H * .72), s = fold / 48;
    const deep = Math.floor(N * .62 / n);
    if (k >= n * Math.max(1, Math.min(deep, 3))) return quiet(i, .13 * text());
    const j = k % n, x = pts[j * 2] + .5 + (k >= n ? .5 : 0), y = pts[j * 2 + 1] + .5 + (k >= n * 2 ? .5 : 0);
    tx = (small ? W / 2 : W * .73) - fold / 2 + x * s; ty = (small ? 64 + fold / 2 : H / 2 + 20) - fold / 2 + y * s;
    const shine = Math.max(0, Math.sin((x + y) * .09 - t * 2.2)) ** 6;
    tx += Math.sin(t * .8 + y * .12) * 3; ts = s * (k >= n ? .15 : .27) + shine * 1.5; ta = .72 + shine * .28; tw = 0;
  },
  calm(i, t) { cell(i); const v = Math.sin(tx * .005 - t * .7) + Math.sin(ty * .011 + tx * .002 + t * .5); ty += v * 9; ts = 1.2 + (v + 2) * .5; ta = .12 + (v + 2) * .07; tw = 0; },
  tree(i, t) {
    const k = order[i]; if (k > N * .62) return quiet(i, .1);
    const lanes = 9, l = k % lanes, u = (r1[i] + t * (.05 + r2[i] * .03)) % 1, end = W * (l + .5) / lanes, bend = ease(clamp((u - .18) / .6));
    tx = mix(W / 2, end, bend) + (r2[i] - .5) * mix(26, 9, u); ty = mix(-20, H + 20, u) + (r3[i] - .5) * 6; const pulse = Math.exp(-((((u * 3 - t * .5 - l * .21) % 1 + 1) % 1 - .5) ** 2) * 60);
    ts = 1.4 + pulse * 2.6; ta = .28 + pulse * .6; tw = l === 6 ? 1 : 0;
  },
  prompt(i, t) {
    const k = order[i]; if (k > N * .4) return quiet(i, .11);
    const s = Math.min(W, H) * .9, cx = small ? W / 2 : W * .25, arm = r1[i] < .5 ? -1 : 1, u = r2[i];
    if (r3[i] > .8) { tx = cx + s * (.12 + r1[i] * .36); ty = H / 2 + s * (.36 + r2[i] * .05); ta = (t % 1.2 < .7 ? .3 : .04); }
    else { tx = cx - s * .3 + u * s * .42 + (r3[i] - .4) * s * .07; ty = H / 2 + arm * (1 - u) * s * .4; ta = .1; }
    ts = 2.1; tw = 0;
  },
  belts(i, t) {
    const lanes = small ? 7 : 9, k = order[i], l = k % lanes, dir = l % 2 ? 1 : -1, speed = 34 + l * 7, pack = 230, q = ((k / lanes | 0)), across = q % 6, along = (q / 6 | 0);
    const deep = Math.ceil(N / lanes / 6), step = 11, load = along / 12 | 0, off = along % 12, span = Math.max(W + pack, Math.ceil(deep / 12) * pack);
    tx = ((((load * pack + off * step + dir * t * speed) % span) + span) % span) - pack / 2; ty = (l + .5) * H / lanes + (across - 2.5) * step;
    ts = 1.1 + off * .15; ta = .03 + off * .011; tw = (load + l) % 5 === 0 ? 1 : 0;
  },
  mark(i, t) {
    // The mop comes in from the right. Dots line up as the wave passes, and make room for the mop.
    cell(i);
    const front = still ? -200 : W * (1.15 - ease(clamp(since / 1.9)) * .5 - Math.max(0, since - 1.3) * .5), m = ease(clamp((front - tx) / 160)), a = r1[i] * 6.28 + t * (.25 + r2[i] * .5), far = 14 + r3[i] * r3[i] * 130;
    const ring = Math.exp(-(((tx - front - 40) / 55) ** 2)), swell = Math.sin(tx * .006 + ty * .009 - t * 1.4) * .5 + .5;
    tx += Math.cos(a) * far * m; ty += Math.sin(a * 1.3) * far * m;
    const dx = tx - stand.x, dy = ty - stand.y, d = Math.hypot(dx, dy) || 1, push = Math.exp(-((d / stand.r) ** 2));
    tx += dx / d * push * stand.r * .45; ty += dy / d * push * stand.r * .45;
    ts = 1.5 + 1.5 * swell + ring * 2.5 + push; ta = (.26 + .45 * swell + ring * .5 + push * .3) * (small ? clamp((ty - stand.y + stand.r * 3.4) / 90, .3, 1) : text()); tw = 0;
  },
};

// ---- motion
const stand = { x: 0, y: 0, r: 1 };
let scene = 'mess', since = 0, last = 0, clock = 0, burst = 0;
function step(now) {
  const dt = Math.min(.034, (now - last) / 1000 || .016); last = now; if (!still) clock += dt;
  wave.r += dt * 1250; for (let c = 0; c < 3; c++) tone[c] += (toneTo[c] - tone[c]) * (still ? 1 : 1 - Math.exp(-dt * 3));
  since += dt;
  if (scene === 'mark') locate();
  const form = scenes[scene], fast = scene === 'mess' || since > 1.6;
  for (let i = 0, o = 0; i < N; i++) {
    form(i, clock);
    if (still) { px[i] = tx; py[i] = ty; ps[i] = ts; pa[i] = ta; pw[i] = tw; vx[i] = vy[i] = 0; }
    else {
      if (Math.abs(tx - px[i]) > W * .9 && fast) { px[i] = tx; vx[i] = 0; } // a dot that left one side comes back on the other
      if (scene === 'tree' && ty < 10 && py[i] > H * .8) { px[i] = tx; py[i] = ty; }
      const go = clamp((since - r3[i] * .45) * 2.2), stiff = (26 + r1[i] * 44) * go + 2, drag = Math.exp(-dt * (7 + r2[i] * 4));
      vx[i] = (vx[i] + (tx - px[i]) * stiff * dt) * drag; vy[i] = (vy[i] + (ty - py[i]) * stiff * dt) * drag;
      if (scene !== 'mess' && pointer.on > .01) { const dx = px[i] - pointer.x, dy = py[i] - pointer.y, q = dx * dx + dy * dy; if (q < 12000) { const f = (1 - q / 12000) * 900 * dt * pointer.on / (Math.sqrt(q) + 8); vx[i] += dx * f; vy[i] += dy * f; } }
      px[i] += vx[i] * dt * 3; py[i] += vy[i] * dt * 3;
      const f = 1 - Math.exp(-dt * 5); ps[i] += (ts - ps[i]) * f; pa[i] += (ta - pa[i]) * f; pw[i] += (tw - pw[i]) * f;
    }
    data[o++] = px[i]; data[o++] = py[i]; data[o++] = ps[i]; data[o++] = pa[i]; data[o++] = pw[i];
  }
  if (gl) { gl.clear(gl.COLOR_BUFFER_BIT); gl.uniform3f(uSize, W, H, D); gl.uniform3f(uTone, ...tone); gl.bufferData(gl.ARRAY_BUFFER, data, gl.DYNAMIC_DRAW); gl.drawArrays(gl.POINTS, 0, N); }
}
let frame = 0;
const loop = t => { step(t); frame = still || document.hidden ? 0 : requestAnimationFrame(loop); };
const wake = () => { if (!frame && gl) frame = requestAnimationFrame(loop); };
function explode(x, y, force = 1) { if (still) return; for (let i = 0; i < N; i++) { const dx = px[i] - x, dy = py[i] - y, q = Math.hypot(dx, dy) + 20, f = force * 90000 / (q + 120); vx[i] += dx / q * f; vy[i] += dy / q * f; } }

// ---- scrolling
const sections = $$('[data-scene]'), finds = $('#finds'), kinds = $$('#kinds li'), images = $$('.limits img, .agents img'), mop = $('.stand');
const sweeper = makeMop($('.sweep')), stander = makeMop(mop);
function cross() { if (still) return; const w = $('.sweep').offsetWidth; sweeper.run(t => -160 + (w + 180) * t / 2.3 + 48 * Math.sin(t * 8.2), 2.3); }
function arrive() { if (!still) stander.run(t => W * .62 * (1 - ease(clamp(t / 1.9))) + Math.sin(t * 8.2) * mop.offsetHeight * .15 * (t < 1.9 ? 1 : Math.exp(-(t - 1.9) * 2.4)), 4); }
mop.addEventListener('pointerenter', () => { if (!still && !stander.busy) stander.run(t => Math.sin(t * 8.6) * mop.offsetHeight * .14 * Math.min(1, t * 3) * Math.exp(-Math.max(0, t - .9) * 2.4), 3); });
function locate() {
  let top = -scrollY, x = 0; for (let e = mop; e; e = e.offsetParent) { top += e.offsetTop; x += e.offsetLeft; }
  Object.assign(stand, { x: x + mop.offsetWidth / 2 + stander.x, y: top + mop.offsetHeight * .84, r: mop.offsetHeight * .23 });
}
function place() {
  const at = innerHeight * .55; let now = sections[0];
  for (const s of sections) if (s.getBoundingClientRect().top <= at) now = s;
  const r = finds.getBoundingClientRect(), k = clamp(Math.floor(-r.top / (r.height - innerHeight) * kinds.length), 0, kinds.length - 1);
  if (k !== kind || !$('#kinds .on')) { kind = k; since = .25; kinds.forEach((li, i) => { li.classList.toggle('on', i === k); $('button', li).setAttribute('aria-expanded', i === k); }); }
  if (now.dataset.scene !== scene) { scene = now.dataset.scene; since = 0; toneTo = scene === 'mess' ? tones[mood()] : tones.good; paint(); if (scene === 'mark') arrive(); }
  if (!still) for (const im of images) { const b = im.parentElement.getBoundingClientRect(), u = clamp((b.top + 200) / innerHeight, 0, 1); im.style.transform = `perspective(1600px) rotateX(${(u * 16).toFixed(2)}deg) scale(${(1 - u * .07).toFixed(3)})`; } else images.forEach(im => im.style.transform = '');
  wake();
}
kinds.forEach((li, i) => $('button', li).addEventListener('click', () => { const r = finds.getBoundingClientRect(); scrollTo({ top: scrollY + r.top + (r.height - innerHeight) * (i + .5) / kinds.length }); }));

// ---- the panel at the top is a small working copy of the app's
const levels = [{ s: 34, m: 87, w: 4.9, d: 1 }, { s: 58, m: 71, w: 2.6, d: .45 }, { s: 79, m: 60, w: 1.1, d: .16 }, { s: 97, m: 49, w: .2, d: 0 }];
let done = 0, shown = 34, counting = 0;
const mood = () => levels[done].s >= 80 ? 'good' : levels[done].s >= 60 ? 'fair' : 'strained';
const names = { good: ['Good', 'Everything is running normally.'], fair: ['Fair', 'Memory has spilled to disk.'], strained: ['Strained', 'Memory is running out.'] };
const paint = () => document.documentElement.style.setProperty('--tone', `rgb(${toneTo.map(v => Math.round(v * 255))})`);
function count(to) { cancelAnimationFrame(counting); const from = shown, t0 = performance.now(), run = t => { const u = still ? 1 : clamp((t - t0) / 1100); shown = Math.round(mix(from, to, 1 - (1 - u) ** 4)); $('#score').textContent = shown; if (u < 1) counting = requestAnimationFrame(run); }; run(t0); }
function show() {
  const l = levels[done], [a, b] = names[mood()]; toneTo = tones[mood()]; paint(); count(l.s);
  $('#label').textContent = a; $('#reason').textContent = b; $('#mem').textContent = l.m + '%'; $('#swap').textContent = l.w + ' GB';
  $('#memBar').style.transform = `scaleX(${l.m / 100})`; $('#swapBar').style.transform = `scaleX(${l.w / 6})`;
}
const jobs = $$('#jobs li');
jobs.forEach(li => $('button', li).addEventListener('click', e => {
  if (li.classList.contains('gone')) return;
  const b = e.currentTarget.getBoundingClientRect(); before = mess; done++; mess = levels[done].d; wave = { x: b.left + b.width / 2, y: b.top + b.height / 2, r: still ? 1e5 : 0 };
  li.classList.add('gone'); show(); cross(); wake();
  setTimeout(() => { li.hidden = true; li.style.display = 'none'; const left = jobs.find(j => !j.hidden); if (left) $('button', left).focus({ preventScroll: true }); else { $('#clear').hidden = false; $('#again').focus({ preventScroll: true }); } }, still ? 0 : 380);
  $('#say').textContent = `Stopped. The score is ${levels[done].s}.`;
}));
$('#again').addEventListener('click', e => {
  const b = e.currentTarget.getBoundingClientRect(); done = 0; before = mess = 1; wave.r = 1e5; explode(b.left, b.top, 2.2);
  jobs.forEach(li => { li.hidden = false; li.style.display = ''; li.classList.remove('gone'); }); $('#clear').hidden = true; show(); wake(); $('button', jobs[0]).focus({ preventScroll: true });
});

// ---- the rest
const chips = $$('.chips button');
function write() {
  const on = chips.filter(c => c.getAttribute('aria-pressed') === 'true').map(c => c.textContent), what = on.length < 2 ? on[0] : on.slice(0, -1).join(', ') + ' and ' + on.at(-1);
  $('#line').textContent = `Set up a Moppy automation: ${$('#when').value}, clean up idle ${what} ${$('#how').value}.`;
}
chips.forEach(c => c.addEventListener('click', () => { const on = c.getAttribute('aria-pressed') === 'true'; if (on && chips.filter(x => x.getAttribute('aria-pressed') === 'true').length === 1) return; c.setAttribute('aria-pressed', !on); const b = c.getBoundingClientRect(); explode(b.left + b.width / 2, b.top + b.height / 2, .5); write(); }));
$$('#build select').forEach(s => s.addEventListener('change', write)); write();
$$('[data-copy]').forEach(b => { const label = b.textContent; b.addEventListener('click', async () => {
  let ok = true; try { await navigator.clipboard.writeText($('#' + b.dataset.copy).textContent); } catch { ok = false; }
  b.textContent = ok ? 'Copied' : 'Select and copy it'; $('#say').textContent = b.textContent; const r = b.getBoundingClientRect(); if (ok) explode(r.left + r.width / 2, r.top, 1.4); setTimeout(() => b.textContent = label, 1800);
}); });
const term = $('#term');
if (!still && 'IntersectionObserver' in window) { term.classList.add('wait'); new IntersectionObserver((e, o) => { if (e[0].isIntersecting) { o.disconnect(); $$('p', term).forEach((p, i) => setTimeout(() => p.classList.add('in'), 250 + i * 750)); } }, { threshold: .3 }).observe(term); }
const toggle = $('#still');
function hold(v) { still = v; if (v) { sweeper.stop(); stander.stop(); } toggle.textContent = v ? 'Play motion' : 'Pause motion'; toggle.setAttribute('aria-pressed', v); if (v) $$('p', term).forEach(p => p.classList.add('in')); wave.r = 1e5; place(); wake(); }
toggle.addEventListener('click', () => hold(!still)); reduce.addEventListener('change', e => hold(e.matches));
addEventListener('pointermove', e => { if (e.pointerType === 'mouse') { pointer.x = e.clientX; pointer.y = e.clientY; pointer.on = 1; } }, { passive: true });
document.documentElement.addEventListener('pointerleave', () => pointer.on = 0);
addEventListener('scroll', place, { passive: true }); addEventListener('resize', () => { size(); place(); }); document.addEventListener('visibilitychange', wake);
size(); show(); place(); if (still) hold(true); wake();
})();
