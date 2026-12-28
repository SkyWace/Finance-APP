package com.financeapp.desktop.ui.pages;

import com.financeapp.core.available.HorizonType;
import com.financeapp.core.settings.SettingsService;
import com.financeapp.desktop.ui.common.Choice;
import com.financeapp.desktop.ui.common.Dialogs;
import com.financeapp.desktop.ui.common.Formats;
import com.financeapp.desktop.ui.common.UiAsync;
import com.financeapp.desktop.ui.common.UiContext;
import com.financeapp.desktop.ui.common.Widgets;
import com.financeapp.desktop.ui.dialogs.ChangePasswordDialog;
import com.financeapp.desktop.ui.dialogs.PasswordPromptDialog;
import com.financeapp.desktop.ui.dialogs.WebExportDialog;
import com.financeapp.desktop.ui.security.RecoveryKeyPanel;
import com.financeapp.infra.backup.BackupInfo;
import com.financeapp.infra.backup.BackupService;
import com.financeapp.infra.backup.InvalidBackupException;
import com.financeapp.infra.security.InvalidSecretException;
import javafx.scene.control.Button;
import javafx.scene.control.CheckBox;
import javafx.scene.control.ComboBox;
import javafx.scene.control.Label;
import javafx.scene.control.Spinner;
import javafx.scene.layout.HBox;
import javafx.scene.layout.VBox;
import javafx.stage.FileChooser;

import java.io.File;
import java.io.IOException;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.util.Currency;
import java.util.List;

/** Parametres : calcul, confidentialite, sauvegardes, informations. */
public final class SettingsPage extends Page {

    private static final DateTimeFormatter STAMP = DateTimeFormatter.ofPattern("dd/MM/yyyy HH:mm", Formats.LOCALE);

    public SettingsPage(UiContext ctx) {
        super(ctx);
    }

    @Override
    public String title() {
        return "Paramètres";
    }

    @Override
    public void refresh() {
        content.getChildren().setAll(generalSection(), userSection(), securitySection(), privacySection(), backupSection(), remoteBackupSection(), updateSection(), aboutSection());
    }

    private VBox generalSection() {
        SettingsService settings = ctx.services().settings();
        ComboBox<String> currency = new ComboBox<>();
        currency.getItems().setAll("EUR", "CHF", "GBP", "USD", "CAD");
        currency.setValue(settings.baseCurrency().getCurrencyCode());
        currency.setOnAction(e -> {
            settings.setBaseCurrency(Currency.getInstance(currency.getValue()));
            ctx.events().fireChanged();
        });
        ComboBox<HorizonType> horizon = new ComboBox<>();
        horizon.getItems().setAll(HorizonType.values());
        horizon.setValue(settings.defaultHorizon());
        horizon.setOnAction(e -> settings.setDefaultHorizon(horizon.getValue()));
        CheckBox income = new CheckBox("Compter les revenus prévus certains dans le disponible réel");
        income.setSelected(settings.includeCertainIncome());
        income.setOnAction(e -> settings.setIncludeCertainIncome(income.isSelected()));
        return Widgets.section("Calculs",
                labeled("Devise de référence des totaux", currency),
                labeled("Échéance par défaut du disponible réel", horizon),
                income);
    }

    private VBox userSection() {
        javafx.scene.control.TextField name = new javafx.scene.control.TextField(ctx.security().profileName());
        name.setPrefColumnCount(20);
        Button rename = new Button("Renommer");
        rename.getStyleClass().add("secondary");
        rename.setOnAction(e -> {
            try {
                ctx.security().renameProfile(name.getText());
                ctx.events().fireChanged();
            } catch (IllegalArgumentException ex) {
                Dialogs.error(window(), ex);
            }
        });
        Button switchUser = new Button("Changer d'utilisateur");
        switchUser.getStyleClass().add("secondary");
        switchUser.setOnAction(e -> ctx.security().switchUser());
        Label how = Widgets.label("Chaque utilisateur de cet ordinateur a son propre profil : ses comptes, ses "
                + "sauvegardes et son mot de passe maître. Un utilisateur ne peut pas ouvrir les données d'un autre. "
                + "Pour en ajouter un : « Changer d'utilisateur », puis « Ajouter un utilisateur ». Seuls les noms "
                + "des profils sont visibles avant le déverrouillage.", "muted");
        how.setWrapText(true);
        Button delete = new Button("Supprimer ce profil…");
        delete.getStyleClass().add("danger");
        delete.setOnAction(e -> deleteProfile());
        return Widgets.section("Utilisateur", labeled("Nom affiché", Widgets.row(name, rename)),
                Widgets.row(switchUser, Widgets.spacer(), delete), how);
    }

