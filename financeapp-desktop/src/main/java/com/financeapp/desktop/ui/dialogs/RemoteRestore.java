package com.financeapp.desktop.ui.dialogs;

import com.financeapp.desktop.ui.common.Dialogs;
import com.financeapp.desktop.ui.common.Formats;
import com.financeapp.desktop.ui.common.UiAsync;
import com.financeapp.desktop.ui.common.UiContext;
import com.financeapp.infra.backup.BackupInfo;
import com.financeapp.infra.backup.BackupService;
import com.financeapp.infra.backup.RemoteBackupService.RemoteBackup;
import javafx.stage.Window;

import java.nio.file.Path;
import java.time.format.DateTimeFormatter;
import java.util.Arrays;

/**
 * Restaurer une sauvegarde du depot GitHub : confirmation, telechargement, mot de passe de
 * la sauvegarde si elle vient d'une autre installation, puis restauration programmee pour
 * le prochain demarrage (avec copie de securite des donnees actuelles).
 */
public final class RemoteRestore {

    private static final DateTimeFormatter WHEN = DateTimeFormatter.ofPattern("dd/MM/yyyy 'à' HH:mm", Formats.LOCALE);

    private RemoteRestore() {
    }

    /** "faite sur « Portable » le 30/11/2026 à 18:42" */
    public static String describe(RemoteBackup backup) {
        return "faite sur « " + backup.computer() + " » le " + WHEN.format(backup.createdAt());
    }

    private record Download(Path file, String error) {
    }

    private record Scheduled(BackupInfo info, String error) {
    }

    public static void start(UiContext ctx, Window owner, RemoteBackup backup, Runnable onScheduled) {
        if (!Dialogs.confirm(owner, "Restaurer depuis GitHub", "Restaurer la sauvegarde " + describe(backup) + " ?\n"
                + "Les données de cet ordinateur seront remplacées par celles de cette sauvegarde au prochain démarrage. "
                + "Une copie de sécurité des données actuelles est faite automatiquement.\n"
                + "Les modifications faites ici depuis le dernier envoi sur GitHub ne seront pas dans la sauvegarde.",
                "Télécharger et restaurer")) {
            return;
        }
        var remote = ctx.services().remoteBackups();
        UiAsync.load(() -> {
            try {
                return new Download(remote.download(backup), null);
            } catch (java.io.IOException | RuntimeException e) {
                return new Download(null, e.getMessage());
            }
        }, download -> {
            if (download.error() != null) {
                Dialogs.error(owner, new IllegalArgumentException("Téléchargement impossible : " + download.error()));
                return;
            }
            schedule(ctx, owner, backup, download.file(), onScheduled);
        });
    }

    private static void schedule(UiContext ctx, Window owner, RemoteBackup backup, Path file, Runnable onScheduled) {
        BackupService backups = ctx.services().backups();
        char[] password = null;
        try {
            if (backups.restoreRequirement(file) == BackupService.RestoreRequirement.BACKUP_PASSWORD) {
                password = PasswordPromptDialog.ask(owner, "Mot de passe de la sauvegarde",
                        "Cette sauvegarde vient de « " + backup.computer() + " » : saisissez le mot de passe maître "
                                + "utilisé sur cet ordinateur au moment de la sauvegarde.").orElse(null);
                if (password == null) {
                    return;
                }
            }
        } catch (com.financeapp.infra.backup.InvalidBackupException e) {
            Dialogs.error(owner, new IllegalArgumentException(e.getMessage()));
            return;
        }
        char[] secret = password;
        UiAsync.load(() -> {
            try {
                BackupInfo info = backups.scheduleRestore(file, secret);
                ctx.services().remoteBackups().restored(backup);
                return new Scheduled(info, null);
            } catch (com.financeapp.infra.backup.InvalidBackupException | java.io.IOException e) {
                return new Scheduled(null, e.getMessage());
            } finally {
                if (secret != null) {
                    Arrays.fill(secret, '\0');
                }
            }
        }, scheduled -> {
            if (scheduled.error() != null) {
                Dialogs.error(owner, new IllegalArgumentException(scheduled.error()));
                return;
            }
            Dialogs.info(owner, "Restauration programmée", "Sauvegarde valide (" + scheduled.info().accounts()
                    + " compte(s), " + scheduled.info().transactions() + " opération(s)).\n"
                    + "Fermez puis relancez l'application pour l'appliquer."
                    + (secret != null ? "\nVous déverrouillerez ensuite avec le mot de passe de « " + backup.computer()
                    + " »." : ""));
            onScheduled.run();
        });
    }
}
