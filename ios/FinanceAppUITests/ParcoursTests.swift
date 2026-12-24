import XCTest

/// Parcours complet, ecrit comme le ferait l'utilisateur, dans un simulateur ou l'application
/// vient d'etre installee. Verifie le vrai stockage, le vrai chiffrement et le verrouillage.
final class ParcoursTests: XCTestCase {
    private let app = XCUIApplication()
    private let password = "essai simulateur 2026"

    override func setUp() {
        continueAfterFailure = false
    }

    func testParcours() {
        app.launch()
        wait(app.staticTexts["Bienvenue"])
        capture("01-bienvenue")
        type("Essai", in: app.textFields["Votre nom"])
        type("court", in: app.secureTextFields["Mot de passe maître"])
        type("court", in: app.secureTextFields["Confirmation"])
        app.buttons["Créer le profil"].tap()
        wait(app.staticTexts.containing(contains("au moins 10")).firstMatch)
        type(password, in: app.secureTextFields["Mot de passe maître"])
        type(password, in: app.secureTextFields["Confirmation"])
        app.buttons["Créer le profil"].tap()
        wait(app.staticTexts["Votre clé de récupération"])
        capture("02-cle")
        app.switches["J'ai noté ma clé en lieu sûr"].switches.firstMatch.tap()
        app.buttons["Continuer"].tap()

        // Un compte, une depense, une recurrence
        wait(app.buttons["Créer un compte"])
        capture("03-tableau-vide")
        app.buttons["Créer un compte"].tap()
        type("Compte courant", in: app.textFields["Nom"])
        type("1000", in: app.textFields["Solde actuel"])
        capture("04-compte")
        app.buttons["Enregistrer"].tap()

        add("Dépense")
        type("45,50", in: app.textFields["Montant"])
        type("Courses", in: app.textFields["Libellé"])
        capture("05-depense")
        app.buttons["Enregistrer"].tap()
        wait(text("954,50"))

        add("Virement") // sans second compte : refuse, la feuille reste ouverte
        type("10", in: app.textFields["Montant"])
        type("Épargne", in: app.textFields["Libellé"])
        app.buttons["Enregistrer"].tap()
        wait(app.alerts.firstMatch)
        capture("06-refus")
        app.alerts.buttons["OK"].tap()
        app.buttons["Annuler"].firstMatch.tap()

        open("Récurrences")
        app.buttons["Nouvelle récurrence"].firstMatch.tap()
        type("650", in: app.textFields["Montant"])
        type("Loyer", in: app.textFields["Libellé"])
        app.buttons["Enregistrer"].tap()
        wait(text("Loyer"))
        capture("07-recurrences")

        open("À venir")
        app.buttons["Valider"].firstMatch.tap()
        wait(app.navigationBars["Loyer"])
        app.navigationBars["Loyer"].buttons["Valider"].tap()
        wait(app.navigationBars["Loyer"], gone: true)
        capture("08-a-venir")

        // Chaque page s'ouvre ; les montants suivent : 1000 - 45,50 - 650
        for (page, expected) in [("Transactions", "Loyer"), ("Comptes", "304,50"), ("Disponible réel", "304,50"),
                                 ("Prévisions", "Point bas"), ("Budgets", "Aucun budget"), ("Objectifs d'épargne", "Aucun objectif"),
                                 ("Catégories", "Logement"), ("Paramètres", "Utilisateur"), ("Tableau de bord", "304,50")] {
            open(page)
            wait(text(expected))
            capture("09-\(page)")
        }

        // Fermeture complete : les donnees sont relues avec le mot de passe
        app.terminate()
        app.launch()
        let field = app.secureTextFields["Mot de passe maître"]
        type("mauvais mot de passe", in: field)
        app.buttons["Déverrouiller"].tap()
        wait(text("Mot de passe incorrect"))
        capture("10-refuse")
        type(password, in: field)
        app.buttons["Déverrouiller"].tap()
        wait(text("304,50"))
        capture("11-rouverte")

        // Verrouillage apres une minute sans toucher l'ecran, meme avec une feuille ouverte
        open("Paramètres")
        let picker = app.buttons.containing(contains("Verrouillage automatique")).firstMatch
        picker.tap()
        app.buttons["après 1 min"].tap()
        open("Tableau de bord")
        add("Dépense")
        wait(app.navigationBars["Nouvelle opération"])
        XCTAssertTrue(app.buttons["Déverrouiller"].waitForExistence(timeout: 90))
        XCTAssertFalse(app.navigationBars["Nouvelle opération"].exists)
        XCTAssertFalse(text("304,50").exists)
        capture("12-verrouillee")
    }

    // MARK: outils

    private func contains(_ s: String) -> NSPredicate { NSPredicate(format: "label CONTAINS %@", s) }

    private func text(_ s: String) -> XCUIElement {
        app.descendants(matching: .any).matching(contains(s)).firstMatch
    }

    private func wait(_ e: XCUIElement, gone: Bool = false, line: UInt = #line) {
        let ok = gone ? e.waitForNonExistence(timeout: 20) : e.waitForExistence(timeout: 20)
        if !ok {
            capture("echec")
            print(app.debugDescription)
        }
        XCTAssertTrue(ok, "\(e)", line: line)
    }

    /// Saisit puis relit : le simulateur (ou un panneau du systeme) avale parfois une frappe sans erreur. Deux reprises au plus.
    private func type(_ value: String, in field: XCUIElement, line: UInt = #line) {
        wait(field, line: line)
        for attempt in 1...3 {
            // Au bord droit : le curseur se place apres le texte deja saisi, que l'on efface ensuite.
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
            let present = field.value as? String ?? ""
            let empty = present == field.placeholderValue
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: empty ? 0 : present.count) + value)
            let entered = field.value as? String ?? ""
            if field.elementType == .secureTextField ? entered.count == value.count : entered == value {
                return
            }
            print("SAISIE INCOMPLETE, essai \(attempt) : \(field)")
        }
        capture("echec-saisie")
        XCTFail("Saisie impossible : \(field)", line: line)
    }

    private func add(_ kind: String) {
        let menu = app.buttons["Nouvelle opération"].firstMatch
        wait(menu)
        menu.tap()
        wait(app.buttons[kind].firstMatch)
        app.buttons[kind].firstMatch.tap()
    }

    /// Onglets sur iPhone, barre laterale sur iPad.
    private func open(_ page: String) {
        if app.tabBars.firstMatch.exists {
            let tab = app.tabBars.buttons[page == "Tableau de bord" ? "Accueil" : page]
            if tab.exists {
                tab.tap()
            } else {
                app.tabBars.buttons["Plus"].tap()
                if !app.navigationBars["Plus"].exists {
                    app.tabBars.buttons["Plus"].tap() // second toucher : retour a la liste
                }
                app.buttons[page].firstMatch.tap()
            }
        } else {
            let row = app.collectionViews.staticTexts[page].firstMatch
            if !row.isHittable {
                app.navigationBars.buttons.firstMatch.tap()
            }
            row.tap()
        }
        wait(app.navigationBars[page])
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