    /** Suppression definitive du profil courant : confirmation, puis mot de passe maitre du profil. */
    private void deleteProfile() {
        String user = ctx.security().profileName();
        if (!Dialogs.confirm(window(), "Supprimer le profil « " + user + " »",
                "Toutes les données de « " + user + " » seront définitivement effacées de cet ordinateur : comptes, "
                        + "opérations, réglages, mot de passe maître et sauvegardes automatiques. Cette action est "
                        + "irréversible.\n\nLes sauvegardes exportées ailleurs ne sont pas concernées. Les autres "
                        + "utilisateurs ne sont pas touchés.", "Continuer")) {
            return;
        }
        PasswordPromptDialog.ask(window(), "Confirmer la suppression",
                "Saisissez le mot de passe maître de « " + user + " » pour supprimer définitivement ce profil.")
                .ifPresent(password -> {
                    try {
                        if (!ctx.security().checkPassword(password)) {
                            Dialogs.error(window(), new IllegalArgumentException(
                                    "Mot de passe incorrect : le profil n'a pas été supprimé."));
                            return;
                        }
                        ctx.security().deleteCurrentProfile();
                    } catch (Exception ex) {
                        Dialogs.error(window(), new IllegalStateException(
                                "La suppression n'a pas pu aller au bout : " + ex.getMessage(), ex));
                    } finally {
                        java.util.Arrays.fill(password, '\0');
                    }
                });
    }

    private VBox securitySection() {
        ComboBox<Choice<Integer>> autoLock = new ComboBox<>();
        autoLock.getItems().setAll(List.of(new Choice<>(0, "Jamais"), new Choice<>(1, "Après 1 minute"),
                new Choice<>(5, "Après 5 minutes"), new Choice<>(15, "Après 15 minutes"),
                new Choice<>(30, "Après 30 minutes"), new Choice<>(60, "Après 1 heure")));
        Widgets.select(autoLock, ctx.security().autoLockMinutesProperty().get());
        if (autoLock.getValue() == null) {
            autoLock.getSelectionModel().select(2);
        }
        autoLock.setOnAction(e -> ctx.security().autoLockMinutesProperty().set(Widgets.selected(autoLock)));

        Button lock = new Button("Verrouiller maintenant");
        lock.getStyleClass().add("secondary");
        lock.setOnAction(e -> ctx.security().lockNow());
        Button change = new Button("Changer le mot de passe maître…");
        change.getStyleClass().add("secondary");
        change.setOnAction(e -> new ChangePasswordDialog(ctx).showAndWait().ifPresent(ok ->
                Dialogs.info(window(), "Mot de passe modifié", "Votre nouveau mot de passe maître est en place.")));
        Button recovery = new Button("Générer une nouvelle clé de récupération…");
        recovery.getStyleClass().add("ghost");
        recovery.setOnAction(e -> regenerateRecoveryKey());

        Label how = Widgets.label("Vos données sont chiffrées sur le disque (SQLCipher, AES-256). Leur clé est protégée par "
                + "votre mot de passe maître (Argon2id) et par votre clé de récupération ; aucun mot de passe n'est stocké. "
                + "Au verrouillage, la clé est effacée de la mémoire. Raccourci : Ctrl+L.", "muted");
        how.setWrapText(true);
        return Widgets.section("Sécurité",
                labeled("Verrouillage automatique en cas d'inactivité", autoLock),
                Widgets.row(lock, change, recovery),
                how);
    }

    private void regenerateRecoveryKey() {
        PasswordPromptDialog.ask(window(), "Nouvelle clé de récupération",
                "L'ancienne clé de récupération cessera de fonctionner. Confirmez avec votre mot de passe maître.")
                .ifPresent(password -> {
                    try {
                        char[] key = ctx.security().vault().regenerateRecoveryKey(password);
                        javafx.scene.control.Dialog<Void> dialog = new javafx.scene.control.Dialog<>();
                        dialog.setTitle("Nouvelle clé de récupération");
                        Dialogs.style(dialog.getDialogPane(), window(), dialog);
                        dialog.getDialogPane().getButtonTypes().add(javafx.scene.control.ButtonType.CLOSE);
                        javafx.scene.Node closeButton = dialog.getDialogPane().lookupButton(javafx.scene.control.ButtonType.CLOSE);
                        closeButton.setVisible(false);
                        closeButton.setManaged(false);
                        dialog.getDialogPane().setContent(RecoveryKeyPanel.build(key, "Terminer", () -> {
                            java.util.Arrays.fill(key, '\0');
                            dialog.close();
                        }));
                        dialog.showAndWait();
                    } catch (InvalidSecretException ex) {
                        Dialogs.error(window(), new IllegalArgumentException("Mot de passe incorrect."));
                    } catch (IOException ex) {
                        Dialogs.error(window(), ex);
                    } finally {
                        java.util.Arrays.fill(password, '\0');
                    }
                });
    }

