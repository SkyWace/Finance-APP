package com.financeapp.infra.backup;

import com.financeapp.core.backup.RemoteBackupConfig;
import com.financeapp.core.port.RemoteBackupStore;
import com.financeapp.core.port.RemoteBackupStore.RemoteFile;
import com.financeapp.core.settings.SettingsService;
import com.financeapp.infra.security.WebBackupWriter;
import com.financeapp.infra.storage.AppDirectories;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import java.io.IOException;
import java.nio.file.DirectoryStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.GeneralSecurityException;
import java.time.Clock;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeParseException;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.function.Supplier;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.stream.Collectors;

/**
 * Sauvegardes dans un depot GitHub prive de l'utilisateur, pour retrouver ses donnees sur
 * un autre ordinateur. Facultatif et desactive par defaut.
 *
 * <ul>
 *   <li>Seuls partent les fichiers de sauvegarde deja chiffres (base SQLCipher et son
 *       fichier {@code .key}, cle enveloppee par le mot de passe maitre) : rien n'est lisible
 *       sans le mot de passe.</li>
 *   <li>Le depot doit etre prive : un depot public est refuse.</li>
 *   <li>Copie pour iPhone / iPad (facultative) : fichier au format de la version web, chiffre
 *       avec un mot de passe choisi pour elle ; seule la derniere version est gardee.</li>
 *   <li>Rotation : les {@value #KEEP} sauvegardes les plus recentes sont conservees dans le
 *       dossier ; une sauvegarde n'est jamais ecrasee (nom horodate + nom de l'ordinateur).</li>
 *   <li>Restaurer passe par la restauration habituelle (copie de securite des donnees
 *       actuelles, mot de passe de la sauvegarde si elle vient d'une autre installation).</li>
 * </ul>
 */
public final class RemoteBackupService {

    private static final Logger log = LoggerFactory.getLogger(RemoteBackupService.class);

    /** Sauvegardes conservees dans le depot. */
    public static final int KEEP = 30;
    private static final DateTimeFormatter STAMP = DateTimeFormatter.ofPattern("yyyyMMdd-HHmmss");
    private static final Pattern NAME = Pattern.compile("financeapp-(\\d{8}-\\d{6})-([A-Za-z0-9-]{1,40})\\.db");
    private static final String DOWNLOADS = "depuis-github";
    /**
     * Suivi propre a cet ordinateur (hors de la base : une restauration la remplace) :
     * derniere sauvegarde envoyee ou restauree, date et erreur du dernier envoi. Aucune
     * donnee financiere, aucun jeton.
     */
    static final String STATE_FILE = "sauvegarde-github.properties";

    /** Suivi des envois sur cet ordinateur. */
    public record Status(Optional<String> lastName, Optional<java.time.Instant> lastUpload, Optional<String> lastError) {
    }

    /** Sauvegarde presente dans le depot. */
    public record RemoteBackup(String name, LocalDateTime createdAt, String computer, long size) {
    }

    private final BackupService backups;
    private final RemoteBackupStore store;
    private final SettingsService settings;
    private final AppDirectories directories;
    private final Clock clock;
    private final String computer;
    private final Supplier<String> phoneData;

    /** Sans copie pour iPhone. */
    public RemoteBackupService(BackupService backups, RemoteBackupStore store, SettingsService settings,
                               AppDirectories directories, Clock clock, String computerName) {
        this(backups, store, settings, directories, clock, computerName, () -> {
            throw new IllegalStateException("Copie pour iPhone indisponible");
        });
    }

    /**
     * @param computerName nom de cet ordinateur (affiche sur les autres ordinateurs ; nettoye)
     * @param phoneData    donnees actuelles au format de la version web et de l'application iPhone
     */
    public RemoteBackupService(BackupService backups, RemoteBackupStore store, SettingsService settings,
                               AppDirectories directories, Clock clock, String computerName, Supplier<String> phoneData) {
        this.phoneData = phoneData;
        this.backups = backups;
        this.store = store;
        this.settings = settings;
        this.directories = directories;
        this.clock = clock;
        this.computer = cleanComputerName(computerName);
    }

    /** Lettres, chiffres et tirets ; 40 caracteres au plus. */
    static String cleanComputerName(String name) {
        String clean = java.text.Normalizer.normalize(name == null ? "" : name, java.text.Normalizer.Form.NFD)
                .replaceAll("\\p{M}", "").replaceAll("[^A-Za-z0-9-]+", "-").replaceAll("^-+|-+$", "");
        if (clean.length() > 40) {
            clean = clean.substring(0, 40).replaceAll("-+$", "");
        }
        return clean.isEmpty() ? "ordinateur" : clean;
    }

