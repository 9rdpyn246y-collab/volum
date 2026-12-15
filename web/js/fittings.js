// Prises et interrupteurs en 3D selon leur type (v1.59) : même code que Sources/Fittings.swift sur Mac.
// Le type est le symbole électrique choisi (`symbol`, voir symbols.js) : prise double, USB, étanche, variateur, va-et-vient…
// Chaque morceau est dans le repère de l'appareil : u le long du mur (cm, depuis le centre), v en hauteur (cm, depuis le centre),
// out = distance du milieu du morceau à la face du mur (cm) ; w, h, d = largeur, hauteur, épaisseur (cm).
// shape : 'box' ou 'cyl' (cylindre tourné vers la pièce : w = diamètre) ; mat : 'plate' (finition), 'key' (touche, un peu plus claire ou foncée),
// 'insert' (gris clair), 'dark', 'grey', 'metal', 'led'.
import { symbolOf } from './symbols.js';

/** Nom du type pour le titre du panneau : « Prise double 2P+T », « Variateur »… */
export const fittingName = (i) => symbolOf(i)?.name || (i.kind === 'outlet' ? 'Prise' : 'Interrupteur');

export function fittingParts(i) {
  const id = symbolOf(i)?.id || (i.kind === 'outlet' ? 'prise' : 'interrupteur');
  const out = [], P = (shape, u, v, w, h, d, mat, o = null) => out.push({ shape, u, v, w, h, d, out: o ?? d / 2, mat });
  const plate = (w = 8, h = 8) => P('box', 0, 0, w, h, 1.2, 'plate');
  const socket = (u = 0) => { P('cyl', u, 0, 4.6, 4.6, 0.5, 'insert', 1.35); for (const dx of [-1, 1]) P('cyl', u + dx * 0.95, 0, 0.55, 0.55, 0.3, 'dark', 1.55); };
  const rocker = (u = 0, w = 4.8) => P('box', u, 0, w, 4.8, 0.7, 'key', 1.55);
  switch (id) {
    case 'prise-double': plate(15, 8); socket(-3.6); socket(3.6); break;
    case 'prise-commandee': plate(); socket(); P('cyl', 0, 3, 0.6, 0.6, 0.3, 'led', 1.4); break;
    case 'prise-etanche': P('box', 0, 0, 9, 9.5, 2.6, 'grey'); P('box', 0, 0.3, 7.4, 7.6, 1, 'grey', 3.1); P('box', 0, 4.2, 4, 0.8, 0.6, 'dark', 3); break;
    case 'usb': plate(); for (const dx of [-1.4, 1.4]) P('box', dx, 0, 0.8, 1.4, 0.3, 'dark', 1.35); P('box', 0, 0, 5, 3.4, 0.4, 'key', 1.3); break;
    case 'rj45': plate(); P('box', 0, 0, 1.7, 1.5, 0.4, 'dark', 1.4); break;
    case 'tv': plate(); P('cyl', 0, 0, 1.6, 1.6, 0.8, 'metal', 1.6); P('cyl', 0, 0, 0.4, 0.4, 0.3, 'dark', 2.05); break;
    case 'plaque': case 'chauffe-eau': case 'radiateur': case 'volet': case 'vmc':
      // sortie de câble (pas de prise) : plaque + presse-étoupe
      plate(); P('cyl', 0, -1.5, 1.8, 1.8, 0.8, 'dark', 1.6); break;
    // v1.60
    case 'prise-triple': plate(22, 8); socket(-7); socket(0); socket(7); break;
    case 'prise-usbc': plate(); socket(); P('box', 0, -3.1, 1.2, 0.5, 0.3, 'dark', 1.35); break;
    case 'prise-sol': P('box', 0, 0, 12, 12, 1, 'metal'); P('box', 0, 0, 9, 9, 0.4, 'grey', 1.2); socket(); break;
    case 'prise-rasoir': plate(8, 11); P('box', 0, 1, 3.4, 1.4, 0.5, 'dark', 1.45); P('box', 0, -3, 4, 1, 0.3, 'key', 1.35); break;
    case 'prise-exterieure': P('box', 0, 0, 9, 9.5, 3, 'grey'); P('box', 0, 0.3, 7.4, 7.6, 1, 'dark', 3.5); P('box', 0, 4.2, 4, 0.8, 0.6, 'grey', 3.3); break;
    case 'hdmi': case 'fibre': plate(); P('box', 0, 0, 2.2, 1, 0.4, 'dark', 1.4); break;
    case 'seche-serviettes': case 'climatisation': case 'hotte': case 'pompe-chaleur':
      plate(); P('cyl', 0, -1.5, 1.8, 1.8, 0.8, 'dark', 1.6); break;
    case 'interphone': P('box', 0, 0, 10, 18, 2.4, 'plate'); P('box', 0, 3, 7, 5, 0.3, 'dark', 2.5); P('cyl', 0, -4, 2.4, 2.4, 0.6, 'key', 2.7); break;
    case 'commande-volet': plate(); P('box', 0, 1.3, 4.8, 2.3, 0.7, 'key', 1.55); P('box', 0, -1.3, 4.8, 2.3, 0.7, 'key', 1.55); break;
    case 'thermostat': P('box', 0, 0, 8.5, 8.5, 2, 'plate'); P('box', 0, 0.8, 5.5, 3, 0.3, 'dark', 2.15); P('box', 0, -2.6, 2, 0.8, 0.3, 'key', 2.15); break;
    case 'interrupteur-carte': plate(); rocker(); P('cyl', 0, -1.6, 0.6, 0.6, 0.3, 'led', 2); break;
    case 'borne-ve': P('box', 0, 0, 22, 32, 12, 'grey'); P('box', 0, 6, 14, 8, 0.4, 'dark', 12.2); P('cyl', 0, -7, 6, 6, 2, 'dark', 13); P('box', 0, 12, 6, 0.8, 0.3, 'led', 12.1); break;
    case 'alarme': P('box', 0, 0, 10, 13, 2.2, 'plate'); P('box', 0, 2.5, 7, 3.5, 0.3, 'dark', 2.3); for (let r = 0; r < 3; r++) for (let c = -1; c <= 1; c++) P('box', c * 2.2, -1.5 - r * 1.9, 1.5, 1.2, 0.4, 'key', 2.4); break;
    case 'sonnette': case 'poussoir': plate(); P('cyl', 0, 0, 3.4, 3.4, 0.8, 'key', 1.6); break;
    case 'double': plate(); rocker(-1.3, 2.4); rocker(1.3, 2.4); break;
    case 'va-et-vient': plate(); rocker(); P('box', 0, 1.6, 1.4, 0.25, 0.2, 'dark', 1.95); P('box', 0, -1.6, 1.4, 0.25, 0.2, 'dark', 1.95); break;
    case 'variateur': plate(); P('cyl', 0, 0, 3.6, 3.6, 1.6, 'key', 2); P('box', 0, 1.2, 0.3, 1, 0.2, 'dark', 2.85); break;
    case 'detecteur': plate(); P('cyl', 0, 0.8, 5, 5, 1.4, 'key', 1.8); P('cyl', 0, 0.8, 3.2, 3.2, 0.6, 'dark', 2.7); break;
    case 'telerupteur': plate(); P('cyl', 0, 0, 3.4, 3.4, 0.8, 'key', 1.6); break;
    default:
      plate();
      if (i.kind === 'outlet') socket(); else rocker();
  }
  return out;
}