    private VBox privacySection() {
        CheckBox privacy = new CheckBox("Masquer tous les montants (mode confidentialité)");
        privacy.selectedProperty().bindBidirectional(ctx.formats().privacyProperty());
        Label hint = Widgets.label("Raccourci : Ctrl+M, utilisable depuis n'importe quel écran (partage d'écran, lieu public).", "muted");
        Label local = Widgets.label(ctx.services().remoteBackups().config().isPresent()
                ? "Les données restent sur cet ordinateur. Seule une sauvegarde chiffrée part, à votre demande, dans votre "
                + "dépôt GitHub privé (section Sauvegarde sur GitHub). Aucune télémétrie."
                : "Les données restent sur cet ordinateur : aucune donnée financière n'est envoyée à un serveur, aucune "
                + "télémétrie.", "muted");
        local.setWrapText(true);
        return Widgets.section("Confidentialité", privacy, hint, local);
    }

    /** Place occupee par les justificatifs : ils sont dans la base, donc dans chaque sauvegarde. */
    private Label attachmentsUsage() {
        var usage = ctx.services().attachments().usage();
        Label label = Widgets.label(usage.count() == 0
                ? "Justificatifs : aucun. Ceux que vous joindrez aux opérations seront chiffrés avec vos données "
                        + "et inclus dans chaque sauvegarde."
                : "Justificatifs : " + usage.count() + (usage.count() > 1 ? " fichiers, " : " fichier, ")
                        + com.financeapp.desktop.ui.common.AttachmentsPane.size(usage.bytes())
                        + " — chiffrés avec vos données et inclus dans chaque sauvegarde.", "muted");
        label.setWrapText(true);
        return label;
    }

    private VBox backupSection() {
        SettingsService settings = ctx.services().settings();
        BackupService backups = ctx.services().backups();

        CheckBox auto = new CheckBox("Sauvegarde automatique à chaque fermeture de l'application");
        auto.setSelected(settings.autoBackupEnabled());
        auto.setOnAction(e -> settings.setAutoBackupEnabled(auto.isSelected()));
        Spinner<Integer> keep = new Spinner<>(SettingsService.MIN_BACKUPS_KEPT, 100, settings.autoBackupKeep());
        keep.setEditable(true);
        keep.setPrefWidth(90);
        keep.valueProperty().addListener((o, old, v) -> settings.setAutoBackupKeep(v));

        Button now = new Button("Sauvegarder maintenant");
        now.getStyleClass().add("secondary");
        now.setOnAction(e -> run(() -> {
            backups.createAutomaticBackup(settings.autoBackupKeep());
            refresh();
        }));
        Button export = new Button("Exporter une sauvegarde…");
        export.getStyleClass().add("secondary");
        export.setOnAction(e -> exportBackup());
        Button exportWeb = new Button("Exporter pour la version web…");
        exportWeb.getStyleClass().add("ghost");
        exportWeb.setTooltip(new javafx.scene.control.Tooltip("Fichier chiffré à restaurer sur le site FinanceApp"));
        exportWeb.setOnAction(e -> exportForWeb());
        Button importWeb = new Button("Importer depuis la version web…");
        importWeb.getStyleClass().add("ghost");
        importWeb.setTooltip(new javafx.scene.control.Tooltip(
                "Reprendre les opérations saisies sur le site (sauvegarde téléchargée depuis le site)"));
        importWeb.setOnAction(e -> importFromWeb());
        Button restore = new Button("Restaurer depuis un fichier…");
        restore.getStyleClass().add("ghost");
        restore.setOnAction(e -> {
            FileChooser chooser = chooser("Choisir une sauvegarde à restaurer");
            File file = chooser.showOpenDialog(window());
            if (file != null) {
                restore(file);
            }
        });

        VBox list = new VBox(4);
        try {
            List<BackupInfo> infos = backups.listBackups();
            for (BackupInfo info : infos.stream().limit(15).toList()) {
                Button restoreThis = new Button("Restaurer");
                restoreThis.getStyleClass().addAll("ghost", "compact");
                restoreThis.setOnAction(e -> restore(info.file().toFile()));
                String when = STAMP.format(LocalDateTime.ofInstant(info.modifiedAt(), ZoneId.systemDefault()));
                String detail = info.sameKey()
                        ? info.accounts() + " compte(s) · " + info.transactions() + " opération(s) · " + (info.sizeBytes() / 1024) + " Ko"
                        : "chiffrée avec une autre clé : mot de passe de la sauvegarde requis · " + (info.sizeBytes() / 1024) + " Ko";
                HBox row = Widgets.row(Widgets.label(when, "op-label"),
                        Widgets.badge(info.automatic() ? "auto" : "manuelle", info.automatic() ? "neutral" : "info"),
                        Widgets.label(detail, "op-detail"),
                        Widgets.spacer(), restoreThis);
                row.getStyleClass().add("op-row");
                list.getChildren().add(row);
            }
            if (infos.isEmpty()) {
                list.getChildren().add(Widgets.emptyState("Aucune sauvegarde pour l'instant."));
            }
        } catch (IOException e) {
            list.getChildren().add(Widgets.emptyState("Impossible de lire le dossier des sauvegardes."));
        }

        VBox box = Widgets.section("Sauvegardes",
                auto,
                labeled("Nombre de sauvegardes automatiques conservées", keep),
                Widgets.row(now, export, restore),
                Widgets.row(exportWeb, importWeb),
                Widgets.label("Dossier : " + ctx.services().directories().backupsDir(), "muted"),
                attachmentsUsage(),
                list);
        if (backups.hasPendingRestore()) {
            Button cancel = new Button("Annuler la restauration");
            cancel.getStyleClass().addAll("ghost", "compact");
            cancel.setOnAction(e -> run(() -> {
                backups.cancelPendingRestore();
                refresh();
            }));
            box.getChildren().add(1, Widgets.row(Widgets.badge("Restauration programmée : elle sera appliquée au prochain démarrage", "warning"), cancel));
        }
        return box;
    }

