package com.financeapp.desktop.ui.dialogs;

import com.financeapp.core.service.BusinessException;
import com.financeapp.desktop.ui.common.FormDialog;
import com.financeapp.desktop.ui.common.UiContext;
import com.financeapp.desktop.ui.common.Widgets;
import com.financeapp.infra.security.WebBackupWriter;
import javafx.scene.control.Label;
import javafx.scene.control.PasswordField;

/**
 * Mot de passe de la copie destinee a l'application iPhone / iPad (sauvegarde sur GitHub).
 */
public final class PhoneCopyDialog extends FormDialog<char[]> {

    private final PasswordField password = new PasswordField();
    private final PasswordField confirm = new PasswordField();

    public PhoneCopyDialog(UiContext ctx, boolean replace) {
        super(ctx, "Copie pour iPhone et iPad", "Activer et envoyer");
        Label intro = Widgets.label("Choisissez le mot de passe qui ouvrira vos données sur l'iPhone ou l'iPad. Il peut "
                + "être différent de celui de l'application."
                + (replace ? " La copie actuelle est remplacée : sur l'iPhone, supprimez l'ancien profil puis récupérez "
                        + "le nouveau." : ""), "hint");
        intro.setWrapText(true);
        intro.setMaxWidth(480);
        addFullRow(intro);
        password.setPromptText(WebBackupWriter.MIN_PASSWORD_LENGTH + " caractères minimum");
        addRow("Mot de passe", password);
        addRow("Confirmation", confirm);
        Label limits = Widgets.label("Sont repris : comptes, catégories, opérations, virements, récurrences, étiquettes, "
                + "budgets, objectifs d'épargne, réglages ; les soldes actuels et le disponible réel sont identiques. "
                + "Ne sont pas repris (absents de l'application iPhone) : crédits (leurs échéances restent en récurrences), "
                + "simulations, justificatifs, historique des valeurs d'épargne, règles de catégorisation. Une opération "
                + "ventilée garde sa catégorie principale, le détail est ajouté au commentaire (le suivi d'un budget peut "
                + "alors différer légèrement). Seuls les comptes dans la devise de référence sont exportés.", "hint");
        limits.setWrapText(true);
        limits.setMaxWidth(480);
        addFullRow(limits);
        setOnShown(e -> password.requestFocus());
    }

    @Override
    protected char[] submit() {
        if (password.getText().length() < WebBackupWriter.MIN_PASSWORD_LENGTH) {
            throw new BusinessException("Le mot de passe doit contenir au moins " + WebBackupWriter.MIN_PASSWORD_LENGTH
                    + " caractères.");
        }
        if (!password.getText().equals(confirm.getText())) {
            throw new BusinessException("Les deux saisies ne correspondent pas.");
        }
        char[] result = password.getText().toCharArray();
        password.clear();
        confirm.clear();
        return result;
    }
}
