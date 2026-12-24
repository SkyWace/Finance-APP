import { useCallback, useEffect, useState } from 'react';
import type { TransactionType } from '../domain/types';
import { HERE } from '../platform';
import { lock, mutate, useData, useSession } from '../store/session';
import { TransactionDialog } from './components/dialogs';
import { NavContext, type PageId } from './nav';
import { AccountsPage } from './pages/AccountsPage';
import { AvailablePage } from './pages/AvailablePage';
import { BudgetsPage } from './pages/BudgetsPage';
import { CategoriesPage } from './pages/CategoriesPage';
import { DashboardPage } from './pages/DashboardPage';
import { ForecastPage } from './pages/ForecastPage';
import { GoalsPage } from './pages/GoalsPage';
import { RecurringPage } from './pages/RecurringPage';
import { SettingsPage } from './pages/SettingsPage';
import { TransactionsPage } from './pages/TransactionsPage';
import { UpcomingPage } from './pages/UpcomingPage';
import { isLight, setTheme } from './theme';

const PAGES: { id: PageId; icon: string; label: string }[] = [
  { id: 'dashboard', icon: '◉', label: 'Tableau de bord' },
  { id: 'accounts', icon: '▣', label: 'Comptes' },
  { id: 'transactions', icon: '≡', label: 'Transactions' },
  { id: 'upcoming', icon: '◷', label: 'À venir' },
  { id: 'available', icon: '◎', label: 'Disponible réel' },
  { id: 'forecast', icon: '↗\uFE0E', label: 'Prévisions' },
  { id: 'recurring', icon: '↻', label: 'Récurrences' },
  { id: 'budgets', icon: '▤', label: 'Budgets' },
  { id: 'goals', icon: '⚑', label: "Objectifs d'épargne" },
  { id: 'categories', icon: '▦', label: 'Catégories' },
  { id: 'settings', icon: '⚙\uFE0E', label: 'Paramètres' },
];

/** Telephone : barre du bas, a portee de pouce ; les autres ecrans sont dans « Plus ». */
const TABS_LEFT: { id: PageId; icon: string; label: string }[] = [
  { id: 'dashboard', icon: '◉', label: 'Accueil' },
  { id: 'transactions', icon: '≡', label: 'Opérations' },
];
const TAB_RIGHT: { id: PageId; icon: string; label: string } = { id: 'upcoming', icon: '◷', label: 'À venir' };