    /** Resultat d'une verification : nouvelle version, a jour, ou erreur reseau (jamais d'exception affichee). */
    private record UpdateResult(java.util.Optional<com.financeapp.core.update.AvailableRelease> release, String error) {
    }

    /** Resultat d'une operation reseau (hors du fil de l'interface). */
    private record RemoteOutcome(String message, String error) {
    }

    /**
     * Sauvegarde dans un depot GitHub prive de l'utilisateur, pour passer d'un ordinateur a
     * l'autre. Desactivee par defaut ; jeton conserve dans la base chiffree.
     */
    private VBox remoteBackupSection() {
        var remote = ctx.services().remoteBackups();
        var config = remote.config();
        Label intro = Widgets.label("Facultatif, désactivé par défaut. Envoie vos sauvegardes chiffrées (comme celles "
                + "ci-dessus) dans un dépôt GitHub privé qui vous appartient, pour retrouver vos données sur un autre "
                + "ordinateur. Rien n'est lisible sans votre mot de passe maître ; aucun identifiant bancaire n'est envoyé.",
                "muted");
        intro.setWrapText(true);
        Label result = Widgets.label("", "op-detail");
        result.setWrapText(true);
        result.managedProperty().bind(result.textProperty().isNotEmpty());

        if (config.isEmpty()) {
            javafx.scene.control.TextField repository = new javafx.scene.control.TextField(ctx.services().settings().remoteBackupRepository());
            repository.setPromptText("propriétaire/dépôt, ex. SkyWace/finance-sauvegardes");
            repository.setPrefColumnCount(28);
            javafx.scene.control.TextField folder = new javafx.scene.control.TextField(ctx.services().settings().remoteBackupFolder());
            folder.setPrefColumnCount(14);
            javafx.scene.control.PasswordField token = new javafx.scene.control.PasswordField();
            token.setPromptText("github_pat_…");
            token.setPrefColumnCount(28);
            Button enable = new Button("Vérifier et activer");
            enable.getStyleClass().add("secondary");
            enable.setOnAction(e -> {
                com.financeapp.core.backup.RemoteBackupConfig candidate;
                try {
                    candidate = com.financeapp.core.backup.RemoteBackupConfig.of(repository.getText(), folder.getText(),
                            token.getText());
                } catch (IllegalArgumentException ex) {
                    result.setText(ex.getMessage());
                    return;
                }
                enable.setDisable(true);
                result.setText("Vérification du dépôt…");
                UiAsync.load(() -> {
                    try {
                        remote.enable(candidate);
                        var sent = remote.uploadNow();
                        return new RemoteOutcome("Activé. Première sauvegarde envoyée : " + sent.name(), null);
                    } catch (IllegalArgumentException | java.io.IOException ex) {
                        return new RemoteOutcome(null, ex.getMessage());
                    }
                }, outcome -> {
                    enable.setDisable(false);
                    if (outcome.error() != null) {
                        result.setText(outcome.error());
                    } else {
                        token.clear();
                        refresh();
                    }
                });
            });
            Label help = Widgets.label("Préparation, une seule fois : 1) sur github.com, créez un dépôt PRIVÉ (ex. "
                    + "« finance-sauvegardes ») ; 2) Settings › Developer settings › Personal access tokens › Fine-grained "
                    + "tokens : jeton limité à ce dépôt, autorisation « Contents : Read and write » ; 3) collez-le ici. Un "
                    + "dépôt public est refusé. Sur l'autre ordinateur, mêmes réglages : la sauvegarde la plus récente "
                    + "vous est proposée à l'ouverture.", "muted");
            help.setWrapText(true);
            return Widgets.section("Sauvegarde sur GitHub", intro,
                    labeled("Dépôt GitHub privé", repository),
                    labeled("Dossier dans le dépôt", folder),
                    labeled("Jeton d'accès (fine-grained)", token),
                    Widgets.row(enable), result, help);
        }

        var status = remote.status();
        java.time.format.DateTimeFormatter when = java.time.format.DateTimeFormatter.ofPattern("dd/MM/yyyy 'à' HH:mm",
                Formats.LOCALE);
        Label state = Widgets.label("Activée : " + com.financeapp.infra.backup.RemoteBackupService.describe(config.get())
                + " · cet ordinateur : « " + remote.computerName() + " »", "op-label");
        state.setWrapText(true);
        Label last = Widgets.label(status.lastUpload().map(t -> "Dernier envoi le "
                + when.format(java.time.LocalDateTime.ofInstant(t, java.time.ZoneId.systemDefault()))).orElse("Aucun envoi "
                + "depuis cet ordinateur pour l'instant.") + " Envoi automatique à chaque fermeture de l'application ; "
                + "les " + com.financeapp.infra.backup.RemoteBackupService.KEEP + " plus récentes sont gardées dans le dépôt.",
                "muted");
        last.setWrapText(true);
        Label error = Widgets.label(status.lastError().map(m -> "⚠ Dernier envoi échoué : " + m).orElse(""),
                "amount-negative");
        error.setWrapText(true);
        error.managedProperty().bind(error.textProperty().isNotEmpty());

        Button now = new Button("Envoyer maintenant");
        now.getStyleClass().add("secondary");
        now.setOnAction(e -> {
            now.setDisable(true);
            result.setText("Envoi en cours…");
            UiAsync.load(() -> {
                try {
                    return new RemoteOutcome("Sauvegarde envoyée : " + remote.uploadNow().name(), null);
                } catch (java.io.IOException | RuntimeException ex) {
                    return new RemoteOutcome(null, ex.getMessage());
                }
            }, outcome -> refresh()); // l'etat (dernier envoi ou erreur) est relu
        });
        Button restore = new Button("Restaurer depuis GitHub…");
        restore.getStyleClass().add("ghost");
        restore.setOnAction(e -> {
            restore.setDisable(true);
            result.setText("Lecture du dépôt…");
            UiAsync.load(() -> {
                try {
                    return remote.list();
                } catch (java.io.IOException | RuntimeException ex) {
                    return java.util.List.<com.financeapp.infra.backup.RemoteBackupService.RemoteBackup>of();
                }
            }, list -> {
                restore.setDisable(false);
                result.setText("");
                if (list.isEmpty()) {
                    result.setText("Aucune sauvegarde dans le dépôt (ou dépôt inaccessible).");
                    return;
                }
                javafx.scene.control.ChoiceDialog<Choice<com.financeapp.infra.backup.RemoteBackupService.RemoteBackup>> choose =
                        new javafx.scene.control.ChoiceDialog<>();
                list.forEach(b -> choose.getItems().add(new Choice<>(b,
                        com.financeapp.desktop.ui.dialogs.RemoteRestore.describe(b).replaceFirst("^faite sur ", "")
                                + " · " + Math.max(1, b.size() / 1024) + " Ko")));
                choose.setSelectedItem(choose.getItems().get(0));
                choose.setTitle("Restaurer depuis GitHub");
                choose.setHeaderText(null);
                choose.setContentText("Sauvegarde :");
                Dialogs.style(choose.getDialogPane(), window(), choose);
                choose.showAndWait().ifPresent(c -> com.financeapp.desktop.ui.dialogs.RemoteRestore.start(ctx, window(),
                        c.value(), this::refresh));
            });
        });
        Button disable = new Button("Désactiver");
        disable.getStyleClass().add("ghost");
        disable.setOnAction(e -> {
            if (Dialogs.confirm(window(), "Désactiver la sauvegarde sur GitHub", "Plus rien ne sera envoyé et le jeton "
                    + "sera effacé de cet ordinateur. Les sauvegardes déjà envoyées restent dans le dépôt (supprimez-les "
                    + "sur github.com si besoin).", "Désactiver")) {
                remote.disable();
                refresh();
            }
        });
        return Widgets.section("Sauvegarde sur GitHub", intro, state, last, error, Widgets.row(now, restore, disable),
                phoneCopyBox(result), result);
    }

