import { Capacitor, SystemBars, SystemBarsStyle } from '@capacitor/core';
import { Directory, Encoding, Filesystem } from '@capacitor/filesystem';
import { Share } from '@capacitor/share';

/**
 * Differences entre le site et l'application iPhone / iPad (meme code, embarque par
 * Capacitor) : fichiers, barre d'etat et vocabulaire. Le reste de l'application n'a pas
 * a savoir ou elle tourne.
 */
export const isNativeApp = Capacitor.isNativePlatform();

const nav: (Navigator & { standalone?: boolean }) | undefined = typeof navigator === 'undefined' ? undefined : navigator;

/** iPhone ou iPad (un iPad recent se presente comme un Mac, mais avec un ecran tactile). */
export const isAppleMobile = !!nav && (/iPad|iPhone|iPod/.test(nav.userAgent)
  || (/Macintosh/.test(nav.userAgent) && nav.maxTouchPoints > 1));

/** Ouverte depuis son icone (application iOS, ou site ajoute a l'ecran d'accueil). */
export const isInstalled = isNativeApp || nav?.standalone === true
  || (typeof window !== 'undefined' && window.matchMedia?.('(display-mode: standalone)').matches === true);

/** « dans ce navigateur » / « sur cet appareil », selon l'endroit ou vivent les donnees. */
export const HERE = isInstalled ? 'sur cet appareil' : 'dans ce navigateur';
export const OF_HERE = isInstalled ? 'de cet appareil' : 'de ce navigateur';

/** Sur iPhone et iPad, un fichier passe par la feuille de partage (Fichiers, AirDrop, Mail…). */
export const SAVE_BACKUP_LABEL = isAppleMobile ? 'Enregistrer une sauvegarde chiffrée…' : 'Télécharger une sauvegarde chiffrée';

function isCancel(e: unknown): boolean {
  return e instanceof Error && (e.name === 'AbortError' || /cancel/i.test(e.message));
}

/** Remet un fichier texte a l'utilisateur : partage sur iPhone / iPad, telechargement ailleurs. */
export async function saveFile(fileName: string, content: string, type: string): Promise<void> {
  if (isNativeApp) {
    const { uri } = await Filesystem.writeFile({ path: fileName, data: content, directory: Directory.Cache,
      encoding: Encoding.UTF8 });
    try {
      await Share.share({ files: [uri] });
    } catch (e) {
      if (!isCancel(e)) {
        throw e;
      }
    } finally {
      await Filesystem.deleteFile({ path: fileName, directory: Directory.Cache });
    }
    return;
  }
  if (isAppleMobile && navigator.canShare) {
    const file = new File([content], fileName, { type: type.split(';')[0] });
    if (navigator.canShare({ files: [file] })) {
      try {
        await navigator.share({ files: [file] });
        return;
      } catch (e) {
        if (isCancel(e)) {
          return;
        }
        // partage refuse par le navigateur : telechargement ordinaire ci-dessous
      }
    }
  }
  const url = URL.createObjectURL(new Blob([content], { type }));
  const a = document.createElement('a');
  a.href = url;
  a.download = fileName;
  document.body.appendChild(a);
  a.click();
  a.remove();
  window.setTimeout(() => URL.revokeObjectURL(url), 1000);
}

/**
 * Fait choisir un fichier. Le champ est attache a la page : sinon Safari peut l'oublier
 * pendant que l'application Fichiers est ouverte, et le choix resterait sans effet.
 */
export function pickFile(accept: string, onPicked: (file: File) => void): void {
  document.getElementById('file-picker')?.remove();
  const input = document.createElement('input');
  input.id = 'file-picker';
  input.type = 'file';
  input.accept = accept;
  input.hidden = true;
  input.onchange = () => {
    const file = input.files?.[0];
    input.remove();
    if (file) {
      onPicked(file);
    }
  };
  document.body.appendChild(input);
  input.click();
}

/** Heure et batterie lisibles sur le theme de l'application, meme s'il differe de celui du systeme. */
export function applySystemBars(light: boolean): void {
  document.querySelector('meta[name="theme-color"]')?.setAttribute('content', light ? '#f6f3ee' : '#12161f');
  if (isNativeApp) {
    SystemBars.setStyle({ style: light ? SystemBarsStyle.Light : SystemBarsStyle.Dark })
      .catch((e: unknown) => console.warn('Barre d\'état', e));
  }
}
