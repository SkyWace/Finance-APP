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
        XCTAssertFalse(text("304,50").exists) // les montants disparaissent aussitot…
        wait(app.navigationBars["Nouvelle opération"], gone: true) // …la feuille, videe, a la fin de son animation
        capture("12-verrouillee")
    }

    /// Ce que le premier parcours ne couvre pas : sauvegarde relue depuis Fichiers, theme sombre,
    /// ecran tourne, frappe a vitesse humaine. Part de l'etat laisse par testParcours, ou d'un profil neuf.
    func testSauvegarde() {
        app.launch()
        if app.staticTexts["Bienvenue"].waitForExistence(timeout: 10) {
            type("Essai", in: app.textFields["Votre nom"])
            type(password, in: app.secureTextFields["Mot de passe maître"])
            type(password, in: app.secureTextFields["Confirmation"])
            app.buttons["Créer le profil"].tap()
            wait(app.staticTexts["Votre clé de récupération"])
            app.switches["J'ai noté ma clé en lieu sûr"].switches.firstMatch.tap()
            app.buttons["Continuer"].tap()
            wait(app.buttons["Créer un compte"])
            app.buttons["Créer un compte"].tap()
            type("Compte courant", in: app.textFields["Nom"])
            type("304,50", in: app.textFields["Solde actuel"])
            app.buttons["Enregistrer"].tap()
        } else {
            type(password, in: app.secureTextFields["Mot de passe maître"])
            app.buttons["Déverrouiller"].tap()
        }
        wait(text("304,50"))

        // Une lettre a la fois : a cette vitesse, aucune ne doit se perdre
        add("Virement")
        let label = app.textFields["Libellé"]
        wait(label)
        label.tap()
        for letter in "Épargne" {
            app.typeText(String(letter))
        }
        XCTAssertEqual(label.value as? String, "Épargne")
        app.buttons["Annuler"].firstMatch.tap()

        // testParcours a laisse un verrouillage a une minute : trop court pour les ecrans du systeme, dont
        // les gestes ne comptent pas (sur une machine lente, l'application se verrouille derriere Fichiers).
        open("Paramètres")
        app.buttons.containing(contains("Verrouillage automatique")).firstMatch.tap()
        app.buttons["après 30 min"].tap()

        // Theme sombre, ecran tourne
        app.buttons.containing(contains("Thème")).firstMatch.tap()
        app.buttons.matching(contains("Sombre")).firstMatch.tap()
        capture("20-sombre-parametres")
        open("Tableau de bord")
        capture("21-sombre")
        XCUIDevice.shared.orientation = .landscapeLeft
        wait(text("304,50"))
        capture("22-paysage")
        add("Dépense")
        wait(app.textFields["Montant"])
        capture("23-paysage-depense")
        app.buttons["Annuler"].firstMatch.tap()
        XCUIDevice.shared.orientation = .portrait

        // Sauvegarde dans Fichiers (ecrans du systeme : anglais ou francais selon le simulateur)
        open("Paramètres")
        scroll(to: app.buttons["Enregistrer une sauvegarde chiffrée…"]).tap()
        let files = system("Save to Files", "Enregistrer dans Fichiers")
        wait(files)
        capture("24-partage")
        files.tap()
        let save = app.navigationBars.buttons.matching(NSPredicate(format: "label IN %@", ["Save", "Enregistrer"])).firstMatch
        wait(save)
        capture("25-fichiers")
        save.tap()
        wait(save, gone: true)

        // Profil supprime, puis repris depuis la sauvegarde
        scroll(to: app.buttons["Supprimer ce profil…"]).tap()
        type(password, in: app.secureTextFields["Mot de passe maître"])
        app.buttons["Supprimer définitivement"].tap()
        wait(app.staticTexts["Bienvenue"])
        app.buttons["Importer une sauvegarde…"].tap()
        let backup = text("financeapp-sauvegarde")
        if !backup.waitForExistence(timeout: 10) { // le selecteur s'ouvre sur « Recents », vide ici
            let place = system("On My iPad", "On My iPhone", "Sur mon iPad", "Sur mon iPhone")
            let browse = app.buttons.matching(NSPredicate(format: "label IN %@", ["Browse", "Parcourir"])).firstMatch
            for _ in 0..<2 where !backup.exists && !(place.exists && place.isHittable) && browse.exists {
                browse.tap() // iPhone : onglet, puis retour a la liste des emplacements
                _ = place.waitForExistence(timeout: 5)
            }
            capture("26-choix-fichier")
            if !backup.exists {
                wait(place)
                place.tap()
            }
        }
        wait(backup)
        for attempt in 1...3 where backup.exists {
            backup.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap() // l'icone, pas le nom
            if !backup.waitForNonExistence(timeout: 8) {
                print("FICHIER NON OUVERT, essai \(attempt)")
            }
        }
        wait(app.staticTexts["Bonjour Essai"])
        type(password, in: app.secureTextFields["Mot de passe maître"])
        app.buttons["Déverrouiller"].tap()
        wait(text("304,50"))
        capture("27-reprise")
    }

    /// Profil repris d'un depot GitHub simule, puis remis a jour. Fichier produit par l'application desktop.
    func testTelechargement() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../web/src/store/fixtures/desktop-export.json").standardizedFileURL
        var file = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
        let desktopPassword = "Épargne sûre 2026 €"
        app.launchEnvironment["DEPOT_SIMULE"] = String(decoding: try JSONSerialization.data(withJSONObject: file), as: UTF8.self)
        app.launch()
        wait(app.buttons["Récupérer depuis GitHub…"])
        app.buttons["Récupérer depuis GitHub…"].tap()
        type("SkyWace/finance-sauvegardes", in: app.textFields["propriétaire/dépôt"])
        type("github_pat_ESSAI", in: app.secureTextFields["Jeton d'accès"])
        capture("30-github")
        app.buttons["Récupérer"].tap()
        wait(app.staticTexts["Bonjour Profil principal"])
        type(desktopPassword, in: app.secureTextFields["Mot de passe maître"])
        app.buttons["Déverrouiller"].tap()
        wait(app.buttons["Nouvelle opération"].firstMatch)
        open("Comptes")
        wait(text("780,00"))
        capture("31-comptes-ordinateur")
        open("Paramètres")
        scroll(to: app.buttons["Mettre à jour depuis GitHub"]).tap()
        wait(text("Déjà à jour"))

        // Une depense saisie ici, puis une copie plus recente de l'ordinateur : question, puis remplacement
        open("Tableau de bord")
        add("Dépense")
        type("12", in: app.textFields["Montant"])
        type("Saisie iPhone", in: app.textFields["Libellé"])
        app.buttons["Enregistrer"].tap()
        open("Transactions")
        wait(text("Saisie iPhone"))
        app.terminate()
        var profile = try XCTUnwrap(file["profile"] as? [String: Any])
        profile["updatedAt"] = "2027-01-02T08:30:00.123456789Z" // precision de Java
        file["profile"] = profile
        app.launchEnvironment["DEPOT_SIMULE"] = String(decoding: try JSONSerialization.data(withJSONObject: file), as: UTF8.self)
        app.launch()
        if app.staticTexts["Qui utilise FinanceApp ?"].waitForExistence(timeout: 10) {
            app.buttons["Profil principal"].tap()
        }
        type(desktopPassword, in: app.secureTextFields["Mot de passe maître"])
        app.buttons["Déverrouiller"].tap()
        wait(app.buttons["Nouvelle opération"].firstMatch)
        open("Paramètres")
        scroll(to: app.buttons["Mettre à jour depuis GitHub"]).tap() // jeton relu dans le trousseau
        wait(app.alerts.firstMatch)
        capture("32-question")
        app.alerts.buttons["Remplacer"].tap()
        wait(text("Mis à jour"))
        capture("33-mis-a-jour")
        open("Transactions")
        wait(text("Bio"))
        XCTAssertFalse(text("Saisie iPhone").exists)
    }

    /// DIAGNOSTIC
    func testFichiers() {
        for round in 1...4 {
            app.launch()
            app.buttons["Importer une sauvegarde…"].tap()
            essai("APP \(round)", app)
            let files = XCUIApplication(bundleIdentifier: "com.apple.DocumentsApp")
            files.launch()
            essai("FICHIERS \(round)", files)
            files.terminate()
        }
    }

    private func essai(_ name: String, _ a: XCUIApplication) {
        let backup = a.cells.matching(contains("financeapp-sauvegarde")).firstMatch
        let place = a.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", ["On My iPad", "On My iPhone"])).firstMatch
        let browse = a.buttons.matching(NSPredicate(format: "label == 'Browse'")).firstMatch
        if !backup.waitForExistence(timeout: 6) {
            for _ in 0..<2 where !backup.exists && !(place.exists && place.isHittable) && browse.exists {
                browse.tap()
                _ = place.waitForExistence(timeout: 5)
            }
            if !backup.exists && place.exists { place.tap() }
        }
        guard backup.waitForExistence(timeout: 10) else { print("DIAG \(name) fichier absent"); capture("absent \(name)"); return }
        sleep(3)
        let icon = backup.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        let gestures: [(String, () -> Void)] = [("toucher", { icon.tap() }), ("appui 0,2 s", { icon.press(forDuration: 0.2) }),
                                                ("element", { backup.tap() })]
        for (label, gesture) in gestures {
            gesture()
            if backup.waitForNonExistence(timeout: 6) {
                print("DIAG \(name) ouvert : \(label)")
                capture("ouvert \(name)")
                return
            }
        }
        print("DIAG \(name) ECHEC")
    }

    // MARK: outils

    /// Element d'un ecran du systeme, connu par son libelle anglais ou francais.
    private func system(_ labels: String...) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", labels)).firstMatch
    }

    private func scroll(to e: XCUIElement) -> XCUIElement {
        for _ in 0..<6 where !(e.exists && e.isHittable) {
            app.swipeUp()
        }
        return e
    }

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