    /** Resultat de l'activation de la copie pour iPhone : cle de recuperation, ou erreur. */
    private record PhoneOutcome(String recoveryKey, String error) {
    }

    /** Copie lisible par l'application iPhone / iPad, jointe a chaque envoi. */
    private VBox phoneCopyBox(Label result) {
        var remote = ctx.services().remoteBackups();
        boolean enabled = remote.phoneCopyEnabled();
        Label title = Widgets.label(enabled ? "iPhone et iPad : copie jointe à chaque envoi" : "iPhone et iPad", "op-label");
        Label how = Widgets.label(enabled
                ? "Dans l'application iPhone : « Récupérer depuis GitHub… » la première fois, puis Paramètres → « Mettre à "
                        + "jour depuis GitHub »."
                : "Joint à chaque envoi une copie chiffrée que l'application iPhone / iPad peut télécharger, avec un mot de "
                        + "passe que vous choisissez pour elle.", "muted");
        how.setWrapText(true);
        Button define = new Button(enabled ? "Redéfinir le mot de passe iPhone…" : "Activer pour iPhone / iPad…");
        define.getStyleClass().add(enabled ? "ghost" : "secondary");
        define.setOnAction(e -> new com.financeapp.desktop.ui.dialogs.PhoneCopyDialog(ctx, enabled).showAndWait()
                .ifPresent(password -> {
                    define.setDisable(true);
                    result.setText("Envoi en cours…");
                    String profile = ctx.security().profileName();
                    UiAsync.load(() -> {
                        String key = null;
                        try {
                            key = remote.enablePhoneCopy(profile, password);
                            remote.uploadNow();
                            return new PhoneOutcome(key, remote.status().lastError().orElse(null));
                        } catch (java.io.IOException | RuntimeException ex) {
                            return new PhoneOutcome(key, ex.getMessage());
                        } finally {
                            java.util.Arrays.fill(password, '\0');
                        }
                    }, outcome -> {
                        if (outcome.recoveryKey() != null) {
                            showRecoveryKey("Copie pour iPhone", (outcome.error() == null ? "Copie envoyée."
                                    : "Copie activée, mais l'envoi a échoué : " + outcome.error() + "\nRéessayez avec "
                                            + "« Envoyer maintenant ».")
                                    + "\nSur l'iPhone : « Récupérer depuis GitHub… », puis le mot de passe choisi. Si vous "
                                    + "l'oubliez, la clé ci-dessous ouvrira le profil sur l'iPhone.",
                                    outcome.recoveryKey().toCharArray());
                            refresh();
                        } else {
                            define.setDisable(false);
                            result.setText(outcome.error());
                        }
                    });
                }));
        javafx.scene.layout.HBox buttons = Widgets.row(define);
        if (enabled) {
            Button stop = new Button("Arrêter la copie");
            stop.getStyleClass().add("ghost");
            stop.setOnAction(e -> {
                if (!Dialogs.confirm(window(), "Arrêter la copie pour iPhone", "Le fichier sera retiré du dépôt. "
                        + "L'application iPhone garde les données déjà récupérées, sans nouvelle mise à jour.", "Arrêter")) {
                    return;
                }
                stop.setDisable(true);
                UiAsync.load(() -> {
                    try {
                        remote.disablePhoneCopy();
                        return new RemoteOutcome("", null);
                    } catch (java.io.IOException | RuntimeException ex) {
                        return new RemoteOutcome(null, ex.getMessage());
                    }
                }, outcome -> {
                    if (outcome.error() != null) {
                        stop.setDisable(false);
                        result.setText(outcome.error());
                    } else {
                        refresh();
                    }
                });
            });
            buttons.getChildren().add(stop);
        }
        return new VBox(8, title, how, buttons);
    }

