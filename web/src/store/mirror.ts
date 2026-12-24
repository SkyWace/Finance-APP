import { Directory, Encoding, Filesystem } from '@capacitor/filesystem';
import { isNativeApp } from '../platform';

/**
 * Copie de secours automatique, application iPhone / iPad seulement.
 *
 * iOS peut effacer le stockage web d'une application quand l'appareil manque de place. A
 * chaque enregistrement, la sauvegarde CHIFFREE du profil (la meme que celle des
 * Parametres) est donc aussi ecrite dans le dossier de l'application, visible dans
 * Fichiers > Sur mon iPhone / iPad > FinanceApp et inclus dans la sauvegarde de l'appareil.
 */
const PREFIX = 'FinanceApp-sauvegarde-';
const directory = Directory.Documents;

let report: (error: string | undefined) => void = () => {};

/** Un echec n'annule pas l'enregistrement principal, mais il est signale a l'ecran. */
export function onMirrorStatus(listener: (error: string | undefined) => void): void {
  report = listener;
}

const fileOf = (id: string) => `${PREFIX}${id}.json`;

export async function writeMirror(id: string, backup: string): Promise<void> {
  if (!isNativeApp) {
    return;
  }
  try {
    await Filesystem.writeFile({ path: fileOf(id), data: backup, directory, encoding: Encoding.UTF8 });
    report(undefined);
  } catch (e) {
    report(e instanceof Error ? e.message : String(e));
  }
}

async function names(): Promise<string[]> {
  const { files } = await Filesystem.readdir({ path: '', directory });
  return files.map((f) => f.name).filter((n) => n.startsWith(PREFIX) && n.endsWith('.json'));
}

export async function removeMirror(id: string): Promise<void> {
  if (isNativeApp && (await names()).includes(fileOf(id))) {
    await Filesystem.deleteFile({ path: fileOf(id), directory });
  }
}

export async function readMirrors(): Promise<string[]> {
  if (!isNativeApp) {
    return [];
  }
  return Promise.all((await names()).map(async (path) =>
    String((await Filesystem.readFile({ path, directory, encoding: Encoding.UTF8 })).data)));
}
