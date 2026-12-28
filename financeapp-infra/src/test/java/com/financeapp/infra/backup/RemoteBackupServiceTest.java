package com.financeapp.infra.backup;

import com.financeapp.core.account.Account;
import com.financeapp.core.account.AccountType;
import com.financeapp.core.backup.RemoteBackupConfig;
import com.financeapp.core.money.Money;
import com.financeapp.core.port.RemoteBackupStore;
import com.financeapp.infra.db.SqliteTestDb;
import com.financeapp.infra.security.VaultService;
import com.financeapp.infra.security.WebBackupReader;
import com.financeapp.infra.storage.AppDirectories;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.Collection;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import java.util.concurrent.atomic.AtomicLong;

import static org.junit.jupiter.api.Assertions.*;

/**
 * Passer d'un ordinateur a l'autre par un depot GitHub prive : le bureau envoie ses
 * sauvegardes, le portable (autre installation, autre mot de passe) restaure la plus
 * recente avec le mot de passe du bureau, puis ne la repropose plus.
 */
class RemoteBackupServiceTest {

    private static final LocalDate TODAY = LocalDate.of(2026, 11, 30);
    private static final RemoteBackupConfig CONFIG =
            RemoteBackupConfig.of("SkyWace/finance-sauvegardes", "sauvegarde", "github_pat_TEST0123");

    @TempDir
    Path dir;

    private final AtomicLong seconds = new AtomicLong(Instant.parse("2026-11-30T08:00:00Z").getEpochSecond());
    private final Clock clock = new Clock() {
        public ZoneOffset getZone() { return ZoneOffset.UTC; }
        public Clock withZone(java.time.ZoneId zone) { return this; }
        public Instant instant() { return Instant.ofEpochSecond(seconds.getAndAdd(60)); }
    };

    /** Depot simule partage par les deux ordinateurs. */
    static class FakeRepository implements RemoteBackupStore {
        final Map<String, byte[]> files = new TreeMap<>();
        boolean privateRepository = true;
        int commits;

        public Access check(RemoteBackupConfig config) {
            return new Access(privateRepository, true);
        }

        public List<RemoteFile> list(RemoteBackupConfig config) {
            return files.entrySet().stream().map(e -> new RemoteFile(e.getKey(),
                    Integer.toHexString(e.getKey().hashCode()), e.getValue().length)).toList();
        }

        public byte[] download(RemoteBackupConfig config, RemoteFile file) {
            return files.get(file.name()).clone();
        }

        public void commit(RemoteBackupConfig config, Map<String, byte[]> add, Collection<String> delete, String message)
                throws IOException {
            for (String name : delete) {
                if (files.remove(name) == null) {
                    throw new IOException("suppression d'un fichier absent : " + name);
                }
            }
            files.putAll(add);
            commits++;
        }
    }

    private record Computer(SqliteTestDb db, VaultService vault, BackupService backups, RemoteBackupService remote) {
    }

    private Computer computer(String name, String password, FakeRepository repo) throws Exception {
        Path root = dir.resolve("pc-" + Integer.toHexString(name.hashCode()));
        AppDirectories dirs = new AppDirectories(root).createAll();
        VaultService vault = new VaultService(dirs.keystoreFile(), dirs.databaseFile(), dirs.backupsDir(),
                BackupServiceTest.FAST);
        byte[] dek = vault.create(password.toCharArray()).dek();
        SqliteTestDb db = new SqliteTestDb(root, TODAY, dek);
        BackupService backups = new BackupService(db.dataSource, db.dirs, db.key, db.migrator.latestKnownVersion(), clock);
        return new Computer(db, vault, backups, new RemoteBackupService(backups, repo, db.settings, db.dirs, clock, name));
    }