    /** Montre une seule fois la cle de recuperation d'un profil web ou iPhone (effacee ensuite). */
    private void showRecoveryKey(String title, String text, char[] key) {
        javafx.scene.control.Dialog<Void> dialog = new javafx.scene.control.Dialog<>();
        dialog.setTitle(title);
        Dialogs.style(dialog.getDialogPane(), window(), dialog);
        dialog.getDialogPane().getButtonTypes().add(javafx.scene.control.ButtonType.CLOSE);
        javafx.scene.Node closeButton = dialog.getDialogPane().lookupButton(javafx.scene.control.ButtonType.CLOSE);
        closeButton.setVisible(false);
        closeButton.setManaged(false);
        Label summary = Widgets.label(text, "hint");
        summary.setWrapText(true);
        summary.setMaxWidth(520);
        dialog.getDialogPane().setContent(new VBox(14, summary, RecoveryKeyPanel.build(key, "Terminer", () -> {
            java.util.Arrays.fill(key, '\0');
            dialog.close();
        })));
        dialog.showAndWait();
    }

    private VBox updateSection() {
        var updates = ctx.services().updates();
        CheckBox auto = new CheckBox("Vérifier les nouvelles versions à l'ouverture (au plus une fois par jour)");
        auto.setSelected(updates.autoCheckEnabled());
        auto.setOnAction(e -> updates.setAutoCheckEnabled(auto.isSelected()));
        Label result = Widgets.label("", "op-detail");
        result.setWrapText(true);
        Button open = new Button("Voir la nouvelle version");
        open.getStyleClass().add("primary");
        open.setVisible(false);
        open.setManaged(false);
        Button check = new Button("Vérifier maintenant");
        check.getStyleClass().add("secondary");
        check.setOnAction(e -> {
            check.setDisable(true);
            open.setVisible(false);
            open.setManaged(false);
            result.setText("Vérification en cours…");
            UiAsync.load(() -> {
                try {
                    return new UpdateResult(updates.checkNow(), null);
                } catch (java.io.IOException ex) {
                    return new UpdateResult(java.util.Optional.empty(), ex.getMessage());
                }
            }, r -> {
                check.setDisable(false);
                if (r.error() != null) {
                    result.setText("Vérification impossible : " + r.error()
                            + ". Vérifiez la connexion à Internet, puis réessayez.");
                } else if (r.release().isPresent()) {
                    var rel = r.release().get();
                    result.setText("Nouvelle version disponible : " + rel.version()
                            + (rel.publishedOn() == null ? "" : ", publiée le " + Formats.date(rel.publishedOn())) + ".");
                    open.setOnAction(x -> com.financeapp.desktop.ui.common.Browser.open(rel.pageUrl()));
                    open.setVisible(true);
                    open.setManaged(true);
                } else {
                    result.setText("Vous utilisez la dernière version.");
                }
            });
        });
        Label how = Widgets.label("La vérification interroge la page des versions publiées sur GitHub. Aucune donnée "
                + "(financière ou personnelle) n'est envoyée, et rien n'est téléchargé ni installé automatiquement : "
                + "vous choisissez d'ouvrir la page de la nouvelle version. Désactivée par défaut.", "muted");
        how.setWrapText(true);
        return Widgets.section("Mises à jour",
                Widgets.label("Version installée : " + updates.currentVersion(), "op-label"),
                auto, Widgets.row(check, open), result, how);
    }

