import XCTest

/// Onglet Séances, avec des données d'essai (voir DemoGym.swift).
final class SeancesTests: XCTestCase {
    private let app = XCUIApplication()
    private let base = ["-essai", "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR"]

    override func setUp() { continueAfterFailure = false }

    private func capture(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private var lastShot = Date.distantPast

    override func record(_ issue: XCTIssue) {
        // XCTest passe aussi ici à chaque recherche sans résultat : une capture à la fois, sinon une bannière a le temps de partir
        if Date().timeIntervalSince(lastShot) > 5 {
            lastShot = Date()
            print("ÉCRAN AU MOMENT DE L'ÉCHEC\n\(app.debugDescription)")
            capture("echec")
        }
        super.record(issue)
    }

    private func launch(_ more: [String] = []) {
        app.terminate()
        app.launchArguments = base + more
        app.launch()
        app.buttons["Séances"].tap()
    }

    private func wait(_ e: XCUIElement, _ seconds: Double = 8) { XCTAssertTrue(e.waitForExistence(timeout: seconds), "introuvable : \(e)") }

    private func reveal(_ e: XCUIElement) {
        for _ in 0..<10 where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(e.isHittable, "introuvable : \(e)")
    }

    private func button(_ start: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch }
    private func text(_ part: String) -> XCUIElement { app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch }
    private func back() { app.navigationBars.buttons.firstMatch.tap() }

    /// App neuve avec les séances et les routines d'essai.
    private func takeOver(_ more: [String] = []) {
        launch(["-essai-neuf", "-essai-seances"] + more)
        wait(button("Prochaine séance"), 15)
    }

    private func folder(_ name: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND value IN {'ouvert', 'fermé'}", name)).firstMatch }

    private func openFolder(_ name: String = "Salle") {
        let f = folder(name)
        wait(f)
        if f.value as? String == "fermé" { reveal(f); f.tap() }
    }

    private func measures() {
        // Le poids sert à estimer les calories de chaque séance
        app.buttons["Réglages"].tap()
        app.buttons["Mes mesures"].tap()
        let weight = app.textFields["Poids (kg)"], height = app.textFields["Taille (cm)"]
        wait(weight)
        if weight.value as? String != "70" {
            weight.tap()
            weight.typeText("70")
            height.tap()
            height.typeText("175")
            app.buttons["OK"].tap()
        }
        reveal(app.buttons["Enregistrer"])
        app.buttons["Enregistrer"].tap()
    }

    /// Objectif du jour « Sèche repos », lié à « Sèche sport ».
    private func linkTargets() {
        app.buttons["Aujourd'hui"].tap()
        button("Type de jour").tap()
        app.buttons["Sèche repos"].tap()
        app.buttons["Réglages"].tap()
        app.buttons["Objectifs"].tap()
        wait(app.buttons["Lier deux objectifs"])
        app.buttons["Lier deux objectifs"].tap()
        app.buttons["Objectif de repos"].tap()
        app.buttons["Sèche repos"].firstMatch.tap()
        app.buttons["Objectif de séance"].tap()
        app.buttons["Sèche sport"].firstMatch.tap()
        wait(app.buttons["Retirer ce lien"])
    }

    /// Question d'iOS au premier repos : refusée, pour vérifier que le minuteur marche sans.
    private func refuseNotifications() {
        let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if alert.waitForExistence(timeout: 3) { alert.buttons.firstMatch.tap() }
    }

    func testReprisePuisRoutines() {
        takeOver()
        capture("02-routines")
        XCTAssertFalse(text("Hevy").exists)

        openFolder()
        button("Haut du corps, Pecs et dos").tap()
        wait(app.navigationBars["Haut du corps"])
        capture("03-routine")
        app.buttons["jeudi"].tap()
        XCTAssertTrue(app.buttons["jeudi"].isSelected)
        button("Développé couché").tap()
        wait(app.staticTexts["Séries prévues"])
        capture("04-exercice-de-routine")
        let weight = app.textFields["Poids, série 1"]
        weight.tap()
        weight.typeText("24,5")
        app.buttons["OK"].tap()
        app.buttons["15 secondes de repos en plus"].tap()
        wait(app.staticTexts["1:30"])
        back()
        wait(text("22 à 24,5 kg · repos 1:30"))

        reveal(app.buttons["Ajouter un exercice"])
        app.buttons["Ajouter un exercice"].tap()
        wait(app.textFields["Chercher un exercice"])
        app.textFields["Chercher un exercice"].tap()
        app.textFields["Chercher un exercice"].typeText("planche")
        wait(button("Planche"))
        capture("05-ajouter-un-exercice")
        button("Planche").tap()
        wait(app.staticTexts["7 exercices"])

        // Tout reste après une fermeture complète
        launch()
        button("Haut du corps, Pecs et dos").tap()
        wait(app.staticTexts["7 exercices"])
        XCTAssertTrue(app.buttons["jeudi"].isSelected)
        app.buttons["Modifier la routine"].tap()
        app.buttons["Supprimer"].tap()
        app.buttons["Supprimer"].firstMatch.tap()
        wait(app.staticTexts["Mes routines"])
        XCTAssertFalse(button("Haut du corps, Pecs et dos").exists)

        app.buttons["Ajouter une routine ou un dossier"].tap()
        app.buttons["Nouvelle routine"].tap()
        wait(app.textFields["Nom"])
        app.textFields["Nom"].typeText("Bras")
        app.buttons["Enregistrer"].tap()
        wait(app.navigationBars["Bras"])
        wait(app.staticTexts["0 exercice"])
    }

    func testHistorique() {
        takeOver()
        measures()
        app.buttons["Séances"].tap()
        app.buttons["Historique"].tap()
        wait(app.buttons["Toutes mes séances (34)"])
        capture("06-historique")
        app.buttons["Semaine précédente"].tap()
        reveal(app.staticTexts["Séries par muscle"])
        capture("07-series-par-muscle")
        app.buttons["Toutes mes séances (34)"].tap()
        wait(app.navigationBars["Mes séances"])
        capture("08-toutes-les-seances")
        button("Haut du corps").tap()
        wait(app.navigationBars["Haut du corps"])
        capture("09-une-seance")

        app.buttons["Modifier la séance"].tap()
        app.buttons["Modifier"].tap()
        wait(app.textFields["Nom"])
        capture("10-modifier-une-seance")
        app.textFields["Nom"].tap()
        app.textFields["Nom"].typeText(" bis")
        app.buttons["Enregistrer"].tap()
        wait(app.navigationBars["Haut du corps bis"])

        app.buttons["Modifier la séance"].tap()
        app.buttons["Supprimer"].tap()
        wait(text("Elle ne comptera plus"))
        capture("11-supprimer-une-seance")
        app.buttons["Supprimer"].firstMatch.tap()
        wait(app.navigationBars["Mes séances"])
        back()
        wait(app.buttons["Toutes mes séances (33)"])

        app.buttons["Réglages"].tap()
        XCTAssertFalse(text("Hevy").exists)
        app.swipeUp()
        reveal(app.links.firstMatch.exists ? app.links.firstMatch : app.buttons["Exercise data by RepDB (repdb.co)"])
        capture("12-reglages")
    }

    func testExercices() {
        takeOver()
        XCTAssertFalse(app.buttons["Exercices"].exists)
        app.buttons["Records"].tap()
        button("Développé couché").tap()
        wait(app.staticTexts["Dernières fois"])
        // L'image arrive d'internet la première fois
        wait(app.images["Image de l'exercice"].firstMatch, 20)
        sleep(1)
        capture("14-fiche")
        back()

        // La liste complète et la création restent dans le choix d'un exercice
        app.buttons["Routines"].tap()
        openPicker()
        wait(app.staticTexts["Les miens"])
        capture("13-choisir-un-exercice")
        app.buttons["Épaules"].tap()
        wait(button("Élévation latérale"))
        app.buttons["Tous"].tap()
        app.textFields["Chercher un exercice"].tap()
        app.textFields["Chercher un exercice"].typeText("goblet")
        wait(app.staticTexts["Toute la liste"])
        app.buttons["Créer"].tap()
        wait(app.textFields["Nom"])
        app.textFields["Nom"].tap()
        app.textFields["Nom"].typeText("Gainage maison")
        capture("16-creer-un-exercice")
        app.buttons["Enregistrer"].tap()
        wait(app.buttons["Terminer"])
        wait(text("Gainage maison"))
        openCard()
        wait(app.staticTexts["Gainage maison"])
        XCTAssertTrue(button("Modifier").exists)
    }

    private func openPicker() {
        reveal(app.buttons["Séance libre"])
        app.buttons["Séance libre"].tap()
        wait(app.buttons["Terminer"])
        reveal(app.buttons["Ajouter un exercice"])
        app.buttons["Ajouter un exercice"].tap()
        wait(app.textFields["Chercher un exercice"])
    }

    /// Fiche de l'exercice affiché dans la séance.
    private func openCard() {
        app.buttons["Options de l'exercice"].tap()
        app.buttons["Voir la fiche"].tap()
    }

    func testSansSeance() {
        launch(["-essai-neuf"])
        wait(app.staticTexts["Aucune routine."])
        XCTAssertFalse(text("Hevy").exists)
        capture("18-sans-seance")
        app.buttons["Historique"].tap()
        wait(app.staticTexts["Aucune séance."])
        app.buttons["Aujourd'hui"].tap()
        wait(app.staticTexts["Bilan du jour"])
        XCTAssertFalse(text("pas de séance").exists)
        app.buttons["Réglages"].tap()
        wait(app.switches["Pas du jour"].firstMatch)
        XCTAssertFalse(text("Hevy").exists)
        capture("19-reglages")
        app.swipeUp()
        XCTAssertFalse(text("Hevy").exists)
    }

    func testSeanceALaSalle() {
        takeOver()
        measures()
        linkTargets()
        capture("01-objectifs-lies")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Repos et séries"].tap()
        wait(app.navigationBars["Repos et séries"])
        capture("02-reglages-de-seance")
        back()
        app.buttons["Séances"].tap()

        openFolder()
        reveal(button("Bas du corps, "))
        button("Bas du corps, ").tap()
        wait(text("Sèche sport"))
        reveal(app.buttons["Commencer"])
        capture("03-routine-commencer")
        app.buttons["Commencer"].tap()
        wait(app.buttons["Terminer"])
        capture("04-seance-commencee")

        // Première série : l'échauffement, avec les reps proposées
        app.buttons["Cocher la série 1"].tap()
        refuseNotifications()
        wait(app.buttons["Passer le repos"])
        XCTAssertTrue(text("1 série sur 14").exists, "le minuteur marche sans notification")
        let weight = app.textFields["Poids, série 2"]
        weight.tap()
        weight.typeText("130")
        app.buttons["OK"].tap()
        app.buttons["Cocher la série 2"].tap()
        wait(text("Record de poids : 130 kg"))
        app.buttons["15 secondes en plus"].tap()
        capture("05-repos-et-record")

        // L'app est tuée en pleine séance : tout revient, repos compris
        app.terminate()
        app.launchArguments = base
        app.launch()
        wait(app.buttons["Terminer"])
        XCTAssertTrue(app.buttons["Décocher la série 2"].exists)
        XCTAssertEqual(app.textFields["Poids, série 2"].value as? String, "130")
        XCTAssertTrue(app.buttons["Passer le repos"].exists)

        // Réduite : la barre ramène à la séance depuis les autres onglets
        app.buttons["Réduire la séance"].tap()
        wait(app.buttons["Revenir à la séance"])
        app.buttons["Aujourd'hui"].tap()
        wait(app.staticTexts["Bilan du jour"])
        capture("06-barre-de-retour")
        app.buttons["Revenir à la séance"].tap()
        wait(app.buttons["Passer le repos"])
        app.buttons["Passer le repos"].tap()
        XCTAssertFalse(app.buttons["Passer le repos"].waitForExistence(timeout: 1))

        app.buttons["Options de l'exercice"].tap()
        wait(app.buttons["Calculer l'échauffement"])
        capture("07-options")
        app.buttons["Calculer l'échauffement"].tap()
        wait(app.buttons["Ajouter ces séries"])
        capture("08-echauffement")
        app.buttons["Annuler"].tap()

        app.buttons["Terminer"].tap()
        wait(app.staticTexts["Séance terminée"])
        let minutes = app.textFields["Durée en minutes"]
        minutes.tap()
        minutes.typeText("45")
        app.buttons["OK"].tap()
        wait(app.staticTexts["45 min"])
        capture("09-fin")
        app.swipeUp()
        wait(text("La séance fait passer la journée en Sèche sport"))
        wait(app.switches.firstMatch)
        capture("10-fin-objectifs-et-routine")
        reveal(app.buttons["Enregistrer"])
        app.buttons["Enregistrer"].tap()

        wait(button("Type de jour : Sèche sport"))
        XCTAssertFalse(app.buttons["Revenir à la séance"].exists)
        app.buttons["Séances"].tap()
        app.buttons["Historique"].tap()
        wait(app.buttons["Toutes mes séances (35)"])
        capture("11-historique")

        button("Bas du corps").tap()
        reveal(app.buttons["Refaire cette séance"])
        app.buttons["Refaire cette séance"].tap()
        wait(app.buttons["Terminer"])
        XCTAssertTrue(text("0 série sur 2").exists)
        app.buttons["Terminer"].tap()
        wait(app.alerts["Aucune série cochée"])
        app.alerts.buttons["Abandonner"].tap()
        // L'écran de séance finit de se fermer
        sleep(1)
        app.navigationBars.buttons["Modifier la séance"].tap()
        app.buttons["Supprimer"].tap()
        wait(text("Elle ne comptera plus"))
        app.buttons["Supprimer"].firstMatch.tap()
        // Une autre séance est notée aujourd'hui : la journée reste une journée de séance
        app.buttons["Aujourd'hui"].tap()
        wait(button("Type de jour : Sèche sport"))
        app.buttons["Séances"].tap()
        button("Haut du corps").tap()
        app.navigationBars.buttons["Modifier la séance"].tap()
        app.buttons["Supprimer"].tap()
        wait(text("Elle ne comptera plus"))
        app.buttons["Supprimer"].firstMatch.tap()
        app.buttons["Aujourd'hui"].tap()
        wait(button("Type de jour : Sèche repos"))
    }

    /// Machine prise : liste courte, séries gardées, poids à essayer corrigé, puis « Faire plus tard ».
    func testRemplacer() {
        takeOver()
        openFolder()
        reveal(button("Bas du corps, "))
        button("Bas du corps, ").tap()
        reveal(app.buttons["Commencer"])
        app.buttons["Commencer"].tap()
        wait(app.buttons["Terminer"])
        app.buttons["Remplacer l'exercice"].tap()
        wait(app.buttons["Faire plus tard"])
        app.buttons["Faire plus tard"].tap()
        wait(app.staticTexts["Presse à cuisses horizontale (machine)"])
        app.buttons["Cocher la série 1"].tap()
        refuseNotifications()
        wait(app.buttons["Passer le repos"])
        app.buttons["Passer le repos"].tap()
        capture("40-bouton-remplacer")
        app.buttons["Remplacer l'exercice"].tap()
        wait(app.buttons["Chercher un autre exercice"])
        let choice = app.buttons.matching(NSPredicate(format: "label CONTAINS 'à essayer' AND label CONTAINS 'kg'")).firstMatch
        wait(choice, 30)
        sleep(1)
        capture("41-liste-courte")
        choice.tap()
        wait(app.buttons["Cocher la série 1"])
        XCTAssertTrue(text("1 série sur 14").exists, "la série faite est gardée")
        capture("42-remplace")
        let reps = app.textFields["Reps, série 1"], next = app.textFields["Poids, série 2"], before = next.value as? String
        reps.tap()
        reps.typeText("20")
        app.buttons["OK"].tap()
        app.buttons["Cocher la série 1"].tap()
        wait(app.buttons["Passer le repos"])
        XCTAssertNotEqual(next.value as? String, before, "la suite suit la première série")
        capture("43-poids-corrige")

        // Par la recherche : les deux feuilles se ferment, la série faite reste
        app.buttons["Remplacer l'exercice"].tap()
        wait(app.buttons["Chercher un autre exercice"])
        app.buttons["Chercher un autre exercice"].tap()
        app.textFields["Chercher un exercice"].tap()
        app.textFields["Chercher un exercice"].typeText("goblet")
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'goblet'")).firstMatch.tap()
        wait(app.buttons["Terminer"])
        wait(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'goblet'")).firstMatch)
        XCTAssertTrue(text("2 séries sur 14").exists)
    }

    func testSeanceLibre() {
        takeOver()
        reveal(app.buttons["Séance libre"])
        app.buttons["Séance libre"].tap()
        wait(app.buttons["Terminer"])
        for name in ["planche", "tapis", "pompes"] {
            reveal(app.buttons["Ajouter un exercice"])
            app.buttons["Ajouter un exercice"].tap()
            wait(app.textFields["Chercher un exercice"])
            app.textFields["Chercher un exercice"].tap()
            app.textFields["Chercher un exercice"].typeText(name)
            wait(button(name.capitalized))
            button(name.capitalized).tap()
            wait(app.buttons["Terminer"])
        }
        // Durée au chronomètre
        app.buttons["Chronomètre"].tap()
        wait(button("Arrêter, 0:0"))
        sleep(2)
        capture("12-chronometre")
        app.buttons["Cocher la série 1"].tap()
        refuseNotifications()
        wait(app.buttons["Décocher la série 1"])
        // Superset avec le suivant : après une série, l'exercice suivant s'affiche
        app.buttons["Options de l'exercice"].tap()
        app.buttons["Superset avec le suivant"].tap()
        wait(app.staticTexts["Superset"])
        app.buttons["Cocher la série 2"].tap()
        wait(app.textFields["Distance, série 1"])
        capture("13-superset-distance")
        reveal(app.buttons["Abandonner la séance"])
        app.buttons["Abandonner la séance"].tap()
        wait(app.buttons["Abandonner"])
        capture("14-abandonner")
        app.buttons["Abandonner"].tap()
        wait(app.staticTexts["Mes routines"])
        app.buttons["Historique"].tap()
        wait(app.buttons["Toutes mes séances (34)"])
    }

    /// La notification arrive app en arrière-plan, à l'heure de fin du repos.
    func testNotificationDeRepos() {
        takeOver()
        app.buttons["Commencer"].tap()
        wait(app.buttons["Cocher la série 1"])
        app.buttons["Cocher la série 1"].tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if springboard.alerts.firstMatch.waitForExistence(timeout: 4) { springboard.alerts.firstMatch.buttons.element(boundBy: 1).tap() }
        wait(app.buttons["15 secondes en moins"])
        // Il reste entre 15 et 30 secondes
        while app.buttons["15 secondes en moins"].exists, let left = app.staticTexts["Repos restant"].value as? String, let s = left.split(separator: ":").last.flatMap({ Int($0) }),
              left.hasPrefix("0:") ? s > 30 : true { app.buttons["15 secondes en moins"].tap() }
        XCUIDevice.shared.press(.home)
        let banner = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "Repos terminé")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 40))
        capture("15-notification")
        app.activate()
        wait(app.buttons["Terminer"])
        XCTAssertFalse(app.buttons["Passer le repos"].exists)
    }