    @Test
    void movesDataFromOneComputerToAnother() throws Exception {
        FakeRepository repo = new FakeRepository();
        Computer bureau = computer("Bureau d'Élodie", "mot de passe du bureau", repo);
        assertEquals("Bureau-d-Elodie", bureau.remote().computerName());
        bureau.db().accounts.save(Account.create("Compte courant", AccountType.CHECKING, Money.eur("100"), TODAY));
        bureau.db().accounts.save(Account.create("Livret A", AccountType.LIVRET_A, Money.eur("2000"), TODAY));

        // Desactive par defaut ; depot public refuse
        assertTrue(bureau.remote().config().isEmpty());
        repo.privateRepository = false;
        IllegalArgumentException publicRepo = assertThrows(IllegalArgumentException.class,
                () -> bureau.remote().enable(CONFIG));
        assertTrue(publicRepo.getMessage().contains("public"));
        assertTrue(bureau.remote().config().isEmpty());
        repo.privateRepository = true;
        bureau.remote().enable(CONFIG);
        assertEquals(CONFIG, bureau.remote().config().orElseThrow());

        RemoteBackupService.RemoteBackup sent = bureau.remote().uploadNow();
        assertEquals("Bureau-d-Elodie", sent.computer());
        assertTrue(repo.files.containsKey(sent.name()));
        assertTrue(repo.files.containsKey(sent.name() + ".key"), "la cle chiffree accompagne la sauvegarde");
        assertFalse(new String(repo.files.get(sent.name()), java.nio.charset.StandardCharsets.ISO_8859_1)
                .contains("Livret A"), "rien en clair");
        assertEquals(sent.name(), bureau.remote().status().lastName().orElseThrow());
        assertTrue(bureau.remote().newerElsewhere().isEmpty(), "sa propre sauvegarde n'est pas proposee");
        String state = Files.readString(bureau.db().dirs.root().resolve(RemoteBackupService.STATE_FILE));
        assertFalse(state.contains("github_pat"), "aucun jeton dans le fichier de suivi");

        // Le portable : autre installation, autre mot de passe
        Computer portable = computer("Portable", "mot de passe du portable", repo);
        portable.remote().enable(CONFIG);
        RemoteBackupService.RemoteBackup offered = portable.remote().newerElsewhere().orElseThrow();
        assertEquals(sent.name(), offered.name());
        Path downloaded = portable.remote().download(offered);
        assertEquals(BackupService.RestoreRequirement.BACKUP_PASSWORD, portable.backups().restoreRequirement(downloaded));
        BackupInfo info = portable.backups().scheduleRestore(downloaded, "mot de passe du bureau".toCharArray());
        assertEquals(2, info.accounts());
        portable.remote().restored(offered);
        assertFalse(Files.exists(downloaded), "telechargement efface une fois la restauration programmee");

        // Redemarrage du portable : donnees du bureau, mot de passe du bureau
        portable.db().key.lock();
        assertTrue(BackupService.applyPendingRestore(portable.db().dirs, clock));
        byte[] dek = portable.vault().unlock("mot de passe du bureau".toCharArray());
        SqliteTestDb reopened = new SqliteTestDb(portable.db().dirs.root(), TODAY, dek);
        assertEquals(2, reopened.accounts.findAll().size());
        RemoteBackupService afterRestart = new RemoteBackupService(
                new BackupService(reopened.dataSource, reopened.dirs, reopened.key, reopened.migrator.latestKnownVersion(), clock),
                repo, reopened.settings, reopened.dirs, clock, "Portable");
        assertEquals(CONFIG, afterRestart.config().orElseThrow(), "reglages repris avec les donnees");
        assertTrue(afterRestart.newerElsewhere().isEmpty(), "la sauvegarde restauree n'est plus proposee");

        // Le portable envoie a son tour : le bureau se le voit proposer a l'ouverture
        reopened.accounts.save(Account.create("Espèces", AccountType.CASH, Money.eur("40"), TODAY));
        RemoteBackupService.RemoteBackup fromLaptop = afterRestart.uploadNow();
        RemoteBackupService.RemoteBackup forDesk = bureau.remote().newerElsewhere().orElseThrow();
        assertEquals(fromLaptop.name(), forDesk.name());
        assertEquals("Portable", forDesk.computer());
        bureau.remote().dismiss(forDesk);
        assertTrue(bureau.remote().newerElsewhere().isEmpty(), "refusee une fois : plus proposee");
    }