    private VBox aboutSection() {
        var p = ctx.services().properties();
        return Widgets.section("À propos",
                Widgets.label(p.name() + " — version " + p.version(), "op-label"),
                Widgets.label("Données : " + ctx.services().directories().root(), "muted"),
                Widgets.label("Journaux techniques (sans données financières) : " + ctx.services().directories().logsDir(), "muted"));
    }

    /** Fichier chiffre au format de la version web, avec sa cle de recuperation. */
    /** Resultat du dechiffrement (hors du fil de l'interface : la derivation du mot de passe prend du temps). */
    private record WebFile(com.financeapp.infra.security.WebBackupReader.Content content, String error) {
    }

    private void importFromWeb() {
        FileChooser chooser = new FileChooser();
        chooser.setTitle("Sauvegarde téléchargée depuis le site");
        chooser.getExtensionFilters().add(new FileChooser.ExtensionFilter("Sauvegarde du site (*.json)", "*.json"));
        File file = chooser.showOpenDialog(window());
        if (file == null) {
            return;
        }
        String text;
        String profile;
        try {
            if (file.length() > com.financeapp.infra.security.WebBackupReader.MAX_FILE_SIZE) {
                throw new com.financeapp.infra.security.WebBackupReader.NotAWebBackupException(
                        "Fichier trop volumineux pour une sauvegarde du site.");
            }
            text = java.nio.file.Files.readString(file.toPath(), java.nio.charset.StandardCharsets.UTF_8);
            profile = com.financeapp.infra.security.WebBackupReader.profileName(text);
        } catch (com.financeapp.infra.security.WebBackupReader.NotAWebBackupException ex) {
            Dialogs.error(window(), new com.financeapp.core.service.BusinessException(ex.getMessage()));
            return;
        } catch (java.io.IOException | java.io.UncheckedIOException ex) {
            Dialogs.error(window(), new com.financeapp.core.service.BusinessException(
                    "Impossible de lire ce fichier (ce n'est pas une sauvegarde du site ?)."));
            return;
        }
        com.financeapp.desktop.ui.dialogs.PasswordPromptDialog.ask(window(), "Importer depuis la version web",
                "Mot de passe du profil « " + profile + " » sur le site (celui qui protège ce profil dans le "
                        + "navigateur).").ifPresent(password -> UiAsync.load(() -> {
            try {
                return new WebFile(com.financeapp.infra.security.WebBackupReader.read(text, password), null);
            } catch (java.security.GeneralSecurityException ex) {
                return new WebFile(null, "Mot de passe incorrect, ou fichier modifié depuis son téléchargement.");
            } catch (com.financeapp.infra.security.WebBackupReader.NotAWebBackupException ex) {
                return new WebFile(null, ex.getMessage());
            } finally {
                java.util.Arrays.fill(password, '\0');
            }
        }, loaded -> {
            if (loaded.error() != null) {
                Dialogs.error(window(), new com.financeapp.core.service.BusinessException(loaded.error()));
                return;
            }
            new com.financeapp.desktop.ui.dialogs.WebImportDialog(ctx, profile, loaded.content().dataJson(), file.getName())
                    .showAndWait().ifPresent(r -> {
                        ctx.events().fireChanged();
                        Dialogs.info(window(), "Import terminé", r.created() + " opération(s) ajoutée(s), " + r.realized()
                                + " opération(s) prévue(s) passée(s) à « effectuée »"
                                + (r.accountsCreated() > 0 ? ", " + r.accountsCreated() + " compte(s) créé(s)" : "")
                                + (r.categoriesCreated() > 0 ? ", " + r.categoriesCreated() + " catégorie(s) créée(s)" : "")
                                + ".\nPour annuler : écran Imports → « Défaire cet import ».");
                    });
        }));
    }

