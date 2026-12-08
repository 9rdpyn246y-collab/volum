// Intro de Volum (même animation que l'app Mac) : un crayon dessine le plan d'une pièce, les cotes apparaissent,
// le plan bascule en 3D et devient le logo, puis le nom « Volum » arrive. Un clic ou une touche la passe.
export const INTRO_MIN = 4.8;

export function playIntro(version) {
  return new Promise((resolve) => {
    const cv = document.createElement('canvas');
    cv.className = 'intro';
    document.body.appendChild(cv);
    const g = cv.getContext('2d');
    const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;
    let t0 = performance.now() - (reduce ? INTRO_MIN * 1000 : 0);
    let t = 0, done = false;

    const clamp = (v) => Math.max(0, Math.min(1, v));
    const seg = (a, b) => clamp((t - a) / (b - a));
    const io = (x) => (x < 0.5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2);
    const out = (x) => 1 - Math.pow(1 - x, 3);
    const rgb = (hex, a = 1) => { const v = parseInt(hex.slice(1), 16); return `rgba(${(v >> 16) & 255},${(v >> 8) & 255},${v & 255},${a})`; };
    const JAUNE = '#FACC15';
    const cx = 512, cy = 600, side = 354, wallH = 180;
    const VB = { x: 180, y: 250, w: 680, h: 640 };
    let th = 0, k = 1;
    const Pt = (u, v, h = 0) => {
      const dx = (u - 0.5) * side, dy = (v - 0.5) * side, c = Math.cos(th), s = Math.sin(th);
      return [cx + dx * c - dy * s, cy + (dx * s + dy * c) * k - h];
    };
    const poly = (p) => { g.beginPath(); g.moveTo(...p[0]); p.slice(1).forEach((q) => g.lineTo(...q)); g.closePath(); };
    const line = (a, b) => { g.beginPath(); g.moveTo(...a); g.lineTo(...b); g.stroke(); };

    function finish() {
      if (done) return; done = true;
      cv.style.transition = 'opacity .5s'; cv.style.opacity = '0';
      setTimeout(() => { cv.remove(); resolve(); }, 500);
      removeEventListener('keydown', finish);
    }
    cv.addEventListener('pointerdown', finish);
    addEventListener('keydown', finish);

    function cote(alpha, ext, main, ticks, exts, labelAlpha, at, val) {
      if (ext > 0) {
        g.strokeStyle = rgb(JAUNE, ext * alpha); g.lineWidth = 2; g.setLineDash([5, 6]);
        exts.forEach(([a, b]) => line(a, b)); g.setLineDash([]);
      }
      g.strokeStyle = rgb(JAUNE, alpha); g.lineWidth = 5;
      line(main[0], main[1]); ticks.forEach(([a, b]) => line(a, b));
      if (labelAlpha > 0) {
        g.font = '600 28px ui-sans-serif, -apple-system, "Segoe UI", sans-serif'; g.textAlign = 'center'; g.textBaseline = 'middle';
        g.fillStyle = rgb(JAUNE, labelAlpha); g.fillText((3.6 * val).toFixed(2).replace('.', ',') + ' m', at[0], at[1]);
      }
    }

    function art(m) {
      th = m * Math.PI / 4; k = 1 - 0.426 * m;
      const h = wallH * out(seg(3.2, 3.9));
      g.lineJoin = 'round'; g.lineCap = 'round';
      if (h > 1) {
        for (const [pts, c1, c2] of [[[Pt(0, 0), Pt(0, 1), Pt(0, 1, h), Pt(0, 0, h)], '#4A8CF5', '#3D74E8'], [[Pt(0, 0), Pt(1, 0), Pt(1, 0, h), Pt(0, 0, h)], '#3A6FE0', '#356AE6']]) {
          const xs = pts.map((p) => p[0]);
          const gr = g.createLinearGradient(Math.min(...xs), 0, Math.max(...xs), 0); gr.addColorStop(0, c1); gr.addColorStop(1, c2);
          poly(pts); g.fillStyle = gr; g.fill();
          g.strokeStyle = '#fff'; g.lineWidth = 6; g.stroke();
        }
        const a = seg(3.6, 4.0);
        g.fillStyle = rgb('#3F4658', a); poly([Pt(0, 0.55), Pt(0, 0.83), Pt(0, 0.83, h * 0.75), Pt(0, 0.55, h * 0.75)]); g.fill();
        g.fillStyle = rgb('#C6DEFA', a * 0.95); poly([Pt(0.45, 0, h * 0.42), Pt(0.8, 0, h * 0.42), Pt(0.8, 0, h * 0.8), Pt(0.45, 0, h * 0.8)]); g.fill();
      }
      g.fillStyle = rgb('#C9DCF8', 0.12 + 0.88 * seg(2.7, 3.4));
      poly([Pt(0, 0), Pt(1, 0), Pt(1, 1), Pt(0, 1)]); g.fill();
      const fg = seg(1.6, 2.1) * (0.5 + 0.5 * m);
      if (fg > 0) { g.strokeStyle = rgb('#E6EEFC', fg); g.lineWidth = 2.5; for (const v of [0.25, 0.5, 0.75]) { line(Pt(0, v), Pt(1, v)); line(Pt(v, 0), Pt(v, 1)); } }

      const lo = out(seg(3.8, 4.25)), lp = Pt(0, 0, 35);
      if (lo > 0) {
        const gc = [lp[0], lp[1] + 20];
        const gr = g.createRadialGradient(gc[0], gc[1], 0, gc[0], gc[1], 95);
        gr.addColorStop(0, rgb('#FFF3A0', 0.75 * lo)); gr.addColorStop(1, rgb('#FFF3A0', 0));
        g.fillStyle = gr; g.fillRect(gc[0] - 95, gc[1] - 95, 190, 190);
      }

      const loop = [[0, 0], [1, 0], [1, 1], [0, 1], [0, 0]];
      const d = io(seg(0.35, 1.75)) * 4;
      let tip = Pt(0, 0);
      g.beginPath(); g.moveTo(...tip);
      for (let i = 0; i < 4 && d > i; i++) {
        const f = Math.min(1, d - i), a = loop[i], bb = loop[i + 1];
        tip = Pt(a[0] + (bb[0] - a[0]) * f, a[1] + (bb[1] - a[1]) * f); g.lineTo(...tip);
      }
      g.strokeStyle = '#fff'; g.lineWidth = 6; g.stroke();

      const det = seg(1.55, 2) * (1 - seg(2.6, 3.1));
      if (det > 0) {
        g.strokeStyle = rgb('#FFFFFF', det); g.lineWidth = 3;
        const leaf = Pt(0.28, 0.55); line(Pt(0, 0.55), leaf);
        g.setLineDash([6, 6]); g.beginPath(); g.moveTo(...leaf);
        for (let i = 1; i <= 10; i++) { const a = i / 10 * Math.PI / 2; g.lineTo(...Pt(0.28 * Math.cos(a), 0.55 + 0.28 * Math.sin(a))); }
        g.stroke(); g.setLineDash([]);
        line(Pt(0.45, -0.025), Pt(0.8, -0.025)); line(Pt(0.45, 0.025), Pt(0.8, 0.025));
      }
      if (lo > 0) {
        g.strokeStyle = rgb('#FFF3A0', lo); g.lineWidth = 5; line(Pt(0, 0, h), Pt(0, 0));
        g.fillStyle = '#FFF08A'; g.beginPath(); g.arc(lp[0], lp[1], 20 * lo, 0, Math.PI * 2); g.fill();
      }

      const ca = out(seg(1.8, 2.3)), cb = out(seg(1.95, 2.45));
      const ua = 1.17, vb = 1.17, L = 0.06;
      if (ca > 0) {
        const v0 = 0.5 - 0.5 * ca, v1 = 0.5 + 0.5 * ca;
        cote(1, (1 - m) * 0.7, [Pt(ua, v0), Pt(ua, v1)], [[Pt(ua - L, v0), Pt(ua + L, v0)], [Pt(ua - L, v1), Pt(ua + L, v1)]],
          [[Pt(1.02, 0), Pt(ua + L, 0)], [Pt(1.02, 1), Pt(ua + L, 1)]], ca * (1 - m), Pt(1.32, 0.5), ca);
      }
      if (cb > 0 && m < 1) {
        const u0 = 0.5 - 0.5 * cb, u1 = 0.5 + 0.5 * cb;
        cote(1 - m, (1 - m) * 0.7, [Pt(u0, vb), Pt(u1, vb)], [[Pt(u0, vb - L), Pt(u0, vb + L)], [Pt(u1, vb - L), Pt(u1, vb + L)]],
          [[Pt(0, 1.02), Pt(0, vb + L)], [Pt(1, 1.02), Pt(1, vb + L)]], cb * (1 - m), Pt(0.5, 1.3), cb);
      }

      const pv = seg(0.25, 0.4) * (1 - seg(1.8, 2.05));
      if (pv > 0) {
        g.save(); g.globalAlpha = pv; g.translate(...tip); g.rotate(-35 * Math.PI / 180);
        g.fillStyle = '#F3D9A8'; poly([[0, 0], [-9, -26], [9, -26]]); g.fill();
        g.fillStyle = '#2B2F38'; poly([[0, 0], [-3, -9], [3, -9]]); g.fill();
        g.fillStyle = JAUNE; g.fillRect(-9, -150, 18, 124);
        g.fillStyle = '#E2B30C'; g.fillRect(-3, -150, 6, 124);
        g.fillStyle = '#C7CBD3'; g.fillRect(-9, -168, 18, 18);
        g.fillStyle = '#EF8AA0'; g.beginPath(); g.roundRect ? g.roundRect(-9, -186, 18, 18, 4) : g.rect(-9, -186, 18, 18); g.fill();
        g.restore();
      }
    }

    function frame(now) {
      if (done) return;
      t = Math.min((now - t0) / 1000, INTRO_MIN);
      const dpr = devicePixelRatio || 1, W = innerWidth, H = innerHeight;
      if (cv.width !== W * dpr || cv.height !== H * dpr) { cv.width = W * dpr; cv.height = H * dpr; }
      g.setTransform(dpr, 0, 0, dpr, 0, 0);
      g.fillStyle = '#141D33'; g.fillRect(0, 0, W, H);
      const bg = g.createRadialGradient(W / 2, H * 0.4, 0, W / 2, H * 0.4, Math.max(W, H) * 0.65);
      bg.addColorStop(0, '#22325A'); bg.addColorStop(0.45, '#1C2A48'); bg.addColorStop(1, '#141D33');
      g.fillStyle = bg; g.fillRect(0, 0, W, H);

      const sc = Math.min(W * 0.6 / VB.w, H * 0.56 / VB.h);
      const artH = VB.h * sc;
      const nameSize = Math.max(30, Math.min(64, VB.w * sc * 0.1));
      const subSize = Math.max(11, Math.min(14, nameSize * 0.22));
      const blockH = artH + nameSize + 8 + subSize * 1.4 + 20;
      const top = (H - blockH) / 2, artX = (W - VB.w * sc) / 2;
      const m = io(seg(2.6, 3.4));

      const gridA = seg(0, 0.5) * (1 - 0.6 * m);
      if (gridA > 0) {
        const step = 32 * sc, ox = artX - VB.x * sc, oy = top - VB.y * sc;
        g.strokeStyle = rgb('#5B7BC0', 0.35 * gridA); g.lineWidth = 1; g.beginPath();
        for (let x = ((ox % step) + step) % step; x < W; x += step) { g.moveTo(x, 0); g.lineTo(x, H); }
        for (let y = ((oy % step) + step) % step; y < H; y += step) { g.moveTo(0, y); g.lineTo(W, y); }
        g.stroke();
      }
      g.save(); g.translate(artX, top); g.scale(sc, sc); g.translate(-VB.x, -VB.y); art(m); g.restore();

      const n = out(seg(3.95, 4.6));
      let y = top + artH - nameSize * 0.1;
      g.textAlign = 'center'; g.textBaseline = 'top';
      g.font = `900 ${nameSize}px ui-sans-serif, -apple-system, "Segoe UI", sans-serif`;
      g.fillStyle = `rgba(255,255,255,${n})`;
      if ('letterSpacing' in g) g.letterSpacing = nameSize * 0.05 + 'px';
      g.fillText('Volum', W / 2, y + (1 - n) * 14);
      if ('letterSpacing' in g) g.letterSpacing = '0px';
      y += nameSize * 1.2 + 2;
      g.font = `${subSize}px ui-sans-serif, -apple-system, "Segoe UI", sans-serif`;
      g.fillStyle = `rgba(159,176,204,${out(seg(4.2, 4.8))})`;
      g.fillText('Plans, cotes et 3D' + (version ? ' · v' + version : ''), W / 2, y);
      y += subSize * 1.4 + 16;
      const barW = Math.min(160, W * 0.3);
      g.fillStyle = 'rgba(255,255,255,0.12)'; g.fillRect(W / 2 - barW / 2, y, barW, 2);
      g.fillStyle = JAUNE; g.fillRect(W / 2 - barW / 2, y, barW * clamp(t / INTRO_MIN), 2);

      if ((now - t0) / 1000 >= INTRO_MIN + 0.4) finish(); else requestAnimationFrame(frame);
    }
    requestAnimationFrame(frame);
  });
}