    public String computerName() {
        return computer;
    }

    public Optional<RemoteBackupConfig> config() {
        return settings.remoteBackup();
    }

    // ------------------------------------------------------------------ activation

    /**
     * Verifie le depot (prive, jeton avec droit d'ecriture) puis active l'envoi.
     *
     * @throws IllegalArgumentException depot public ou jeton sans droit d'ecriture (message montre tel quel)
     */
    public void enable(RemoteBackupConfig config) throws IOException {
        RemoteBackupStore.Access access = store.check(config);
        if (!access.privateRepository()) {
            throw new IllegalArgumentException("Le dépôt « " + config.repository() + " » est public : n'importe qui "
                    + "pourrait télécharger vos sauvegardes chiffrées et tenter de deviner le mot de passe. Créez un "
                    + "dépôt privé (par exemple « finance-sauvegardes ») et utilisez-le ici.");
        }
        if (!access.canWrite()) {
            throw new IllegalArgumentException("Ce jeton ne peut pas écrire dans « " + config.repository() + " » : "
                    + "donnez-lui l'autorisation « Contents : Read and write » sur ce dépôt.");
        }
        settings.enableRemoteBackup(config);
        log.info("Sauvegarde sur GitHub activee");
    }

    /** Desactive l'envoi et efface le jeton. Les sauvegardes deja envoyees restent dans le depot. */
    public void disable() {
        settings.disableRemoteBackup();
        log.info("Sauvegarde sur GitHub desactivee");
    }

    // ------------------------------------------------------------------ copie pour iPhone / iPad

    public boolean phoneCopyEnabled() {
        return settings.phoneProfile().isPresent();
    }

    /**
     * Joint desormais a chaque envoi un fichier lisible par l'application iPhone / iPad,
     * chiffre avec ce mot de passe. Remplace la copie precedente s'il y en avait une.
     *
     * @return cle de recuperation, a montrer une seule fois
     */
    public String enablePhoneCopy(String profileName, char[] password) throws IOException {
        try {
            WebBackupWriter.Profile profile = new WebBackupWriter().createProfile(profileName, password);
            removePhoneFile();
            settings.setPhoneProfile(profile.json());
            log.info("Copie pour iPhone activee");
            return profile.recoveryKey();
        } catch (GeneralSecurityException e) {
            throw new IOException("Chiffrement impossible", e);
        }
    }

    /** Retire le fichier du depot et arrete la copie. L'application iPhone garde ses donnees. */
    public void disablePhoneCopy() throws IOException {
        removePhoneFile();
        settings.setPhoneProfile(null);
        log.info("Copie pour iPhone desactivee");
    }

    private void removePhoneFile() throws IOException {
        Optional<String> profile = settings.phoneProfile();
        Optional<RemoteBackupConfig> config = settings.remoteBackup();
        if (profile.isEmpty() || config.isEmpty()) {
            return;
        }
        String name = phoneFile(profile.get());
        if (store.list(config.get()).stream().anyMatch(f -> f.name().equals(name))) {
            store.commit(config.get(), Map.of(), List.of(name), "Copie pour iPhone retirée (" + computer + ")");
        }
    }

    /** Un fichier par profil, toujours le meme : l'application iPhone y lit la derniere version. */
    private static String phoneFile(String profile) {
        return "financeapp-iphone-" + WebBackupWriter.profileId(profile) + ".json";
    }

    // ------------------------------------------------------------------ envoi

    /** Cree une sauvegarde (comme a la fermeture) puis l'envoie. */
    public RemoteBackup uploadNow() throws IOException {
        try {
            return upload(backups.createAutomaticBackup(settings.autoBackupKeep()).file());
        } catch (InvalidBackupException e) {
            saveState(null, null, e.getMessage());
            throw new IOException(e.getMessage(), e);
        }
    }

