package com.financeapp.core.backup;

import java.util.Locale;
import java.util.Objects;

/**
 * Envoi des sauvegardes chiffrees vers un depot GitHub prive de l'utilisateur
 * (facultatif, desactive par defaut).
 *
 * @param owner  proprietaire du depot (utilisateur ou organisation)
 * @param repo   nom du depot
 * @param folder dossier des sauvegardes dans le depot (ex. "sauvegarde")
 * @param token  jeton d'acces de l'utilisateur ; conserve uniquement dans la base chiffree,
 *               jamais ecrit dans les journaux ({@link #toString()} le masque)
 */
public record RemoteBackupConfig(String owner, String repo, String folder, String token) {

    public static final String DEFAULT_FOLDER = "sauvegarde";
    private static final String NAME = "[A-Za-z0-9_.-]{1,100}";

    public RemoteBackupConfig {
        Objects.requireNonNull(token, "token");
        if (owner == null || !owner.matches(NAME) || repo == null || !repo.matches(NAME)
                || repo.equals(".") || repo.equals("..")) {
            throw new IllegalArgumentException("Dépôt invalide : saisissez « propriétaire/nom », par exemple "
                    + "« SkyWace/finance-sauvegardes ».");
        }
        folder = cleanFolder(folder);
        token = token.strip();
        if (token.isEmpty() || token.length() > 255 || !token.matches("[A-Za-z0-9_]+")) {
            throw new IllegalArgumentException("Jeton d'accès GitHub invalide.");
        }
    }

    /** "propriétaire/nom", ou l'adresse complete du depot copiee depuis le navigateur. */
    public static RemoteBackupConfig of(String repository, String folder, String token) {
        String text = repository == null ? "" : repository.strip();
        text = text.replaceFirst("^(?i)https?://(www\\.)?github\\.com/", "").replaceFirst("\\.git$", "")
                .replaceFirst("/+$", "");
        String[] parts = text.split("/");
        if (parts.length != 2) {
            throw new IllegalArgumentException("Dépôt invalide : saisissez « propriétaire/nom », par exemple "
                    + "« SkyWace/finance-sauvegardes ».");
        }
        return new RemoteBackupConfig(parts[0], parts[1], folder, token);
    }

    /** Dossier relatif sans "..", sans caracteres speciaux ; vide = dossier par defaut. */
    static String cleanFolder(String folder) {
        String f = folder == null ? "" : folder.strip().replace('\\', '/');
        f = f.replaceAll("^/+|/+$", "");
        if (f.isEmpty()) {
            return DEFAULT_FOLDER;
        }
        for (String part : f.split("/")) {
            if (!part.matches("[A-Za-z0-9_ .-]{1,100}") || part.equals(".") || part.equals("..")) {
                throw new IllegalArgumentException("Dossier invalide : lettres, chiffres, espaces, « - », « _ » et « . » "
                        + "uniquement (ex. « sauvegarde »).");
            }
        }
        return f;
    }

    public String repository() {
        return owner + "/" + repo;
    }

    /** Ne revele jamais le jeton. */
    @Override
    public String toString() {
        return "RemoteBackupConfig[" + repository().toLowerCase(Locale.ROOT) + ", " + folder + ", jeton masqué]";
    }
}