function pageFromHash(): PageId {
  const id = window.location.hash.replace(/^#\/?/, '');
  return PAGES.some((p) => p.id === id) ? (id as PageId) : 'dashboard';
}

/** Verrouillage apres N minutes sans activite (souris, clavier, toucher). */
function useAutoLock(minutes: number) {
  useEffect(() => {
    if (minutes <= 0) {
      return undefined;
    }
    let last = Date.now();
    const expired = () => {
      if (Date.now() - last <= minutes * 60_000) {
        return false;
      }
      void lock();
      return true;
    };
    // iOS suspend l'application en arriere-plan : le delai se verifie des le retour, et avant
    // de compter un geste comme une activite (sinon le premier toucher annulerait le verrouillage).
    const touch = () => {
      if (!expired()) {
        last = Date.now();
      }
    };
    const onVisible = () => {
      if (document.visibilityState === 'visible') {
        expired();
      }
    };
    document.addEventListener('visibilitychange', onVisible);
    const events = ['pointerdown', 'keydown', 'wheel', 'touchstart', 'mousemove'];
    events.forEach((e) => window.addEventListener(e, touch, { passive: true }));
    const timer = window.setInterval(expired, 10_000);
    return () => {
      document.removeEventListener('visibilitychange', onVisible);
      events.forEach((e) => window.removeEventListener(e, touch));
      window.clearInterval(timer);
    };
  }, [minutes]);
}

export function Shell() {
  const data = useData();
  const session = useSession();
  const [page, setPage] = useState<PageId>(pageFromHash());
  const [menuOpen, setMenuOpen] = useState(false);
  const [newOp, setNewOp] = useState<TransactionType | null>(null);
  const [light, setLight] = useState(isLight());
  useAutoLock(data.settings.autoLockMinutes);

  useEffect(() => {
    const onHash = () => setPage(pageFromHash());
    window.addEventListener('hashchange', onHash);
    return () => window.removeEventListener('hashchange', onHash);
  }, []);
  // Enregistrement en cours a la fermeture de l'onglet : le navigateur demande confirmation.
  useEffect(() => {
    const onLeave = (e: BeforeUnloadEvent) => {
      if (session.saving) {
        e.preventDefault();
      }
    };
    window.addEventListener('beforeunload', onLeave);
    return () => window.removeEventListener('beforeunload', onLeave);
  }, [session.saving]);

  const go = useCallback((id: PageId) => {
    window.location.hash = `/${id}`;
    setPage(id);
    setMenuOpen(false);
  }, []);
  const newOperation = useCallback((type?: TransactionType) => setNewOp(type ?? 'EXPENSE'), []);
  const current = PAGES.find((p) => p.id === page)!;
  const privacy = data.settings.privacy;
  const inTabs = page === TAB_RIGHT.id || TABS_LEFT.some((t) => t.id === page);
  const tab = (t: typeof TAB_RIGHT) => (
    <button key={t.id} aria-current={t.id === page ? 'page' : undefined} className={t.id === page && !menuOpen ? 'active' : ''}
      onClick={() => go(t.id)}><span className="icon" aria-hidden="true">{t.icon}</span>{t.label}</button>
  );

  return (
    <NavContext.Provider value={{ go, newOperation }}>
      <div className={`app${menuOpen ? ' menu-open' : ''}`}>
        <nav className="sidebar" aria-label="Menu principal">
          <div className="brand">FinanceApp</div>
          <div className="tagline">Finances personnelles</div>
          <div className="nav">
            {PAGES.map((p) => (
              <button key={p.id} aria-current={p.id === page ? 'page' : undefined} onClick={() => go(p.id)}>
                <span className="icon" aria-hidden="true">{p.icon}</span>{p.label}
              </button>
            ))}
          </div>
          <div className="sidebar-footer">● Données {HERE} · chiffrées</div>
        </nav>
        {menuOpen && <div className="scrim" onClick={() => setMenuOpen(false)} />}
        <div className="main">
          <header className="header">
            <h1>{current.label}</h1>
            <span className="muted hide-compact" title="Profil ouvert">◯ {session.profile?.name}</span>
            <button className="btn ghost" onClick={() => void lock()} aria-label="Verrouiller" title="Verrouiller : la clé de vos données est effacée de la mémoire">
              ⊘ <span className="hide-compact">Verrouiller</span></button>
            <button className="btn ghost" aria-label={light ? 'Passer au thème sombre' : 'Passer au thème clair'}
              title={light ? 'Passer au thème sombre' : 'Passer au thème clair'}
              onClick={() => { setTheme(light ? 'dark' : 'light'); setLight(!light); }}>{light ? '☾' : '☀\uFE0E'}</button>
            <button className="btn ghost" aria-pressed={privacy} aria-label={privacy ? 'Afficher les montants' : 'Masquer les montants'}
              onClick={() => mutate((d) => { d.settings.privacy = !d.settings.privacy; })}
              title={privacy ? 'Afficher les montants' : 'Masquer les montants (mode confidentialité)'}>
              {privacy ? '◌' : '◍'} <span className="hide-compact">{privacy ? 'Afficher' : 'Masquer'}</span></button>
            <button className="btn primary hide-mobile" onClick={() => newOperation()} disabled={data.accounts.length === 0}>
              + <span>Nouvelle opération</span></button>
          </header>
          {session.saveError && (
            <div className="banner error" role="alert" style={{ margin: '12px 14px 0' }}>
              ⚠{'\uFE0E'} La dernière modification n'a pas pu être enregistrée {HERE} : {session.saveError}.
              Faites une sauvegarde depuis les Paramètres.
            </div>
          )}
          {session.mirrorError && (
            <div className="banner warning" role="alert" style={{ margin: '12px 14px 0' }}>
              La copie de secours automatique n'a pas pu être écrite : {session.mirrorError}. Vos données sont
              enregistrées, mais faites une sauvegarde depuis les Paramètres.
            </div>
          )}
          <main className="content" id="contenu" key={page}>
            {page === 'dashboard' && <DashboardPage />}
            {page === 'accounts' && <AccountsPage />}
            {page === 'transactions' && <TransactionsPage />}
            {page === 'upcoming' && <UpcomingPage />}
            {page === 'available' && <AvailablePage />}
            {page === 'forecast' && <ForecastPage />}
            {page === 'recurring' && <RecurringPage />}
            {page === 'budgets' && <BudgetsPage />}
            {page === 'goals' && <GoalsPage />}
            {page === 'categories' && <CategoriesPage />}
            {page === 'settings' && <SettingsPage />}
          </main>
          <nav className="tabbar" aria-label="Navigation rapide">
            {TABS_LEFT.map(tab)}
            <button className="tab-add" aria-label="Nouvelle opération" onClick={() => newOperation()}
              disabled={data.accounts.length === 0}><span aria-hidden="true">+</span></button>
            {tab(TAB_RIGHT)}
            <button aria-expanded={menuOpen} className={menuOpen || !inTabs ? 'active' : ''}
              onClick={() => setMenuOpen(!menuOpen)}><span className="icon" aria-hidden="true">☰</span>Plus</button>
          </nav>
        </div>
        {newOp && <TransactionDialog initialType={newOp} onClose={() => setNewOp(null)} />}
      </div>
    </NavContext.Provider>
  );
}
