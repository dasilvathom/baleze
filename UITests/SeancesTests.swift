import XCTest

/// Onglet Séances, avec un faux compte Hevy (voir DemoHevy.swift).
final class SeancesTests: XCTestCase {
    private let app = XCUIApplication()
    private let base = ["-hevy-essai", "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR"]

    override func setUp() { continueAfterFailure = false }

    private func capture(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    override func record(_ issue: XCTIssue) {
        print("ÉCRAN AU MOMENT DE L'ÉCHEC\n\(app.debugDescription)")
        capture("echec")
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

    private func takeOver() {
        launch(["-hevy-neuf"])
        wait(app.buttons["Reprendre mes séances et routines"])
        capture("01-avant-reprise")
        app.buttons["Reprendre mes séances et routines"].tap()
        wait(button("Prochaine séance"), 15)
    }

    func testReprisePuisRoutines() {
        takeOver()
        capture("02-routines")
        XCTAssertFalse(app.buttons["Reprendre mes séances et routines"].exists)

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

        // Refaire la reprise ne ramène pas la séance supprimée et ne crée pas de doublon
        app.buttons["Réglages"].tap()
        reveal(app.buttons["Refaire la reprise"])
        app.buttons["Refaire la reprise"].tap()
        wait(app.buttons["Refaire la reprise"], 15)
        wait(text("33 séances"))
        app.swipeUp()
        reveal(app.links.firstMatch.exists ? app.links.firstMatch : app.buttons["Exercise data by RepDB (repdb.co)"])
        capture("12-reglages")
    }

    func testExercices() {
        takeOver()
        app.buttons["Exercices"].tap()
        wait(app.staticTexts["Les miens"])
        capture("13-exercices")
        app.buttons["Épaules"].tap()
        wait(button("Élévation latérale"))
        app.buttons["Tous"].tap()
        button("Développé couché").tap()
        wait(app.staticTexts["Dernières fois"])
        // L'image arrive d'internet la première fois
        wait(app.images["Image de l'exercice"].firstMatch, 20)
        sleep(1)
        capture("14-fiche")
        app.swipeUp()
        capture("15-fiche-consigne")
        back()

        app.buttons["Créer un exercice"].tap()
        wait(app.textFields["Nom"])
        app.textFields["Nom"].tap()
        app.textFields["Nom"].typeText("Gainage maison")
        capture("16-creer-un-exercice")
        app.buttons["Enregistrer"].tap()
        wait(app.staticTexts["Gainage maison"])
        back()

        reveal(button("Toute la liste"))
        button("Toute la liste").tap()
        wait(app.navigationBars["Toute la liste"])
        capture("17-toute-la-liste")
    }

    func testRepriseInterrompue() {
        launch(["-hevy-neuf", "-hevy-panne"])
        wait(app.buttons["Reprendre mes séances et routines"])
        app.buttons["Reprendre mes séances et routines"].tap()
        wait(text("Rien n'a été changé"))
        XCTAssertTrue(app.staticTexts["Aucune routine."].exists)
        capture("18-reprise-interrompue")
        launch()
        wait(app.buttons["Reprendre mes séances et routines"])
        app.buttons["Historique"].tap()
        wait(app.staticTexts["Aucune séance."])
    }
}