    func testSansInternet() {
        takeOver()
        app.buttons["Records"].tap()
        button("Développé couché").tap()
        wait(app.images["Image de l'exercice"].firstMatch, 30)
        // Laisse finir les images de ses autres exercices
        sleep(6)
        launch(["-sans-internet"])
        app.buttons["Records"].tap()
        reveal(button("Tirage poitrine"))
        button("Tirage poitrine").tap()
        wait(app.staticTexts["Consigne"])
        wait(app.images["Image de l'exercice"].firstMatch)
        capture("16-fiche-sans-internet")
        // Les séances comptent dans les dépenses
        launch(["-sans-internet"])
        app.buttons["Aujourd'hui"].tap()
        wait(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Séance,'")).firstMatch)
        XCTAssertFalse(text("Hevy").exists)
        capture("18-accueil-seance")
        app.buttons["Séances"].tap()
        // Exercice jamais ouvert : sa fiche s'affiche sans image
        openPicker()
        app.textFields["Chercher un exercice"].tap()
        app.textFields["Chercher un exercice"].typeText("goblet")
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'goblet'")).firstMatch.tap()
        wait(app.buttons["Terminer"])
        openCard()
        wait(app.staticTexts["Consigne"])
        XCTAssertFalse(app.images["Image de l'exercice"].exists)
        capture("17-sans-image")
    }

    // MARK: Fiches, graphiques et conseil de poids

    func testProgres() {
        takeOver(["-seances-130"])
        app.buttons["Historique"].tap()
        wait(app.buttons["Toutes mes séances (130)"])
        reveal(button("Bilan du mois"))
        capture("01-mes-progres")
        button("Graphiques").tap()
        wait(app.navigationBars["Graphiques"])
        XCTAssertFalse(app.buttons["Semaine suivante"].isEnabled)
        capture("02-graphiques-semaines")
        app.buttons["Semaine précédente"].tap()
        XCTAssertTrue(app.buttons["Semaine suivante"].isEnabled)
        app.buttons["Mois"].tap()
        wait(app.buttons["Mois précédent"])
        capture("03-graphiques-mois")
        app.swipeUp()
        reveal(button("Muscle : "))
        button("Muscle : ").tap()
        app.buttons["Pecs"].tap()
        wait(button("Muscle : Pecs"))
        capture("04-series-pecs")
        let body = app.descendants(matching: .any)["Silhouette des muscles"].firstMatch
        reveal(body)
        app.swipeUp(velocity: .slow)
        XCTAssertTrue((body.value as? String ?? "").contains("séries"))
        capture("05-silhouette")
        back()

        reveal(button("Bilan du mois"))
        button("Bilan du mois").tap()
        wait(app.navigationBars["Bilan du mois"])
        wait(app.staticTexts["Par rapport au mois d'avant"])
        capture("06-bilan-du-mois")
        app.swipeUp()
        capture("07-bilan-suite")
        app.swipeDown(velocity: .fast)
        app.buttons["Mois précédent"].tap()
        wait(app.buttons["Mois suivant"])
        capture("08-bilan-mois-passe")
        for _ in 0..<12 where app.buttons["Mois précédent"].isEnabled { app.buttons["Mois précédent"].tap() }
        wait(text("rien à comparer"))
        capture("09-bilan-premier-mois")
        back()

        app.swipeDown(velocity: .fast)
        app.buttons["Records"].tap()
        reveal(button("Relevé de bassin"))
        button("Relevé de bassin").tap()
        wait(app.staticTexts["Poids maximum"].firstMatch)
        reveal(app.buttons["1 an"])
        capture("10-fiche-courbe")
        app.buttons["1 rep"].tap()
        wait(app.staticTexts["1 rep estimée"].firstMatch)
        app.buttons["Tout"].tap()
        capture("11-fiche-1-rep")
        app.swipeUp()
        reveal(app.staticTexts["Records par reps"])
        capture("12-fiche-records")
        back()
        for _ in 0..<3 { app.swipeDown(velocity: .fast) }
        reveal(button("Tapis de course"))
        button("Tapis de course").tap()
        wait(app.staticTexts["Distance"].firstMatch)
        reveal(app.buttons["Tout"])
        capture("13-fiche-distance")
    }

    func testConseilDePoids() {
        takeOver()
        openFolder()
        reveal(button("Corps entier, "))
        button("Corps entier, ").tap()
        reveal(app.buttons["Commencer"])
        app.buttons["Commencer"].tap()
        wait(app.buttons["Terminer"])
        // Échauffement, puis les trois séries à 12 reps
        for i in 1...4 {
            if i > 1 {
                let reps = app.textFields["Reps, série \(i)"]
                reps.tap()
                reps.typeText("12")
                app.buttons["OK"].tap()
            }
            app.buttons["Cocher la série \(i)"].tap()
            if i == 1 { refuseNotifications() }
        }
        app.buttons["Terminer"].tap()
        wait(app.staticTexts["Séance terminée"])
        let accept = app.switches.matching(NSPredicate(format: "label CONTAINS 'Passer à 115 kg'")).firstMatch
        reveal(accept)
        XCTAssertEqual(accept.value as? String, "0", "rien n'est accepté d'avance")
        accept.switches.firstMatch.tap()
        XCTAssertEqual(accept.value as? String, "1")
        capture("14-conseil-de-poids")
        reveal(app.buttons["Enregistrer"])
        app.buttons["Enregistrer"].tap()
        // La page de la routine, derrière, montre la nouvelle charge
        wait(text("115 kg"))
        sleep(1)
        capture("15-routine-apres-conseil")
        back()

        // Désactivé dans les Réglages
        app.buttons["Réglages"].tap()
        reveal(app.buttons["Repos et séries"].firstMatch)
        app.buttons["Repos et séries"].firstMatch.tap()
        let setting = app.switches["Conseil de poids"]
        wait(setting)
        XCTAssertEqual(setting.value as? String, "1")
        capture("16-reglage")
        setting.switches.firstMatch.tap()
        XCTAssertEqual(setting.value as? String, "0")
    }

    func testDossiersDeRoutines() {
        takeOver()
        // Fermés au départ, avec leur nombre de routines
        wait(folder("Salle, 3 routines"))
        XCTAssertEqual(folder("Salle").value as? String, "fermé")
        XCTAssertEqual(folder("Maison, 1 routine").value as? String, "fermé")
        XCTAssertFalse(button("Haut du corps, ").exists)
        capture("25-dossiers-fermes")
        folder("Salle").tap()
        wait(button("Haut du corps, "))
        XCTAssertEqual(folder("Salle").value as? String, "ouvert")
        XCTAssertFalse(button("Cardio maison, ").exists)
        capture("26-dossier-ouvert")

        // Rangée dans un dossier fermé : il s'ouvre
        button("Haut du corps, ").tap()
        app.buttons["Modifier la routine"].tap()
        button("Dossier").tap()
        app.buttons["Maison"].firstMatch.tap()
        sleep(1)
        back()
        wait(folder("Maison, 2 routines"))
        XCTAssertEqual(folder("Maison").value as? String, "ouvert")
        XCTAssertTrue(button("Cardio maison, ").exists)

        // Le choix reste après une fermeture complète
        reveal(folder("Salle"))
        folder("Salle").tap()
        launch()
        wait(folder("Maison, 2 routines"))
        XCTAssertEqual(folder("Maison").value as? String, "ouvert")
        XCTAssertEqual(folder("Salle, 2 routines").value as? String, "fermé")
        reveal(app.buttons["Dossier Salle"])
        app.buttons["Dossier Salle"].tap()
        wait(app.buttons["Renommer"])
    }

    // MARK: Lien Claude et sauvegarde

    private func openLink() {
        app.buttons["Réglages"].tap()
        reveal(app.buttons["Lien Claude"])
        app.buttons["Lien Claude"].tap()
        wait(app.navigationBars["Lien Claude"])
    }

    private func relaunch(_ more: [String] = []) {
        app.terminate()
        app.launchArguments = base + more
        app.launch()
        wait(app.buttons["Séances"])
    }

    func testRecords() {
        launch(["-essai-neuf"])
        app.buttons["Records"].tap()
        wait(app.staticTexts["Aucun record."])
        capture("27-records-vide")
        takeOver(["-seances-130"])
        app.buttons["Records"].tap()
        wait(app.staticTexts["Records"])
        wait(button("Relevé de bassin"))
        capture("28-records")

        // La même valeur sur la fiche
        let row = button("Relevé de bassin").label
        app.buttons["Dos"].swipeLeft()
        app.buttons["Jambes"].tap()
        wait(button("Relevé de bassin"))
        XCTAssertFalse(button("Développé couché").exists)
        button("Relevé de bassin").tap()
        reveal(app.staticTexts["Records par reps"])
        let same = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Poids maximum, '")).firstMatch
        XCTAssertTrue(same.exists)
        XCTAssertEqual(same.label.components(separatedBy: ", ").last, row.components(separatedBy: ", ").last)
        capture("29-record-fiche")
        back()

        app.buttons["Jambes"].swipeRight()
        app.buttons["Tous"].tap()
        app.textFields["Chercher un exercice"].tap()
        app.textFields["Chercher un exercice"].typeText("zzz")
        wait(app.staticTexts["Aucun record."])
        app.buttons["Effacer la recherche"].tap()
        wait(button("Relevé de bassin"))
    }

    func testRecordsGrandTexte() {
        for (name, size) in [("normal", "L"), ("grand", "XXXL"), ("tres-grand", "AccessibilityXXXL")] {
            launch(["-essai-neuf", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategory\(size)"])
            for s in ["Routines", "Historique", "Records", "Analyse"] {
                let b = app.buttons[s]
                wait(b)
                XCTAssertTrue(app.frame.contains(b.frame), "\(s) dépasse en \(name)")
            }
            app.buttons["Records"].tap()
            capture("30-selecteur-\(name)")
        }
    }

    private func choose(_ name: String) {
        button("Type de jour").tap()
        app.buttons[name].firstMatch.tap()
    }

    private func goal() -> Int {
        let v = app.descendants(matching: .any)["Calories"].firstMatch.value as? String ?? ""
        return Int((v.components(separatedBy: " sur ").last ?? "").filter(\.isNumber)) ?? 0
    }

    func testEquilibre() {
        takeOver(["-analyse-essai"])
        app.buttons["Aujourd'hui"].tap()
        choose("Auto")
        wait(text("sèche −15"))
        app.buttons["Réglages"].tap()
        wait(app.buttons["Équilibre"])
        app.buttons["Équilibre"].tap()
        XCTAssertTrue(app.buttons["Équilibre"].isSelected)
        sleep(1)
        capture("50-reglages-equilibre")
        app.buttons["Aujourd'hui"].tap()
        wait(text(" kcal, équilibre"))
        XCTAssertFalse(text("+0").exists)
        capture("51-accueil-equilibre")
        relaunch(["-analyse-essai"])
        wait(text(" kcal, équilibre"))
        app.buttons["Séances"].tap()
        app.buttons["Analyse"].tap()
        wait(text("Trop tôt pour conclure"))
        capture("52-analyse-equilibre")
        relaunch(["-analyse-essai", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        app.buttons["Réglages"].tap()
        wait(app.buttons["Prise de masse"])
        capture("53-reglages-grand-texte")
    }

    func testObjectifAuto() {
        takeOver(["-analyse-essai"])
        app.buttons["Aujourd'hui"].tap()
        XCTAssertEqual(goal(), 2205)
        choose("Auto")
        wait(text("Dépense prévue"))
        wait(text("sèche −15"))
        wait(button("Type de jour : Auto"))
        XCTAssertGreaterThan(text("Dépense prévue").frame.minY, app.descendants(matching: .any)["Calories"].firstMatch.frame.minY)
        capture("42-auto-seche")
        let cut = goal()
        XCTAssertNotEqual(cut, 2205)

        // Une séance faite monte l'objectif
        app.buttons["Séances"].tap()
        app.buttons["Commencer"].tap()
        wait(app.buttons["Cocher la série 1"])
        app.buttons["Cocher la série 1"].tap()
        allowNotifications()
        app.buttons["Terminer"].tap()
        wait(app.staticTexts["Séance terminée"])
        let minutes = app.textFields["Durée en minutes"]
        minutes.tap()
        minutes.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "60")
        app.buttons["OK"].tap()
        reveal(text("Cette séance : "))
        capture("43-auto-fin-de-seance")
        let line = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Calories' AND label CONTAINS 'devient'")).firstMatch.label
        let shown = Int((line.components(separatedBy: "devient").last ?? "").filter(\.isNumber))
        XCTAssertFalse(app.buttons["Garder mes objectifs actuels"].exists)
        reveal(app.buttons["Enregistrer"])
        app.buttons["Enregistrer"].tap()
        app.buttons["Aujourd'hui"].tap()
        wait(text(", séance "))
        XCTAssertNotEqual(goal(), cut)
        XCTAssertEqual(goal(), shown, "l'aperçu était juste")
        capture("44-auto-apres-seance")

        // Reste choisi, et suit la période
        relaunch(["-analyse-essai"])
        wait(text("sèche −15"))
        app.buttons["Réglages"].tap()
        app.buttons["Prise de masse"].tap()
        app.buttons["Aujourd'hui"].tap()
        wait(text("prise de masse +8"))
        capture("45-auto-prise-de-masse")
        choose("Sèche sport 2")
        XCTAssertEqual(goal(), 2205)
        XCTAssertFalse(text("Dépense prévue").exists)
    }

    func testAutoGrandTexte() {
        takeOver(["-analyse-essai"])
        app.buttons["Aujourd'hui"].tap()
        choose("Auto")
        wait(text("Dépense prévue"))
        for size in ["XXXL", "AccessibilityL"] {
            relaunch(["-analyse-essai", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategory\(size)"])
            wait(text("Dépense prévue"))
            capture("47-auto-\(size)")
        }
    }

    func testAutoSansMesures() {
        launch(["-essai-neuf"])
        app.buttons["Aujourd'hui"].tap()
        let before = goal()
        choose("Auto")
        wait(app.staticTexts["Mes mesures"])
        app.buttons["Annuler"].firstMatch.tap()
        wait(text("Il manque tes mesures"))
        XCTAssertEqual(goal(), before)
        capture("46-auto-sans-mesures")
        app.buttons["Compléter"].tap()
        wait(app.staticTexts["Mes mesures"])
    }

    private func link(_ more: [String]) {
        takeOver(["-analyse-essai"] + more)
        openLink()
        let repo = app.textFields["Dépôt GitHub privé"], key = app.secureTextFields["Clé GitHub"]
        repo.tap(); repo.typeText("essai/prive")
        key.tap(); key.typeText("essai\n")
        app.buttons["Connecter"].tap()
        wait(app.staticTexts["Connecté"])
    }

    private func allowNotifications() {
        let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if alert.waitForExistence(timeout: 4) { alert.buttons.element(boundBy: 1).tap() }
    }

    func testAnalyse() {
        takeOver(["-analyse-essai", "-seances-130"])
        app.buttons["Analyse"].tap()
        wait(app.staticTexts["Situation actuelle"])
        XCTAssertTrue(app.buttons["Nouvelle analyse"].exists)
        reveal(text("hors le"))
        reveal(text("C'est le bon rythme"))
        capture("31-analyse")
        reveal(app.staticTexts["À moyen terme"])
        capture("32-analyse-court-terme")
        app.swipeUp()
        capture("33-analyse-moyen-terme")
    }

    func testAnalyseGrandTexte() {
        takeOver(["-analyse-essai", "-seances-130"])
        relaunch(["-analyse-essai", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        app.buttons["Séances"].tap()
        app.buttons["Analyse"].tap()
        wait(app.staticTexts["Situation actuelle"])
        capture("40-analyse-grand-texte")
        app.swipeUp()
        capture("41-analyse-grand-texte")
    }

    func testAnalyseSansDonnees() {
        launch(["-essai-neuf"])
        app.buttons["Analyse"].tap()
        wait(text("Aucun jour terminé noté"))
        wait(text("Aucune séance notée"))
        capture("34-analyse-vide")
    }

    private func saveCall(_ key: String, wrongFirst: Bool = false) {
        openLink()
        reveal(app.buttons["Enregistrer"])
        let address = app.textFields["Adresse de la tâche"], secret = app.secureTextFields["Clé d'analyse"]
        if wrongFirst {
            address.tap(); address.typeText("https://exemple.fr/fire")
            secret.tap(); secret.typeText(key + "\n")
            app.buttons["Enregistrer"].tap()
            wait(text("Colle l'adresse complète"))
            address.tap(); address.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 23))
        } else { address.tap() }
        address.typeText("https://api.anthropic.com/v1/claude_code/routines/trig_essai/fire\n")
        if !wrongFirst { secret.tap(); secret.typeText(key + "\n") }
        capture("60-lien-claude-cle")
        app.buttons["Enregistrer"].tap()
        wait(app.staticTexts["Clé enregistrée"])
    }

    private func openAnalysis() {
        app.buttons["Séances"].tap()
        app.buttons["Analyse"].tap()
        wait(app.staticTexts["Analyse Claude"])
    }

    func testNouvelleAnalyse() {
        link([])
        back()
        openAnalysis()
        allowNotifications()
        capture("61-nouvelle-analyse")
        // Pas encore de clé : le bouton mène au réglage
        app.buttons["Nouvelle analyse"].tap()
        wait(app.navigationBars["Lien Claude"])
        back()
        saveCall("sk-ant-oat01-essai", wrongFirst: true)
        capture("62-cle-enregistree")
        back()
        openAnalysis()
        app.buttons["Nouvelle analyse"].doubleTap()
        let busy = app.buttons["Analyse en cours"]
        wait(busy)
        XCTAssertFalse(busy.isEnabled)
        capture("63-analyse-en-cours")
        // Deux appuis, un seul appel
        wait(text("Nouvelle analyse numéro 1"), 20)
        XCTAssertTrue(app.buttons["Nouvelle analyse"].isEnabled)
        capture("64-analyse-recue")
        sleep(5)
        XCTAssertFalse(text("numéro 2").exists)

        // Fermée pendant l'attente : toujours en cours au retour
        relaunch(["-analyse-essai", "-analyse-lente"])
        openAnalysis()
        app.buttons["Nouvelle analyse"].tap()
        wait(busy)
        relaunch(["-analyse-essai", "-analyse-lente"])
        openAnalysis()
        wait(busy)
        XCTAssertFalse(busy.isEnabled)
    }

    func testNouvelleAnalyseRefusee() {
        link([])
        back()
        saveCall("sk-ant-oat01-fausse")
        back()
        openAnalysis()
        allowNotifications()
        app.buttons["Nouvelle analyse"].tap()
        wait(text("Claude refuse cette clé"))
        XCTAssertTrue(app.buttons["Nouvelle analyse"].isEnabled)
        capture("65-cle-refusee")
        openLink()
        reveal(app.buttons["Retirer la clé"])
        app.buttons["Retirer la clé"].tap()
        wait(app.buttons["Enregistrer"])
        back()
        saveCall("sk-ant-oat01-essai")
        relaunch(["-analyse-essai", "-analyse-trop"])
        openAnalysis()
        app.buttons["Nouvelle analyse"].tap()
        wait(text("Trop de demandes. Réessaie après"))
        // Données pas envoyées : rien n'est lancé
        relaunch(["-analyse-essai", "-sans-internet"])
        openAnalysis()
        app.buttons["Nouvelle analyse"].tap()
        wait(text("Analyse non lancée"), 20)
        // Pas de réponse : elle a peut-être démarré, le bouton attend
        relaunch(["-analyse-essai", "-analyse-coupee"])
        openAnalysis()
        app.buttons["Nouvelle analyse"].tap()
        wait(text("a peut-être démarré"))
        XCTAssertFalse(app.buttons["Analyse en cours"].isEnabled)
        capture("66-sans-reponse")
    }

    func testAvisDeClaude() {
        link(["-avis"])
        back()
        app.buttons["Séances"].tap()
        // Déjà là au branchement : affiché, mais pas annoncé
        XCTAssertNotEqual(app.buttons["Analyse"].value as? String, "nouveau")
        app.buttons["Analyse"].tap()
        allowNotifications()
        wait(app.staticTexts["Analyse Claude"])
        wait(text("Reviens à ton objectif"))
        capture("35-avis-de-claude")
        reveal(app.staticTexts["Analyse Données"])

        // Nouvel avis, app ouverte : une pastille jusqu'à lecture
        relaunch(["-analyse-essai", "-avis-nouveau"])
        expectation(for: NSPredicate(format: "value == 'nouveau'"), evaluatedWith: app.buttons["Séances"])
        waitForExpectations(timeout: 10)
        app.buttons["Séances"].tap()
        XCTAssertEqual(app.buttons["Analyse"].value as? String, "nouveau")
        capture("36-pastille")
        app.buttons["Analyse"].tap()
        wait(text("Pèse-toi trois matins"))
        app.buttons["Routines"].tap()
        XCTAssertNotEqual(app.buttons["Analyse"].value as? String, "nouveau")

        // Hors ligne, l'avis reste. Un fichier refusé ne le remplace pas
        relaunch(["-analyse-essai", "-sans-internet"])
        app.buttons["Séances"].tap()
        app.buttons["Analyse"].tap()
        wait(text("Pèse-toi trois matins"))
        relaunch(["-analyse-essai", "-avis-invalide"])
        app.buttons["Séances"].tap()
        app.buttons["Analyse"].tap()
        reveal(text("n'a pas été pris"))
        XCTAssertTrue(text("Pèse-toi trois matins").exists)
        relaunch(["-analyse-essai", "-avis-ancien"])
        app.buttons["Séances"].tap()
        app.buttons["Analyse"].tap()
        wait(app.staticTexts["Ancien"])
        capture("37-avis-ancien")

        // Débranché : plus d'avis ni de réglage
        app.buttons["Réglages"].tap()
        reveal(app.switches["Notification des avis de Claude"])
        capture("38-reglages")
        openLink()
        app.swipeUp()
        reveal(app.buttons["Débrancher"])
        app.buttons["Débrancher"].tap()
        wait(app.buttons["Connecter"])
        back()
        XCTAssertFalse(app.switches["Notification des avis de Claude"].exists)
        app.buttons["Séances"].tap()
        wait(app.staticTexts["Situation actuelle"])
        XCTAssertFalse(text("Reviens à ton objectif").exists)
        // Sans dépôt ni clé, le bouton mène au réglage
        app.buttons["Nouvelle analyse"].tap()
        wait(app.navigationBars["Lien Claude"])
    }

    func testNotificationAvis() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let banner = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "Nouvel avis de Claude")).firstMatch
        link(["-avis"])
        back()
        app.buttons["Séances"].tap()
        app.buttons["Analyse"].tap()
        allowNotifications()

        relaunch(["-analyse-essai", "-avis-arriere-plan"])
        sleep(3)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(banner.waitForExistence(timeout: 15))
        XCTAssertTrue(banner.label.contains("Dors et mange"), banner.label)
        capture("39-notification")
        banner.tap()
        wait(text("Dors et mange comme d'habitude"))
        XCTAssertTrue(app.buttons["Analyse"].isSelected)

        // Le même avis n'est pas annoncé deux fois
        XCUIDevice.shared.press(.home)
        XCTAssertFalse(banner.waitForExistence(timeout: 8))

        // App fermée : la notification ouvre aussi l'analyse
        relaunch(["-analyse-essai", "-avis"])
        expectation(for: NSPredicate(format: "value == 'nouveau'"), evaluatedWith: app.buttons["Séances"])
        waitForExpectations(timeout: 10)
        relaunch(["-analyse-essai", "-avis-arriere-plan"])
        sleep(3)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(banner.waitForExistence(timeout: 15))
        app.terminate()
        if !banner.isHittable {
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0)).press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.8)))
            XCTAssertTrue(banner.waitForExistence(timeout: 5))
        }
        banner.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        wait(app.buttons["Analyse"])
        XCTAssertTrue(app.buttons["Analyse"].isSelected)
    }

    func testLienClaude() {
        takeOver()
        openLink()
        capture("01-lien-claude")
        let repo = app.textFields["Dépôt GitHub privé"], key = app.secureTextFields["Clé GitHub"]
        repo.tap(); repo.typeText("essai/public")
        key.tap(); key.typeText("essai\n")
        app.buttons["Connecter"].tap()
        wait(text("Ce dépôt est public"))
        capture("02-depot-public-refuse")
        repo.tap()
        repo.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12) + "essai/prive\n")
        app.buttons["Connecter"].tap()
        wait(app.staticTexts["Connecté"])
        capture("03-connecte")

        // Claude change une routine : elle arrive à l'ouverture
        relaunch(["-github-claude"])
        app.buttons["Séances"].tap()
        openFolder()
        wait(text("par Claude"))
        capture("04-routine-de-claude")

        // Changée sur l'iPhone sans internet, puis par Claude
        relaunch(["-sans-internet"])
        app.buttons["Séances"].tap()
        reveal(button("Haut du corps par Claude, "))
        button("Haut du corps par Claude, ").tap()
        app.buttons["Modifier la routine"].tap()
        app.buttons["Renommer"].tap()
        let name = app.textFields["Nom"]
        wait(name)
        name.tap(); name.typeText(" bis")
        app.buttons["Enregistrer"].tap()
        sleep(1)
        relaunch(["-github-claude"])
        wait(app.alerts["Routines modifiées des deux côtés"])
        capture("05-conflit")
        app.alerts.buttons["Garder celles de l'iPhone"].tap()
        app.buttons["Séances"].tap()
        wait(text("bis"))

        relaunch(["-github-invalide"])
        openLink()
        wait(text("routines.json n'est pas lisible"))
        capture("06-fichier-refuse")
        app.swipeUp()
        reveal(app.buttons["Débrancher"])
        app.buttons["Débrancher"].tap()
        wait(app.buttons["Connecter"])
        wait(app.staticTexts["Routines d'avant"])
        capture("07-debranche")
        back()
        app.buttons["Séances"].tap()
        wait(text("bis"))
    }

    private func link() {
        openLink()
        let repo = app.textFields["Dépôt GitHub privé"], key = app.secureTextFields["Clé GitHub"]
        repo.tap(); repo.typeText("essai/prive")
        key.tap(); key.typeText("essai\n")
        app.buttons["Connecter"].tap()
        wait(app.staticTexts["Connecté"])
        // Le clavier finit de descendre
        for _ in 0..<5 where app.navigationBars["Lien Claude"].exists { sleep(1); back() }
        XCTAssertTrue(app.navigationBars["Lien Claude"].waitForNonExistence(timeout: 3))
    }

    private func restoreLast(_ name: String) {
        app.buttons["Restaurer depuis GitHub"].tap()
        let last = button("Mardi").exists ? button("Mardi") : app.buttons.matching(NSPredicate(format: "label CONTAINS 'GitHub' AND label CONTAINS ':'")).firstMatch
        wait(last)
        capture(name)
        last.tap()
        wait(app.alerts["Tout remplacer ?"])
        XCTAssertTrue(text("34 séances").exists)
        app.alerts.buttons["Remplacer"].tap()
        wait(app.staticTexts["Sauvegarde restaurée."])
    }

    func testSauvegardeGitHub() {
        let other = "GitHub contient une autre sauvegarde."
        takeOver()
        link()
        reveal(app.buttons["Sauvegarde"])
        wait(text("GitHub, le"))
        app.buttons["Sauvegarde"].tap()
        let auto = app.switches["Sauvegarde automatique"].firstMatch.exists ? app.switches["Sauvegarde automatique"].firstMatch : app.switches.firstMatch
        wait(auto)
        XCTAssertEqual(auto.value as? String, "1")
        capture("17-sauvegarde-github")
        for gone in ["Exporter", "Restaurer un fichier"] { XCTAssertFalse(app.buttons[gone].exists, gone) }

        // App neuve, même dépôt : la bonne sauvegarde n'est pas écrasée
        relaunch(["-essai-neuf", "-github-garde"])
        link()
        reveal(app.buttons["Sauvegarde"])
        wait(text("Une réponse est attendue"))
        capture("18-reponse-attendue")
        app.buttons["Sauvegarde"].tap()
        wait(app.staticTexts[other])
        capture("19-autre-sauvegarde")
        restoreLast("20-choisir-une-sauvegarde")
        XCTAssertTrue(app.staticTexts[other].waitForNonExistence(timeout: 10))
        capture("21-restauree-de-github")

        // Annulée : l'app redevient vide, et ce vide ne part pas sur GitHub
        app.buttons["Annuler la dernière restauration"].tap()
        wait(app.alerts["Tout remplacer ?"])
        XCTAssertTrue(text(": 0 séances").exists)
        app.alerts.buttons["Remplacer"].tap()
        wait(app.staticTexts["Sauvegarde restaurée."])
        capture("22-restauration-annulee")
        XCUIDevice.shared.press(.home)
        sleep(3)
        app.activate()
        sleep(2)
        wait(app.staticTexts[other])
        restoreLast("23-encore-la")
        back()
        app.buttons["Séances"].tap()
        wait(app.buttons["Historique"])
        app.buttons["Historique"].tap()
        wait(app.buttons["Toutes mes séances (34)"])

        // Un changement part quand on quitte l'app
        button("Haut du corps").tap()
        app.buttons["Modifier la séance"].tap()
        app.buttons["Supprimer"].tap()
        wait(text("Elle ne comptera plus"))
        app.buttons["Supprimer"].firstMatch.tap()
        wait(app.buttons["Toutes mes séances (33)"])
        XCUIDevice.shared.press(.home)
        sleep(3)
        app.activate()
        sleep(2)
        app.buttons["Réglages"].tap()
        reveal(app.buttons["Sauvegarde"])
        app.buttons["Sauvegarde"].tap()
        app.buttons["Restaurer depuis GitHub"].tap()
        let rows = app.buttons.matching(NSPredicate(format: "label CONTAINS 'décembre' OR label CONTAINS 'janvier'"))
        wait(rows.element(boundBy: 1))
        XCTAssertEqual(rows.count, 2)
        rows.firstMatch.tap()
        wait(app.alerts["Tout remplacer ?"])
        XCTAssertTrue(text("33 séances").exists)
        app.alerts.buttons["Annuler"].tap()
        capture("24-deux-sauvegardes")
    }

    private func lock() {
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        sleep(2)
        XCUIDevice.shared.press(.home)
        sleep(1)
    }

    /// Chaque bouton de l'écran verrouillé, touché pour de vrai.
    func testBoutonsEcranVerrouille() {
        takeOver()
        app.buttons["Commencer"].tap()
        wait(app.buttons["Cocher la série 1"])
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func card(_ text: String) -> XCUIElement { board.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch }
        // Un premier repos dans l'app, pour la question des notifications
        app.buttons["Cocher la série 1"].tap()
        refuseNotifications()
        wait(app.buttons["Passer le repos"])
        lock()
        if board.buttons["Toujours autoriser"].exists { board.buttons["Toujours autoriser"].tap(); sleep(1) }
        wait(board.buttons["Passer le repos"])
        capture("20-verrouille-repos")
        board.buttons["15 secondes en plus"].tap(); sleep(2)
        board.buttons["15 secondes en moins"].tap(); sleep(2)
        XCTAssertTrue(board.buttons["Passer le repos"].exists)
        board.buttons["Passer le repos"].tap()
        wait(board.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Série faite'")).firstMatch)
        sleep(1)
        capture("21-verrouille-serie")
        XCTAssertTrue(card("Série 2 sur").exists)
        let reps = board.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Série faite, '"))
        XCTAssertEqual(reps.count, 3)
        reps.element(boundBy: 0).tap()
        wait(board.buttons["Passer le repos"])
        XCTAssertTrue(card("Série 3 sur").waitForExistence(timeout: 5) || card("Série 1 sur").exists)
        capture("22-verrouille-apres")
        // L'app montre la même chose
        app.activate()
        wait(app.buttons["Décocher la série 2"])
        XCTAssertTrue(app.buttons["Passer le repos"].exists)
        app.buttons["Passer le repos"].tap()
        // Repos fini tout seul, app endormie
        app.buttons["Cocher la série 3"].tap()
        wait(app.buttons["Passer le repos"])
        lock()
        // Appuis rapprochés
        for _ in 0..<5 { board.buttons["15 secondes en moins"].tap() }
        sleep(1)
        capture("22-verrouille-cinq-appuis")
        // iOS ne rafraîchit la carte que 2 minutes au moins après son dernier changement
        XCTAssertTrue(board.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Série faite'")).firstMatch.waitForExistence(timeout: 150))
        capture("23-verrouille-repos-fini")
        app.activate()
    }

    /// iOS a fermé l'app : le bouton la réveille, relit la séance et l'enregistre. Sans « -essai », qu'iOS ne redonne pas à l'app.
    func testBoutonAppFermee() {
        app.terminate()
        app.launchArguments = Array(base.dropFirst())
        app.launch()
        app.buttons["Séances"].tap()
        // Reste d'un essai interrompu
        if app.buttons["Terminer"].waitForExistence(timeout: 3) {
            reveal(app.buttons["Abandonner la séance"]); app.buttons["Abandonner la séance"].tap()
            wait(app.buttons["Abandonner"]); app.buttons["Abandonner"].tap()
        }
        wait(app.buttons["Séance libre"]); app.buttons["Séance libre"].tap()
        wait(app.buttons["Ajouter un exercice"])
        app.buttons["Ajouter un exercice"].tap()
        let search = app.textFields["Chercher un exercice"]
        wait(search); search.tap(); search.typeText("pompes")
        wait(button("Pompes")); button("Pompes").tap()
        wait(app.textFields["Reps, série 1"])
        for n in 1...2 { app.textFields["Reps, série \(n)"].tap(); app.textFields["Reps, série \(n)"].typeText("12") }
        app.buttons["OK"].firstMatch.tap()
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        lock()
        wait(board.buttons["Série faite, 10 reps"])
        XCTAssertTrue(board.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Temps de la séance'")).firstMatch.exists)
        app.terminate()
        sleep(1)
        wait(board.buttons["Série faite, 10 reps"])
        board.buttons["Série faite, 10 reps"].tap()
        XCTAssertTrue(board.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '1 série sur'")).firstMatch.waitForExistence(timeout: 20))
        capture("24-verrouille-app-fermee")
        // Tuée encore une fois : la série était bien enregistrée
        app.terminate()
        app.launch()
        wait(app.buttons["Décocher la série 1"])
        XCTAssertEqual(app.textFields["Reps, série 1"].value as? String, "10", "le bouton touché, pas les 12 tapées avant")
        reveal(app.buttons["Abandonner la séance"])
        app.buttons["Abandonner la séance"].tap()
        wait(app.buttons["Abandonner"])
        app.buttons["Abandonner"].tap()
    }

    func testEcranVerrouille() {
        takeOver()
        app.buttons["Commencer"].tap()
        wait(app.buttons["Cocher la série 1"])
        app.buttons["Cocher la série 1"].tap()
        refuseNotifications()
        wait(app.buttons["Passer le repos"])
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        sleep(2)
        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let shown = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Série 2 sur'")).firstMatch
        let found = shown.waitForExistence(timeout: 10)
        capture("13-ecran-verrouille")
        XCTAssertTrue(found)
        // iOS demande une fois s'il peut afficher la séance ici
        if springboard.buttons["Autoriser"].exists {
            springboard.buttons["Autoriser"].tap()
            sleep(1)
            capture("13-ecran-verrouille-autorise")
        }
        // Repos passé : la série à faire
        app.activate()
        wait(app.buttons["Passer le repos"])
        app.buttons["Passer le repos"].tap()
        sleep(1)
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        sleep(2)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(shown.waitForExistence(timeout: 10))
        sleep(1)
        capture("13-ecran-verrouille-serie")
        // Séance abandonnée : plus rien sur l'écran verrouillé
        app.activate()
        wait(app.buttons["Terminer"])
        app.buttons["Décocher la série 1"].tap()
        app.buttons["Terminer"].tap()
        wait(app.alerts["Aucune série cochée"])
        app.alerts.buttons["Abandonner"].tap()
        sleep(1)
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        sleep(2)
        XCUIDevice.shared.press(.home)
        sleep(1)
        XCTAssertFalse(shown.exists)
        app.activate()
    }

    /// Seulement avec la variante « Santé » de l'app.
    func testSante() throws {
        takeOver()
        measures()
        app.buttons["Séances"].tap()
        app.buttons["Séance libre"].tap()
        wait(app.buttons["Ajouter un exercice"])
        app.buttons["Ajouter un exercice"].tap()
        button("Développé couché").tap()
        wait(app.buttons["Cocher la série 1"])
        app.buttons["Cocher la série 1"].tap()
        refuseNotifications()
        app.buttons["Terminer"].tap()
        wait(app.staticTexts["Séance terminée"])
        reveal(app.buttons["Enregistrer"])
        app.buttons["Enregistrer"].tap()
        wait(app.buttons["Réglages"])
        app.buttons["Réglages"].tap()
        reveal(app.buttons["Lien Claude"])
        let on = app.switches["Séances dans Santé"]
        guard on.exists else { throw XCTSkip("app compilée sans Santé") }
        XCTAssertEqual(on.value as? String, "0")
        app.swipeUp(velocity: .slow)
        on.switches.firstMatch.tap()
        let workouts = app.switches["Exercices"].firstMatch
        if workouts.waitForExistence(timeout: 15) {
            capture("14-autorisation-sante")
            app.switches["Énergie en activité"].firstMatch.tap()
            workouts.tap()
            app.buttons["Autoriser"].firstMatch.tap()
        }
        wait(app.buttons["Lien Claude"], 10)
        sleep(3)
        XCTAssertEqual(on.value as? String, "1")
        XCTAssertFalse(text("n'ont pas pu être envoyées").exists)
        capture("15-seances-dans-sante")

        // Modifiée, puis supprimée : Santé suit
        app.buttons["Séances"].tap()
        app.buttons["Historique"].tap()
        button("Séance libre").tap()
        app.buttons["Modifier la séance"].tap()
        app.buttons["Modifier"].tap()
        let minutes = app.textFields["Durée en minutes"].firstMatch
        wait(minutes)
        minutes.tap(); minutes.typeText("30")
        app.buttons["Enregistrer"].tap()
        sleep(5)
        app.buttons["Modifier la séance"].tap()
        app.buttons["Supprimer"].tap()
        wait(text("Elle ne comptera plus"))
        app.buttons["Supprimer"].firstMatch.tap()
        sleep(5)
    }
}
