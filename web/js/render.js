// render.js — v1.25 : rendus de présentation depuis la 3D : image HD, panorama 360° (avec les infos 360 lues par
// Facebook, Google Photos, Kuula…), vidéo du tour du bâtiment, et visite en réalité virtuelle (WebXR, casque).
// Même idée que l'app Mac (Sources/Render.swift).
import * as THREE from 'three';
import { RoomEnvironment } from '../vendor/RoomEnvironment.js';
import { bounds } from './model.js';

let envTex = null;
/** Pendant un rendu : reflets doux d'une pièce lumineuse (environnement), ombres plus fines. */
function realistic(s, fn) {
  const r = s.renderer, sc = s.scene;
  if (!envTex) { const pm = new THREE.PMREMGenerator(r); envTex = pm.fromScene(new RoomEnvironment(), 0.04).texture; pm.dispose(); }
  const prev = { env: sc.environment, ei: sc.environmentIntensity, pr: r.getPixelRatio(), aspect: s.camera.aspect };
  const shadows = [];
  sc.traverse((o) => { if (o.isLight && o.castShadow && o.shadow) { shadows.push([o, o.shadow.mapSize.x]); o.shadow.mapSize.set(4096, 4096); o.shadow.map?.dispose(); o.shadow.map = null; } });
  sc.environment = envTex; sc.environmentIntensity = 0.35;
  s.forceLight = true; s.applyHour?.(); // v1.35 : les rendus gardent le ciel clair, même en mode sombre
  try { return fn(); } finally {
    s.forceLight = false; s.applyHour?.();
    sc.environment = prev.env; sc.environmentIntensity = prev.ei ?? 1;
    for (const [o, sz] of shadows) { o.shadow.mapSize.set(sz, sz); o.shadow.map?.dispose(); o.shadow.map = null; }
    r.setPixelRatio(prev.pr); s.camera.aspect = prev.aspect; s.camera.updateProjectionMatrix(); s.resize();
  }
}

/** Vue d'ensemble : la caméra avait reculé pour une vue étroite ; pour une image large on la rapproche (même angle). */
function refit(s, aspect) {
  if (s.walking) return () => {};
  const k = (a) => Math.max(1, 1.25 / (a || 1));
  const cam = s.camera, t = s.controls.target, old = cam.position.clone();
  const f = k(aspect) / k(cam.aspect);
  cam.position.copy(t.clone().add(old.clone().sub(t).multiplyScalar(f)));
  cam.lookAt(t);
  return () => { cam.position.copy(old); cam.lookAt(t); };
}

/** Image HD de la vue 3D telle qu'elle est (PNG). */
export function imageHD(s, w = 3840, h = 2160) {
  return realistic(s, () => {
    const r = s.renderer, back = refit(s, w / h);
    r.setPixelRatio(1); r.setSize(w, h, false);
    s.camera.aspect = w / h; s.camera.updateProjectionMatrix();
    r.render(s.scene, s.camera);
    back();
    return r.domElement.toDataURL('image/png');
  });
}

/** Point de vue du panorama : l'œil du visiteur en visite, sinon le milieu du plan à 1,60 m. */
export function panoramaPoint(s, plan) {
  if (s.walking) return s.camera.position.clone();
  const b = bounds(plan);
  return b ? new THREE.Vector3((b.min.x + b.max.x) / 200, 1.6, (b.min.y + b.max.y) / 200) : new THREE.Vector3(0, 1.6, 0);
}

/** Panorama 360° équirectangulaire (JPEG 2:1 avec les métadonnées GPano). Rend un Blob. */
export async function panorama360(s, plan, w = 4096) {
  const h = w / 2;
  const url = realistic(s, () => {
    const r = s.renderer;
    const target = new THREE.WebGLCubeRenderTarget(Math.min(2048, w / 2), { type: THREE.HalfFloatType });
    const cc = new THREE.CubeCamera(0.05, 500, target);
    cc.position.copy(panoramaPoint(s, plan));
    s.scene.add(cc); cc.update(r, s.scene); s.scene.remove(cc);
    // la sphère dépliée : chaque pixel (longitude, latitude) lit la bonne direction du cube
    const mat = new THREE.ShaderMaterial({
      uniforms: { map: { value: target.texture } },
      vertexShader: 'varying vec2 vUv; void main(){ vUv = uv; gl_Position = vec4(position.xy, 0.0, 1.0); }',
      fragmentShader: `varying vec2 vUv; uniform samplerCube map;
        void main(){
          float lon = (vUv.x - 0.5) * 6.28318530718, lat = (vUv.y - 0.5) * 3.14159265359;
          vec3 dir = vec3(cos(lat) * sin(lon), sin(lat), -cos(lat) * cos(lon));
          gl_FragColor = textureCube(map, dir);
          #include <tonemapping_fragment>
          #include <colorspace_fragment>
        }`,
      toneMapped: true, depthTest: false, depthWrite: false,
    });
    const quad = new THREE.Mesh(new THREE.PlaneGeometry(2, 2), mat);
    const sc = new THREE.Scene(); sc.add(quad);
    r.setPixelRatio(1); r.setSize(w, h, false);
    r.render(sc, new THREE.OrthographicCamera(-1, 1, 1, -1, 0, 1));
    const out = r.domElement.toDataURL('image/jpeg', 0.92);
    target.dispose(); mat.dispose(); quad.geometry.dispose();
    return out;
  });
  const bytes = Uint8Array.from(atob(url.split(',')[1]), (c) => c.charCodeAt(0));
  return new Blob([addPanoXMP(bytes, w, h)], { type: 'image/jpeg' });
}

