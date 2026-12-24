import 'fake-indexeddb/auto';
import { beforeEach, describe, expect, it, vi } from 'vitest';

/** Application iPhone / iPad : systeme de fichiers simule. */
const files = new Map<string, string>();
let failWrites = false;
vi.mock('../platform', () => ({ isNativeApp: true }));
vi.mock('@capacitor/filesystem', () => ({
  Directory: { Documents: 'DOCUMENTS' },
  Encoding: { UTF8: 'utf8' },
  Filesystem: {
    writeFile: async ({ path, data }: { path: string; data: string }) => {
      if (failWrites) {
        throw new Error('Plus de place');
      }
      files.set(path, data);
    },
    readdir: async () => ({ files: [...files.keys()].map((name) => ({ name })) }),
    readFile: async ({ path }: { path: string }) => ({ data: files.get(path) }),
    deleteFile: async ({ path }: { path: string }) => void files.delete(path),
  },
}));

const vault = await import('./vault');
const { onMirrorStatus } = await import('./mirror');
const PW = 'mot de passe long';

/** iOS efface le stockage web de l'application. */
const evict = () => new Promise<void>((resolve, reject) => {
  const req = indexedDB.deleteDatabase('financeapp');
  req.onsuccess = () => resolve();
  req.onerror = () => reject(req.error);
});

describe('copie de secours (application iPhone / iPad)', () => {
  beforeEach(async () => {
    files.clear();
    failWrites = false;
    await evict();
  });

  it('retrouve les dernières données après effacement du stockage, sans rien écrire en clair', async () => {
    const { vault: v } = await vault.createProfile('Alice', PW, { secret: 'initial' });
    await vault.save(v, { secret: 'loyer-934' });
    expect([...files.values()].join()).not.toContain('loyer-934');
    await evict();
    await vault.restoreFromMirrors();
    expect((await vault.listProfiles()).map((p) => p.name)).toEqual(['Alice']);
    expect((await vault.unlock<{ secret: string }>(v.id, PW)).data.secret).toBe('loyer-934');
  });

  it('un profil supprimé ne revient pas', async () => {
    const { vault: v } = await vault.createProfile('Alice', PW, {});
    await vault.deleteProfile(v.id, PW);
    expect(files.size).toBe(0);
    await vault.restoreFromMirrors();
    expect(await vault.listProfiles()).toEqual([]);
  });

  it("une copie illisible n'empêche pas de reprendre les autres", async () => {
    await vault.createProfile('Alice', PW, {});
    files.set('FinanceApp-sauvegarde-0.json', '{tronqué');
    await evict();
    vi.spyOn(console, 'warn').mockImplementationOnce(() => {});
    await vault.restoreFromMirrors();
    expect((await vault.listProfiles()).map((p) => p.name)).toEqual(['Alice']);
  });

  it("un échec de copie est signalé sans perdre l'enregistrement", async () => {
    const errors: (string | undefined)[] = [];
    onMirrorStatus((e) => errors.push(e));
    const { vault: v } = await vault.createProfile('Alice', PW, { n: 1 });
    failWrites = true;
    await vault.save(v, { n: 2 });
    expect(errors).toEqual([undefined, 'Plus de place']);
    expect((await vault.unlock<{ n: number }>(v.id, PW)).data.n).toBe(2);
  });
});
