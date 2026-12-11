// Images d'une vidéo (v1.40) : claude.ai ne lit pas les vidéos. Volum tire 8 images réparties sur toute la vidéo
// et les range en 2 planches de 4 (numérotées), à glisser dans la conversation avec l'IA.
// Même idée sur Mac : Sources/VideoFrames.swift.

const seek = (v, t) => new Promise((res, rej) => {
  const done = () => { v.removeEventListener('seeked', done); res(); };
  v.addEventListener('seeked', done); v.addEventListener('error', rej, { once: true });
  v.currentTime = t;
});

/** Rend `count` images (canvas) prises à intervalles réguliers, en évitant le tout début et la toute fin. */
export async function frames(file, count = 8) {
  const url = URL.createObjectURL(file);
  const v = document.createElement('video');
  v.muted = true; v.playsInline = true; v.preload = 'auto'; v.src = url;
  try {
    await new Promise((res, rej) => { v.onloadedmetadata = res; v.onerror = () => rej(new Error('video')); });
    const d = v.duration;
    if (!Number.isFinite(d) || d <= 0 || !v.videoWidth) throw new Error('video');
    const out = [];
    const k = Math.min(1, 960 / v.videoWidth);
    for (let i = 0; i < count; i++) {
      await seek(v, d * (i + 0.5) / count);
      const c = document.createElement('canvas');
      c.width = Math.round(v.videoWidth * k); c.height = Math.round(v.videoHeight * k);
      c.getContext('2d').drawImage(v, 0, 0, c.width, c.height);
      out.push(c);
    }
    return out;
  } finally { URL.revokeObjectURL(url); }
}

/** Planches de 4 images (2 × 2), numérotées 1, 2, 3…, en JPEG. */
export async function sheets(canvases, perSheet = 4) {
  const blobs = [];
  for (let s = 0; s < canvases.length; s += perSheet) {
    const part = canvases.slice(s, s + perSheet);
    const w = part[0].width, h = part[0].height, cols = 2, rows = Math.ceil(part.length / cols);
    const c = document.createElement('canvas'); c.width = w * cols; c.height = h * rows;
    const g = c.getContext('2d'); g.fillStyle = '#fff'; g.fillRect(0, 0, c.width, c.height);
    part.forEach((f, i) => {
      const x = (i % cols) * w, y = Math.floor(i / cols) * h;
      g.drawImage(f, x, y, w, h);
      const r = Math.max(18, Math.round(w / 22));
      g.fillStyle = 'rgba(0,0,0,.65)'; g.beginPath(); g.arc(x + r + 10, y + r + 10, r, 0, Math.PI * 2); g.fill();
      g.fillStyle = '#fff'; g.font = `600 ${Math.round(r * 1.1)}px -apple-system, "Segoe UI", sans-serif`; g.textAlign = 'center'; g.textBaseline = 'middle';
      g.fillText(String(s + i + 1), x + r + 10, y + r + 11);
    });
    blobs.push(await new Promise((res) => c.toBlob(res, 'image/jpeg', 0.85)));
  }
  return blobs;
}