    private void exportForWeb() {
        new WebExportDialog(ctx).showAndWait().ifPresent(password -> {
            try {
                FileChooser chooser = new FileChooser();
                chooser.setTitle("Exporter pour la version web");
                chooser.getExtensionFilters().add(new FileChooser.ExtensionFilter("Sauvegarde web (*.json)", "*.json"));
                chooser.setInitialFileName(ctx.services().properties().id() + "-web-"
                        + DateTimeFormatter.ofPattern("yyyy-MM-dd").format(ctx.services().planning().today()) + ".json");
                File file = chooser.showSaveDialog(window());
                if (file == null) {
                    return;
                }
                var export = ctx.services().webExport().export();
                var result = new com.financeapp.infra.security.WebBackupWriter()
                        .write(ctx.security().profileName(), export.json(), password);
                java.nio.file.Files.writeString(file.toPath(), result.json(), java.nio.charset.StandardCharsets.UTF_8);
                var r = export.report();
                String details = r.accounts() + " compte(s), " + r.transactions() + " opération(s), " + r.rules()
                        + " récurrence(s), " + r.categories() + " catégorie(s), " + r.budgets() + " budget(s), "
                        + r.goals() + " objectif(s) exportés dans « " + file.getName() + " »."
                        + (r.skippedAccounts() > 0 ? "\nNon exportés (autre devise) : " + r.skippedAccounts()
                                + " compte(s), " + r.skippedTransactions() + " opération(s), " + r.skippedRules()
                                + " récurrence(s)." : "")
                        + (r.splitsSimplified() > 0 ? "\n" + r.splitsSimplified()
                                + " ventilation(s) simplifiée(s) : détail dans le commentaire." : "");
                showRecoveryKey("Exporté pour la version web", details + "\nSur le site : Paramètres → « Importer depuis "
                        + "l'application desktop » (ou « Importer une sauvegarde » sur l'écran d'accueil), puis le mot de "
                        + "passe choisi. Si vous l'oubliez, la clé ci-dessous ouvrira ce profil web.",
                        result.recoveryKey().toCharArray());
            } catch (IOException | java.security.GeneralSecurityException | RuntimeException ex) {
                Dialogs.error(window(), ex);
            } finally {
                java.util.Arrays.fill(password, '\0');
            }
        });
    }

    private void exportBackup() {
        FileChooser chooser = chooser("Exporter une sauvegarde");
        chooser.setInitialFileName(ctx.services().properties().id() + "-sauvegarde-"
                + DateTimeFormatter.ofPattern("yyyy-MM-dd").format(ctx.services().planning().today()) + ".db");
        File file = chooser.showSaveDialog(window());
        if (file != null) {
            run(() -> {
                BackupInfo info = ctx.services().backups().exportTo(file.toPath());
                Dialogs.info(window(), "Sauvegarde exportée", "Sauvegarde vérifiée et enregistrée :\n" + info.file());
            });
        }
    }

    private void restore(File file) {
        BackupService backups = ctx.services().backups();
        BackupService.RestoreRequirement requirement;
        try {
            requirement = backups.restoreRequirement(file.toPath());
        } catch (InvalidBackupException e) {
            Dialogs.error(window(), new IllegalArgumentException(e.getMessage()));
            return;
        }
        if (!Dialogs.confirm(window(), "Restaurer une sauvegarde",
                "Les données actuelles seront remplacées par celles de « " + file.getName() + " » au prochain démarrage.\n"
                        + "Une copie de sécurité des données actuelles sera faite automatiquement.", "Programmer la restauration")) {
            return;
        }
        char[] password = null;
        if (requirement == BackupService.RestoreRequirement.BACKUP_PASSWORD) {
            password = PasswordPromptDialog.ask(window(), "Mot de passe de la sauvegarde",
                    "Cette sauvegarde a été chiffrée avec une autre clé (autre installation, ou avant une réinitialisation). "
                            + "Saisissez le mot de passe maître en vigueur lors de sa création.").orElse(null);
            if (password == null) {
                return;
            }
        }
        char[] secret = password;
        run(() -> {
            try {
                BackupInfo info = backups.scheduleRestore(file.toPath(), secret);
                Dialogs.info(window(), "Restauration programmée", "Sauvegarde valide (" + info.accounts() + " compte(s), "
                        + info.transactions() + " opération(s)).\nFermez puis relancez l'application pour l'appliquer."
                        + (secret != null ? "\nVous déverrouillerez ensuite avec le mot de passe de cette sauvegarde." : ""));
                refresh();
            } finally {
                if (secret != null) {
                    java.util.Arrays.fill(secret, '\0');
                }
            }
        });
    }

    private FileChooser chooser(String title) {
        FileChooser chooser = new FileChooser();
        chooser.setTitle(title);
        chooser.getExtensionFilters().add(new FileChooser.ExtensionFilter("Sauvegarde (*.db)", "*.db"));
        return chooser;
    }

    private HBox labeled(String label, javafx.scene.Node control) {
        return Widgets.row(Widgets.label(label, "form-label"), Widgets.spacer(), control);
    }

    private interface IoAction {
        void run() throws IOException, InvalidBackupException;
    }

    private void run(IoAction action) {
        try {
            action.run();
        } catch (InvalidBackupException e) {
            Dialogs.error(window(), new IllegalArgumentException(e.getMessage()));
        } catch (IOException | RuntimeException e) {
            Dialogs.error(window(), e);
        }
    }
}
