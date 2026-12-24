import 'fake-indexeddb/auto';
import { readFileSync } from 'node:fs';
import { expect, it } from 'vitest';
import { upgradeData } from '../domain/defaults';
import { balances } from '../domain/ledger';
import { categoryPath } from '../domain/operations';
import type { FinanceData } from '../domain/types';
import { availableFor } from '../domain/views';
import { importBackup, unlock } from './vault';

/** Fichier ecrit par l'application iPhone / iPad (ios/FinanceCore, testBackupForWeb). */
it("ouvre une sauvegarde de l'application iPhone / iPad, mêmes résultats", async () => {
  const text = readFileSync(new URL('./fixtures/swift-backup.json', import.meta.url), 'utf8');
  const profile = await importBackup(text);
  const data = upgradeData((await unlock<FinanceData>(profile.id, "Saisies de l'iPhone é 2026")).data);
  expect(data.accounts.map((a) => balances(data).get(a.id))).toEqual([94_680, 5_000]);
  expect(availableFor(data, '2026-10-01', 'END_OF_MONTH').result.available).toBe(-1_320);
  // `null` et non absent : le site en depend pour l'arbre des categories
  expect(data.categories.filter((c) => c.parentId === null)).toHaveLength(10);
  expect(data.transactions[0].categoryId).toBeNull();
  expect(categoryPath(data, data.budgets[0].categoryId)).toBe('Alimentation');
});