    @Test
    void keepsTheThirtyMostRecentAndRecordsFailures() throws Exception {
        FakeRepository repo = new FakeRepository();
        Computer pc = computer("PC", "mot de passe solide", repo);
        pc.remote().enable(CONFIG);
        Path local = pc.backups().createAutomaticBackup(5).file();
        for (int i = 0; i < RemoteBackupService.KEEP + 3; i++) {
            pc.remote().upload(local);
        }
        List<RemoteBackupService.RemoteBackup> all = pc.remote().list();
        assertEquals(RemoteBackupService.KEEP, all.size());
        assertEquals(2 * RemoteBackupService.KEEP, repo.files.size(), "base + cle pour chacune");
        assertEquals(all.get(0).name(), pc.remote().status().lastName().orElseThrow(), "la plus recente est gardee");
        assertEquals(RemoteBackupService.KEEP + 3, repo.commits);

        // Echec d'envoi : retenu et affiche, rien d'autre ne change
        RemoteBackupStore failing = new FakeRepository() {
            @Override
            public void commit(RemoteBackupConfig c, Map<String, byte[]> a, Collection<String> d, String m) throws IOException {
                throw new IOException("Impossible de joindre GitHub (connexion à Internet ?)");
            }
        };
        RemoteBackupService offline = new RemoteBackupService(pc.backups(), failing, pc.db().settings, pc.db().dirs,
                clock, "PC");
        assertThrows(IOException.class, () -> offline.upload(local));
        assertTrue(offline.status().lastError().orElseThrow().contains("Internet"));
        pc.remote().upload(local);
        assertTrue(pc.remote().status().lastError().isEmpty(), "erreur effacee au premier envoi reussi");

        pc.remote().disable();
        assertTrue(pc.remote().config().isEmpty());
        assertEquals("SkyWace/finance-sauvegardes", pc.db().settings.remoteBackupRepository(), "depot garde pour reactiver");
    }

    @Test
    void sendsACopyForThePhone() throws Exception {
        FakeRepository repo = new FakeRepository();
        Computer pc = computer("PC", "mot de passe solide", repo);
        String[] data = {"{\"version\":1,\"note\":\"Livret A\"}"};
        RemoteBackupService remote = new RemoteBackupService(pc.backups(), repo, pc.db().settings, pc.db().dirs, clock,
                "PC", () -> data[0]);
        remote.enable(CONFIG);
        remote.uploadNow();
        assertTrue(phoneFiles(repo).isEmpty(), "facultative");

        char[] password = "mot de passe iPhone".toCharArray();
        assertThrows(IllegalArgumentException.class, () -> remote.enablePhoneCopy("Perso", "court".toCharArray()));
        assertFalse(remote.phoneCopyEnabled());
        assertEquals(39, remote.enablePhoneCopy("Perso", password).length());
        remote.uploadNow();
        String file = phoneFiles(repo).get(0);
        String first = new String(repo.files.get(file), java.nio.charset.StandardCharsets.UTF_8);
        assertFalse(first.contains("Livret A"), "rien en clair");
        assertFalse(first.contains("\"dek\""), "la cle des donnees reste dans la base");
        assertEquals("Perso", WebBackupReader.profileName(first));
        assertEquals(data[0], WebBackupReader.read(first, password).dataJson());

        // Envoi suivant : meme fichier, meme mot de passe, donnees a jour ; compte pour une seule sauvegarde
        data[0] = "{\"version\":1,\"note\":\"PEA\"}";
        remote.uploadNow();
        assertEquals(List.of(file), phoneFiles(repo));
        String second = new String(repo.files.get(file), java.nio.charset.StandardCharsets.UTF_8);
        assertEquals(data[0], WebBackupReader.read(second, password).dataJson());
        assertEquals(3, remote.list().size());

        // Copie impossible : la sauvegarde complete part quand meme, l'erreur est montree
        RemoteBackupService broken = new RemoteBackupService(pc.backups(), repo, pc.db().settings, pc.db().dirs, clock,
                "PC", () -> {
                    throw new IllegalStateException("détail interne");
                });
        broken.uploadNow();
        assertEquals(4, remote.list().size());
        assertTrue(broken.status().lastError().orElseThrow().contains("iPhone"));

        // Nouveau mot de passe : nouveau profil, l'ancien fichier est retire
        remote.enablePhoneCopy("Perso", "un autre mot de passe".toCharArray());
        remote.uploadNow();
        assertEquals(1, phoneFiles(repo).size());
        assertNotEquals(file, phoneFiles(repo).get(0));
        remote.disablePhoneCopy();
        assertTrue(phoneFiles(repo).isEmpty());
        remote.uploadNow();
        assertTrue(phoneFiles(repo).isEmpty());
    }

    private static List<String> phoneFiles(FakeRepository repo) {
        return repo.files.keySet().stream().filter(n -> n.startsWith("financeapp-iphone-")).toList();
    }
}