    /**
     * Envoie une sauvegarde locale (et son fichier .key), puis retire du depot les
     * sauvegardes au-dela des {@value #KEEP} plus recentes, dans le meme commit.
     */
    public RemoteBackup upload(Path localBackup) throws IOException {
        RemoteBackupConfig config = settings.remoteBackup()
                .orElseThrow(() -> new IllegalStateException("Sauvegarde sur GitHub désactivée"));
        try {
            Path key = BackupService.keyFileOf(localBackup);
            if (!Files.exists(key)) {
                throw new IOException("Fichier de clé de la sauvegarde introuvable");
            }
            LocalDateTime now = LocalDateTime.now(clock);
            String name = "financeapp-" + now.format(STAMP) + "-" + computer + BackupService.EXTENSION;
            List<RemoteFile> existing = store.list(config);
            Set<String> names = existing.stream().map(RemoteFile::name).collect(Collectors.toSet());
            for (int i = 2; names.contains(name); i++) {
                name = "financeapp-" + now.plusSeconds(i - 1).format(STAMP) + "-" + computer + BackupService.EXTENSION;
            }
            Map<String, byte[]> add = new LinkedHashMap<>();
            add.put(name, Files.readAllBytes(localBackup));
            add.put(name + BackupService.KEY_SUFFIX, Files.readAllBytes(key));

            // Copie pour iPhone : son echec n'empeche jamais l'envoi de la sauvegarde complete
            String phoneError = "";
            Optional<String> phone = settings.phoneProfile();
            if (phone.isPresent()) {
                try {
                    add.put(phoneFile(phone.get()), new WebBackupWriter().seal(phone.get(), phoneData.get())
                            .getBytes(java.nio.charset.StandardCharsets.UTF_8));
                } catch (GeneralSecurityException | RuntimeException e) {
                    log.warn("Copie pour iPhone impossible ({})", e.getClass().getSimpleName());
                    phoneError = "la sauvegarde est envoyée, mais pas la copie pour iPhone. Désactivez-la puis réactivez-la.";
                }
            }

            // Rotation : on garde les KEEP plus recentes, nouvelle comprise
            List<RemoteBackup> all = new ArrayList<>(backupsIn(existing));
            List<String> delete = new ArrayList<>();
            int kept = 1;
            for (RemoteBackup b : all) {
                if (kept < KEEP) {
                    kept++;
                } else {
                    delete.add(b.name());
                    if (names.contains(b.name() + BackupService.KEY_SUFFIX)) {
                        delete.add(b.name() + BackupService.KEY_SUFFIX);
                    }
                }
            }
            store.commit(config, add, delete, "Sauvegarde FinanceApp (" + computer + ")");
            saveState(name, clock.instant(), phoneError);
            log.info("Sauvegarde envoyee sur GitHub ({} ancienne(s) retiree(s))", delete.size() / 2);
            RemoteBackup sent = parse(name, add.get(name).length);
            return sent;
        } catch (IOException | RuntimeException e) {
            saveState(null, null, e.getMessage());
            throw e;
        }
    }

    // ------------------------------------------------------------------ lecture et restauration

    /** Sauvegardes completes (base + cle) du depot, les plus recentes d'abord. */
    public List<RemoteBackup> list() throws IOException {
        RemoteBackupConfig config = settings.remoteBackup()
                .orElseThrow(() -> new IllegalStateException("Sauvegarde sur GitHub désactivée"));
        return backupsIn(store.list(config));
    }

    /**
     * Sauvegarde du depot plus recente que la derniere envoyee ou restauree ici (faite sur
     * un autre ordinateur), a proposer a l'ouverture.
     */
    public Optional<RemoteBackup> newerElsewhere() throws IOException {
        if (settings.remoteBackup().isEmpty()) {
            return Optional.empty();
        }
        List<RemoteBackup> all = list();
        if (all.isEmpty()) {
            return Optional.empty();
        }
        RemoteBackup latest = all.get(0);
        Optional<String> last = status().lastName();
        if (last.isPresent()) {
            Optional<RemoteBackup> known = Optional.ofNullable(parse(last.get(), 0));
            if (latest.name().equals(last.get())
                    || known.isPresent() && !latest.createdAt().isAfter(known.get().createdAt())) {
                return Optional.empty();
            }
        }
        return Optional.of(latest);
    }

    /** Ne plus proposer cette sauvegarde (l'utilisateur a choisi de garder ses donnees). */
    public void dismiss(RemoteBackup backup) throws IOException {
        saveState(backup.name(), null, null);
    }