/** Ajoute le bloc XMP « GPano » qui dit aux visionneuses que la photo est un panorama 360°. */
export function addPanoXMP(jpeg, w, h) {
  const xmp = '<?xpacket begin="﻿" id="W5M0MpCehiHzreSzNTczkc9d"?><x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">'
    + `<rdf:Description rdf:about="" xmlns:GPano="http://ns.google.com/photos/1.0/panorama/" GPano:ProjectionType="equirectangular" GPano:UsePanoramaViewer="True" GPano:FullPanoWidthPixels="${w}" GPano:FullPanoHeightPixels="${h}" GPano:CroppedAreaImageWidthPixels="${w}" GPano:CroppedAreaImageHeightPixels="${h}" GPano:CroppedAreaLeftPixels="0" GPano:CroppedAreaTopPixels="0" GPano:InitialViewHeadingDegrees="180"/>`
    + '</rdf:RDF></x:xmpmeta><?xpacket end="w"?>';
  const head = new TextEncoder().encode('http://ns.adobe.com/xap/1.0/\0'), body = new TextEncoder().encode(xmp);
  const len = 2 + head.length + body.length;
  const seg = new Uint8Array(4 + head.length + body.length);
  seg.set([0xFF, 0xE1, len >> 8, len & 0xFF]); seg.set(head, 4); seg.set(body, 4 + head.length);
  // après SOI et le bloc JFIF (APP0) s'il y en a un
  let at = 2;
  if (jpeg[2] === 0xFF && jpeg[3] === 0xE0) at = 4 + ((jpeg[4] << 8) | jpeg[5]);
  const out = new Uint8Array(jpeg.length + seg.length);
  out.set(jpeg.subarray(0, at)); out.set(seg, at); out.set(jpeg.subarray(at), at + seg.length);
  return out;
}

/** Vidéo du tour : la caméra fait un tour complet autour du bâtiment (10 s, 1920 × 1080). Rend { blob, ext }. */
export async function orbitVideo(s, opts = {}) {
  s.forceLight = true; s.applyHour?.();
  try { return await orbitVideoRaw(s, opts); } finally { s.forceLight = false; s.applyHour?.(); }
}
async function orbitVideoRaw(s, { seconds = 10, w = 1920, h = 1080, onProgress } = {}) {
  const r = s.renderer, cv = r.domElement;
  if (!cv.captureStream || typeof MediaRecorder === 'undefined') throw new Error('Ce navigateur ne sait pas enregistrer de vidéo.');
  const types = ['video/mp4;codecs=avc1', 'video/mp4', 'video/webm;codecs=vp9', 'video/webm'];
  const mime = types.find((t) => MediaRecorder.isTypeSupported(t)) || '';
  const cam = s.camera, target = s.controls.target.clone();
  const start = cam.position.clone(), back = refit(s, w / h), off = cam.position.clone().sub(target);
  const radius = Math.hypot(off.x, off.z), height = off.y, a0 = Math.atan2(off.z, off.x);
  const prev = { pr: r.getPixelRatio(), aspect: cam.aspect, auto: s.controls.enabled };
  s.controls.enabled = false;
  r.setPixelRatio(1); r.setSize(w, h, false); cam.aspect = w / h; cam.updateProjectionMatrix();
  const stream = cv.captureStream(30);
  const rec = new MediaRecorder(stream, { mimeType: mime || undefined, videoBitsPerSecond: 12e6 });
  const chunks = []; rec.ondataavailable = (e) => { if (e.data.size) chunks.push(e.data); };
  const done = new Promise((res) => { rec.onstop = res; });
  rec.start(250);
  const t0 = performance.now();
  await new Promise((res) => {
    const frame = () => {
      const k = Math.min((performance.now() - t0) / (seconds * 1000), 1), a = a0 + k * Math.PI * 2;
      cam.position.set(target.x + Math.cos(a) * radius, target.y + height, target.z + Math.sin(a) * radius);
      cam.lookAt(target); r.render(s.scene, cam);
      onProgress?.(k);
      if (k < 1) requestAnimationFrame(frame); else res();
    };
    requestAnimationFrame(frame);
  });
  rec.stop(); await done;
  back(); cam.position.copy(start); cam.lookAt(target);
  r.setPixelRatio(prev.pr); cam.aspect = prev.aspect; cam.updateProjectionMatrix(); s.controls.enabled = prev.auto; s.resize();
  const type = rec.mimeType || mime || 'video/webm';
  return { blob: new Blob(chunks, { type }), ext: type.includes('mp4') ? 'mp4' : 'webm' };
}

/** Le casque (Meta Quest, Apple Vision Pro…) sait-il ouvrir la visite en réalité virtuelle ? */
export async function vrSupported() {
  try { return !!(navigator.xr && await navigator.xr.isSessionSupported('immersive-vr')); } catch { return false; }
}

/** Visite en réalité virtuelle : on se tient debout au milieu du plan (ou là où est le visiteur), à taille réelle. */
export async function startVR(s, plan) {
  const r = s.renderer;
  const session = await navigator.xr.requestSession('immersive-vr', { optionalFeatures: ['local-floor'] });
  const p = panoramaPoint(s, plan);
  const dolly = new THREE.Group(); dolly.position.set(p.x, 0, p.z);
  const cam = s.camera, parent = cam.parent;
  s.scene.add(dolly); dolly.add(cam);
  r.xr.enabled = true; r.xr.setReferenceSpaceType('local-floor');
  await r.xr.setSession(session);
  r.setAnimationLoop(() => r.render(s.scene, cam));
  session.addEventListener('end', () => {
    r.setAnimationLoop(null); r.xr.enabled = false;
    dolly.remove(cam); if (parent) parent.add(cam); s.scene.remove(dolly);
    s.resize();
  });
}