    /**
     * Telecharge une sauvegarde et son fichier .key dans un dossier local dedie (vide a
     * chaque fois). A restaurer ensuite avec {@link BackupService#scheduleRestore}.
     */
    public Path download(RemoteBackup backup) throws IOException {
        RemoteBackupConfig config = settings.remoteBackup()
                .orElseThrow(() -> new IllegalStateException("Sauvegarde sur GitHub désactivée"));
        Map<String, RemoteFile> files = store.list(config).stream()
                .collect(Collectors.toMap(RemoteFile::name, f -> f, (a, b) -> a));
        RemoteFile db = files.get(backup.name());
        RemoteFile key = files.get(backup.name() + BackupService.KEY_SUFFIX);
        if (db == null || key == null) {
            throw new IOException("Sauvegarde incomplète dans le dépôt");
        }
        Path dir = directories.backupsDir().resolve(DOWNLOADS);
        clear(dir);
        Files.createDirectories(dir);
        Path target = dir.resolve(backup.name());
        Files.write(BackupService.keyFileOf(target), store.download(config, key));
        Files.write(target, store.download(config, db));
        return target;
    }

    /** Apres une restauration programmee : retenir la sauvegarde et effacer le telechargement. */
    public void restored(RemoteBackup backup) throws IOException {
        saveState(backup.name(), null, null);
        clear(directories.backupsDir().resolve(DOWNLOADS));
    }

    /** Derniere sauvegarde connue, dernier envoi, derniere erreur (fichier de cet ordinateur). */
    public Status status() {
        java.util.Properties p = loadState();
        Optional<java.time.Instant> upload;
        try {
            upload = Optional.ofNullable(p.getProperty("dernier_envoi")).filter(v -> !v.isBlank())
                    .map(java.time.Instant::parse);
        } catch (DateTimeParseException e) {
            upload = Optional.empty();
        }
        return new Status(Optional.ofNullable(p.getProperty("derniere_sauvegarde")).filter(v -> !v.isBlank()), upload,
                Optional.ofNullable(p.getProperty("derniere_erreur")).filter(v -> !v.isBlank()));
    }

    private java.util.Properties loadState() {
        java.util.Properties p = new java.util.Properties();
        Path file = directories.root().resolve(STATE_FILE);
        if (Files.exists(file)) {
            try (var in = Files.newBufferedReader(file, java.nio.charset.StandardCharsets.UTF_8)) {
                p.load(in);
            } catch (IOException e) {
                log.warn("Suivi des sauvegardes GitHub illisible : il sera recree");
            }
        }
        return p;
    }

    /** Met a jour les valeurs non nulles (ecriture atomique). */
    private void saveState(String lastName, java.time.Instant lastUpload, String lastError) {
        java.util.Properties p = loadState();
        if (lastName != null) {
            p.setProperty("derniere_sauvegarde", lastName);
        }
        if (lastUpload != null) {
            p.setProperty("dernier_envoi", lastUpload.toString());
        }
        if (lastError != null) {
            p.setProperty("derniere_erreur", lastError);
        }
        Path file = directories.root().resolve(STATE_FILE);
        Path temp = file.resolveSibling(STATE_FILE + ".tmp");
        try {
            try (var out = Files.newBufferedWriter(temp, java.nio.charset.StandardCharsets.UTF_8)) {
                p.store(out, "Sauvegardes GitHub de cet ordinateur (aucune donnee financiere)");
            }
            Files.move(temp, file, java.nio.file.StandardCopyOption.REPLACE_EXISTING,
                    java.nio.file.StandardCopyOption.ATOMIC_MOVE);
        } catch (IOException e) {
            log.warn("Suivi des sauvegardes GitHub non enregistre");
        }
    }

    private static void clear(Path dir) throws IOException {
        if (!Files.isDirectory(dir)) {
            return;
        }
        try (DirectoryStream<Path> files = Files.newDirectoryStream(dir)) {
            for (Path f : files) {
                Files.deleteIfExists(f);
            }
        }
    }

    private static List<RemoteBackup> backupsIn(List<RemoteFile> files) {
        Set<String> names = files.stream().map(RemoteFile::name).collect(Collectors.toSet());
        return files.stream()
                .filter(f -> names.contains(f.name() + BackupService.KEY_SUFFIX))
                .map(f -> parse(f.name(), f.size()))
                .filter(java.util.Objects::nonNull)
                .sorted(Comparator.comparing(RemoteBackup::createdAt).thenComparing(RemoteBackup::name).reversed())
                .toList();
    }

    private static RemoteBackup parse(String name, long size) {
        Matcher m = NAME.matcher(name);
        if (!m.matches()) {
            return null;
        }
        try {
            return new RemoteBackup(name, LocalDateTime.parse(m.group(1), STAMP), m.group(2), size);
        } catch (DateTimeParseException e) {
            return null;
        }
    }

    /** "SkyWace/finance-sauvegardes, dossier sauvegarde" */
    public static String describe(RemoteBackupConfig config) {
        return config.repository() + ", dossier « " + config.folder() + " »";
    }

}
