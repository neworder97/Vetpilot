import XCTest

final class FergusonVetPilotUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["Automatic dose calculator"].waitForExistence(timeout: 8))
    }

    override func tearDownWithError() throws {
        if testRun?.hasSucceeded == false { print("UI_FAILURE_HIERARCHY=\(app.debugDescription)") }
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func revealDoseControl(_ element: XCUIElement, towardEarlierFields: Bool = false) {
        for _ in 0..<24 {
            if element.exists && element.isHittable && element.frame.minY >= 150 && element.frame.maxY <= app.frame.maxY - 50 { break }
            let down = element.exists ? element.frame.minY < 150 : towardEarlierFields
            let start = app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:down ? 0.4 : 0.72))
            let end = app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:down ? 0.72 : 0.4))
            start.press(forDuration:0.05,thenDragTo:end)
        }
        XCTAssertTrue(element.exists && element.isHittable)
        XCTAssertGreaterThanOrEqual(element.frame.minY,150)
        XCTAssertLessThanOrEqual(element.frame.maxY,app.frame.maxY - 50)
    }

    private func selectTab(_ name: String) {
        if app.tabBars.buttons[name].exists { app.tabBars.buttons[name].tap() }
        else {
            app.tabBars.buttons["More"].tap()
            let item = app.staticTexts[name].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 4)); item.tap()
        }
    }

    func testNewToolsOpenAndRender() throws {
        app.buttons["Pill Counter"].tap()
        let web = app.webViews.firstMatch
        XCTAssertTrue(web.waitForExistence(timeout: 10))
        XCTAssertTrue(web.buttons["Live camera"].waitForExistence(timeout: 10))
        XCTAssertTrue(web.buttons["Choose photo"].exists)
        app.buttons["Done"].tap()
        selectTab("Bloodwork Learn")
        let blood = app.webViews.firstMatch
        let dog = blood.switches["Dog"]
        let cat = blood.switches["Cat"]
        XCTAssertTrue(dog.waitForExistence(timeout: 20))
        let dogRange = blood.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "5.84–8.95")).firstMatch
        XCTAssertTrue(dogRange.waitForExistence(timeout: 10))
        cat.tap()
        let catRange = blood.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "7.12–11.46")).firstMatch
        XCTAssertTrue(catRange.waitForExistence(timeout: 20))
    }

    func testLabworkSearchAndPreparation() throws {
        selectTab("Labwork")
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("20011")
        let thyroid = app.buttons["labwork.test.MSU-20011"]
        XCTAssertTrue(thyroid.waitForExistence(timeout: 4))
        thyroid.tap()
        XCTAssertTrue(app.staticTexts["labwork.amount"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.staticTexts["labwork.amount"].label, "2 mL")
        let preparation = app.staticTexts["labwork.preparation"]
        for _ in 0..<5 where !preparation.exists { app.swipeUp() }
        XCTAssertTrue(preparation.label.contains("30–60"))
    }

    // Form rows are recycled offscreen. Large flicks can skip the target entirely.
    private func revealLabRow(_ row: XCUIElement) {
        for _ in 0..<16 {
            if row.exists && row.isHittable { return }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.72))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.56))
            start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.25)
        }
        XCTAssertTrue(row.exists && row.isHittable)
    }

    func testIDEXXSendOutSearchSpecimensAndWellnessComponents() throws {
        selectTab("Labwork")
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("bnp dog")
        if app.keyboards.buttons["Search"].exists { app.keyboards.buttons["Search"].tap() }
        let canineBNP = app.buttons["labwork.test.IDEXX-2665"]
        XCTAssertTrue(canineBNP.waitForExistence(timeout: 4))
        for _ in 0..<6 where !canineBNP.isHittable { app.swipeUp() }
        XCTAssertTrue(canineBNP.isHittable)
        canineBNP.tap()

        let amount = app.staticTexts["labwork.amount"]
        revealLabRow(amount)
        XCTAssertEqual(amount.label, "1 mL separated EDTA plasma")
        let preparation = app.staticTexts["labwork.preparation"]
        revealLabRow(preparation)
        XCTAssertTrue(preparation.label.contains("Do not clot"))

        app.navigationBars.buttons["Labwork"].tap()
        XCTAssertTrue(search.waitForExistence(timeout: 4))
        search.tap()
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "bnp dog".count))
        search.typeText("young wellness")
        if app.keyboards.buttons["Search"].exists { app.keyboards.buttons["Search"].tap() }
        let youngWellness = app.buttons["labwork.test.IDEXX-2807"]
        XCTAssertTrue(youngWellness.waitForExistence(timeout: 4))
        for _ in 0..<6 where !youngWellness.isHittable { app.swipeUp() }
        XCTAssertTrue(youngWellness.isHittable)
        youngWellness.tap()

        let components = app.staticTexts["labwork.components"]
        revealLabRow(components)
        XCTAssertTrue(components.label.contains("Chem 10"))
        XCTAssertTrue(components.label.contains("CBC-Select"))
        revealLabRow(amount)
        XCTAssertEqual(amount.label, "2 mL serum + 1 mL EDTA whole blood")
    }

    func testLabNicknameCanBeSavedSearchedReloadedAndCleared() throws {
        let alias="Clinic CBC Demo"
        func searchFor(_ text:String) {
            let search=app.searchFields.firstMatch
            XCTAssertTrue(search.waitForExistence(timeout:5));search.tap()
            let old=search.value as? String ?? ""
            if !old.isEmpty {search.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:old.count))}
            search.typeText(text)
            if app.keyboards.buttons["Search"].exists {app.keyboards.buttons["Search"].tap()}
        }
        func editNickname(_ text:String) {
            let edit=app.buttons["labwork.editNickname"]
            XCTAssertTrue(edit.waitForExistence(timeout:5));edit.tap()
            let field=app.textFields["labwork.nickname"]
            XCTAssertTrue(field.waitForExistence(timeout:5));field.tap()
            let old=field.value as? String ?? ""
            if !old.isEmpty {field.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:old.count))}
            if !text.isEmpty {field.typeText(text)}
            app.buttons["labwork.saveNickname"].tap()
            XCTAssertTrue(app.buttons["labwork.editNickname"].waitForExistence(timeout:5))
        }
        selectTab("Labwork");searchFor("375")
        let row=app.buttons["labwork.test.IDEXX-375"]
        XCTAssertTrue(row.waitForExistence(timeout:5));row.tap();editNickname(alias)
        app.navigationBars.buttons["Labwork"].tap();searchFor(alias)
        XCTAssertTrue(row.waitForExistence(timeout:5))
        app.terminate();app.launch()
        XCTAssertTrue(app.staticTexts["Automatic dose calculator"].waitForExistence(timeout:8))
        selectTab("Labwork");searchFor(alias)
        XCTAssertTrue(row.waitForExistence(timeout:5));row.tap();editNickname("")
        app.navigationBars.buttons["Labwork"].tap()
        let absent=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:row)
        XCTAssertEqual(XCTWaiter.wait(for:[absent],timeout:5),.completed)
        searchFor("375");XCTAssertTrue(row.waitForExistence(timeout:5))
    }

    func testNutritionOversizedInputDoesNotCrash() throws {
        app.tabBars.buttons["Nutrition"].tap()
        app.segmentedControls.buttons["kg"].tap()
        let weight = app.textFields["nutrition.weight"]
        weight.tap()
        weight.typeText("1000000000000000000000000")
        app.buttons["nutrition.keyboard.done"].tap()
        let invalid = app.staticTexts["Enter a valid weight to calculate calories"]
        for _ in 0..<8 where !invalid.exists { app.swipeUp() }
        XCTAssertTrue(invalid.exists)
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testManualCapsuleStrengthAndLiveRounding() throws {
        let search = app.textFields["Search medications…"]
        search.tap(); search.typeText("Cisapride")
        let medication = app.staticTexts["Cisapride (compounded)"].firstMatch
        XCTAssertTrue(medication.waitForExistence(timeout:4)); medication.tap()
        app.segmentedControls.buttons["kg"].tap()
        let weight = app.textFields["dose.sheet.weight"]
        weight.tap(); weight.typeText("25"); app.buttons["dose.keyboard.done"].tap()
        let strength = app.textFields["dose.strength.manual"]
        revealDoseControl(strength)
        XCTAssertTrue(strength.isHittable); strength.tap(); strength.typeText("2")
        app.buttons["dose.keyboard.done"].tap()
        let low = app.buttons["dose.level.low"]
        revealDoseControl(low); low.tap()
        XCTAssertTrue(low.isSelected)
        let calculate = app.buttons["dose.calculate"]
        revealDoseControl(calculate)
        XCTAssertTrue(calculate.isEnabled)
        calculate.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap()
        let quantity = app.staticTexts["dose.result.quantity"]
        XCTAssertTrue(quantity.waitForExistence(timeout:5))
        revealDoseControl(quantity)
        for (mode,units) in [("Round up","2 whole capsule(s)"),("Round down","1 whole capsule(s)"),("Exact math","1.25 capsule(s) equivalent"),("Nearest whole","1 whole capsule(s)")] {
            let rounding = app.segmentedControls["dose.rounding"]
            revealDoseControl(rounding, towardEarlierFields:true)
            XCTAssertTrue(rounding.isHittable); rounding.buttons[mode].tap()
            for _ in 0..<16 where !quantity.isHittable { app.swipeUp() }
            XCTAssertTrue(quantity.label.contains(units),quantity.label)
            XCTAssertTrue(quantity.label.contains(mode),quantity.label)
        }
    }

    func testCoreVetPilotFlow() throws {
        XCTAssertTrue(app.staticTexts["VetPilot"].exists)
        XCTAssertTrue(app.tabBars.buttons["Dose"].exists)
        XCTAssertTrue(app.tabBars.buttons["My Clinic"].exists)
        XCTAssertTrue(app.tabBars.buttons["Breeds"].exists)
        XCTAssertTrue(app.tabBars.buttons["Nutrition"].exists)

        let custom = app.buttons["dose.custom"]
        XCTAssertTrue(custom.waitForExistence(timeout: 3))
        custom.tap()
        XCTAssertTrue(app.navigationBars["Custom medications"].waitForExistence(timeout: 3))
        app.buttons["Done"].tap()

        // Reproduces the reported issue: open medication first, then enter weight in the sheet.
        let search = app.textFields["Search medications…"]
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        search.tap()
        search.typeText("carprofen")

        let carprofen = app.staticTexts["Carprofen (Rimadyl)"]
        XCTAssertTrue(carprofen.waitForExistence(timeout: 3))
        carprofen.tap()

        let sheetWeight = app.textFields["dose.sheet.weight"]
        XCTAssertTrue(sheetWeight.waitForExistence(timeout: 3))
        sheetWeight.tap()
        sheetWeight.typeText("22.046226218")

        let keyboardDone = app.buttons["dose.keyboard.done"]
        if keyboardDone.waitForExistence(timeout: 2) {
            keyboardDone.tap()
        }

        let calculate = app.buttons["dose.calculate"]
        for _ in 0..<12 where !calculate.isHittable { app.swipeUp() }
        XCTAssertTrue(calculate.waitForExistence(timeout: 3))
        XCTAssertTrue(calculate.isEnabled)
        for _ in 0..<12 where !calculate.isHittable { app.swipeUp() }
        let lowChoice = app.buttons["dose.level.low"]
        let highChoice = app.buttons["dose.level.high"]
        let recommendedChoice = app.buttons["dose.level.recommended"]
        revealDoseControl(recommendedChoice,towardEarlierFields:true)
        XCTAssertFalse(lowChoice.exists)
        XCTAssertFalse(highChoice.exists)
        XCTAssertTrue(recommendedChoice.label.contains("Recommended / Exact Math"))
        XCTAssertTrue(recommendedChoice.label.contains("4.4 mg/kg"))
        recommendedChoice.tap()
        XCTAssertTrue(app.buttons["dose.recommended"].exists,"Retain the toolbar shortcut")

        let doseResult = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "44 mg")).firstMatch
        XCTAssertTrue(doseResult.waitForExistence(timeout: 3))
        let quantity = app.staticTexts["dose.result.quantity"]
        for _ in 0..<4 where !quantity.exists { app.swipeUp() }
        XCTAssertTrue(quantity.exists)
        XCTAssertTrue(quantity.label.contains("Exact math: 1.76 tablet(s) equivalent"))
        // Regression: taps must update the displayed administration immediately,
        // without clearing the result or requiring another Calculate tap.
        for (mode, expected) in [("Round down", "1 whole tablet(s)"), ("Round up", "2 whole tablet(s)"), ("Exact math", "1.76 tablet(s) equivalent"), ("Nearest whole", "2 whole tablet(s)")] {
            let rounding = app.segmentedControls["dose.rounding"]
            revealDoseControl(rounding, towardEarlierFields:true)
            XCTAssertTrue(rounding.isHittable)
            rounding.buttons[mode].tap()
            for _ in 0..<16 where !quantity.isHittable { app.swipeUp() }
            XCTAssertTrue(quantity.exists, "Rounding must retain the calculation")
            XCTAssertTrue(quantity.label.contains(expected), quantity.label)
            XCTAssertTrue(quantity.label.contains(mode), quantity.label)
        }


        for _ in 0..<20 where !sheetWeight.isHittable { app.swipeDown() }
        let q12 = app.buttons["dose.frequency.q12h"]
        // A partially clipped lazy-grid button can be reported as hittable.
        // Bring its center clear of the navigation bar before tapping.
        for _ in 0..<24 {
            if q12.exists && q12.isHittable && q12.frame.midY > 170 && q12.frame.midY < 680 { break }
            let up = !q12.exists || q12.frame.midY >= 680
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.72 : 0.4))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.4 : 0.72))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(q12.exists && q12.isHittable)
        XCTAssertGreaterThan(q12.frame.midY, 170)
        XCTAssertLessThan(q12.frame.midY, 680)
        q12.tap()

        let overrideWarning = app.staticTexts["dose.frequency.override.warning"]
        for _ in 0..<5 where !overrideWarning.isHittable { app.swipeUp() }
        XCTAssertTrue(overrideWarning.exists)

        // Lazy Form rows can report isHittable while clipped or behind the
        // navigation bar. Verify the full button is in the sheet viewport.
        for _ in 0..<24 {
            if calculate.exists && calculate.isHittable && calculate.frame.minY >= 150 && calculate.frame.maxY <= app.frame.maxY - 50 { break }
            let up = !calculate.exists || calculate.frame.maxY > app.frame.maxY - 50
            let start = app.coordinate(withNormalizedOffset: CGVector(dx:0.5,dy:up ? 0.72 : 0.4))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx:0.5,dy:up ? 0.4 : 0.72))
            start.press(forDuration:0.05,thenDragTo:end)
        }
        XCTAssertTrue(calculate.exists && calculate.isHittable)
        XCTAssertGreaterThanOrEqual(calculate.frame.minY,150)
        XCTAssertLessThanOrEqual(calculate.frame.maxY,app.frame.maxY - 50)
        XCTAssertTrue(calculate.isEnabled)
        print("CARPROFEN_Q12_CALCULATE_FRAME=\(calculate.frame)")
        calculate.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap()
        let q12Amount = app.staticTexts["dose.candidate.amount"]
        XCTAssertTrue(q12Amount.waitForExistence(timeout:5),app.debugDescription)
        XCTAssertTrue(q12Amount.label.contains("22 mg"),q12Amount.label)
        XCTAssertTrue(q12Amount.label.contains("q12h"),q12Amount.label)
        // This specific 25-mg strength cannot exactly deliver the fixed 22-mg
        // per-administration target. It must not become a dispense instruction.
        let blocked = app.staticTexts["dose.candidate.rounded"]
        _ = blocked.waitForExistence(timeout:3)
        for _ in 0..<12 where !blocked.isHittable { app.swipeUp() }
        XCTAssertTrue(blocked.exists)
        XCTAssertTrue(blocked.label.contains("outside the selected dose range"),blocked.label)
        let duration = app.buttons["dose.supply.7"]
        for _ in 0..<24 {
            if duration.exists && duration.isHittable && duration.frame.minY >= 150 && duration.frame.maxY <= app.frame.maxY - 50 { break }
            let down = !duration.exists || duration.frame.minY < 150
            let start = app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:down ? 0.4 : 0.72))
            let end = app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:down ? 0.72 : 0.4))
            start.press(forDuration:0.05,thenDragTo:end)
        }
        XCTAssertTrue(duration.isHittable, "Rounding must not remove duration controls")
        XCTAssertGreaterThanOrEqual(duration.frame.minY,150)
        XCTAssertLessThanOrEqual(duration.frame.maxY,app.frame.maxY - 50)
        duration.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap()
        let supply = app.staticTexts["dose.supply.summary"]
        for _ in 0..<16 where !supply.isHittable { app.swipeUp() }
        XCTAssertTrue(supply.label.contains("Candidate quantity: 14 whole tablet(s)"), supply.label)
        XCTAssertTrue(supply.label.contains("Not an approved dispensing instruction"), supply.label)

        app.buttons["dose.done"].tap()

        app.tabBars.buttons["My Clinic"].tap()
        XCTAssertTrue(app.navigationBars["My Clinic"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.tabBars.buttons["X-Ray"].exists)

        app.tabBars.buttons["Breeds"].tap()
        XCTAssertTrue(app.staticTexts["Breed predisposition library"].waitForExistence(timeout: 3))
        let breedSearch = app.textFields["Search breed or condition…"]
        XCTAssertTrue(breedSearch.waitForExistence(timeout: 3))
        breedSearch.tap()
        breedSearch.typeText("German")
        XCTAssertTrue(app.staticTexts["German Shepherd Dog"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Hip/elbow dysplasia")).firstMatch.waitForExistence(timeout: 3))
    }

    func testInjectableIsSingleDoseOnly() throws {
        let search = app.textFields["Search medications…"]
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        search.tap()
        search.typeText("Cerenia Injectable")

        let cerenia = app.staticTexts["Maropitant citrate (Cerenia Injectable)"].firstMatch
        XCTAssertTrue(cerenia.waitForExistence(timeout: 3))
        cerenia.tap()

        let sheetWeight = app.textFields["dose.sheet.weight"]
        XCTAssertTrue(sheetWeight.waitForExistence(timeout: 3))
        sheetWeight.tap()
        sheetWeight.typeText("22.046226218")

        let keyboardDone = app.buttons["dose.keyboard.done"]
        if keyboardDone.waitForExistence(timeout: 2) {
            keyboardDone.tap()
        }

        let calculate = app.buttons["dose.calculate"]
        for _ in 0..<12 where !calculate.isHittable { app.swipeUp() }
        XCTAssertTrue(calculate.waitForExistence(timeout: 3))
        calculate.tap()

        let injectableNotice = app.staticTexts["dose.injectable.single"]
        for _ in 0..<12 {
            if injectableNotice.exists { break }
            app.swipeUp()
        }
        XCTAssertTrue(injectableNotice.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["dose.supply.7"].exists)
        XCTAssertFalse(app.buttons["dose.supply.14"].exists)
        XCTAssertFalse(app.buttons["dose.supply.30"].exists)
    }

    func testDemoRecordingFlow() throws {
        sleep(1)

        let search = app.textFields["Search medications…"]
        search.tap()
        search.typeText("gabapentin")

        let gabapentin = app.staticTexts["Gabapentin · Capsule (Neurontin / generics)"].firstMatch
        XCTAssertTrue(gabapentin.waitForExistence(timeout: 3))
        gabapentin.tap()

        let sheetWeight = app.textFields["dose.sheet.weight"]
        XCTAssertTrue(sheetWeight.waitForExistence(timeout: 3))
        sheetWeight.tap()
        sheetWeight.typeText("22.046226218")

        let keyboardDone = app.buttons["dose.keyboard.done"]
        if keyboardDone.waitForExistence(timeout: 2) {
            keyboardDone.tap()
        }

        let strengthButton = app.buttons["gabapentin.strength.100"]
        for _ in 0..<8 where !strengthButton.isHittable { app.swipeUp() }
        strengthButton.tap()
        let scheduleButton = app.buttons["gabapentin.frequency.q6h"]
        for _ in 0..<8 where !scheduleButton.isHittable { app.swipeUp() }
        scheduleButton.tap()
        let week = app.buttons["7 days"]
        for _ in 0..<8 where !week.isHittable { app.swipeUp() }
        week.tap()
        let calculateGabapentin = app.buttons["gabapentin.calculate"]
        for _ in 0..<8 where !calculateGabapentin.isHittable { app.swipeUp() }
        XCTAssertTrue(calculateGabapentin.exists); calculateGabapentin.tap()
        XCTAssertTrue(app.staticTexts["gabapentin.calculate.status"].exists)
        let course = app.staticTexts["gabapentin.course"]
        for _ in 0..<8 where !course.isHittable { app.swipeUp() }
        XCTAssertTrue(course.waitForExistence(timeout: 3))
        XCTAssertTrue(course.label.contains("28 administrations"))
        XCTAssertTrue(course.label.contains("42"))
        let amount = app.staticTexts["gabapentin.amount"]
        for _ in 0..<8 where !amount.isHittable { app.swipeUp() }
        XCTAssertTrue(amount.waitForExistence(timeout: 3))
        XCTAssertTrue(amount.label.contains("150"))
        for (mode, units, total) in [("Round up", "2 whole capsule(s)", "56 whole capsule(s)"), ("Round down", "1 whole capsule(s)", "28 whole capsule(s)")] {
            let control = app.buttons["gabapentin.rounding." + mode]
            for _ in 0..<10 where !control.isHittable { app.swipeDown() }
            XCTAssertTrue(control.exists); control.tap()
            let rounded = app.staticTexts["gabapentin.rounded.amount"]
            for _ in 0..<10 where !rounded.isHittable { app.swipeUp() }
            XCTAssertTrue(rounded.label.contains(units))
            let totalLabel = app.staticTexts["gabapentin.rounded.course"]
            for _ in 0..<8 where !totalLabel.isHittable { app.swipeUp() }
            XCTAssertTrue(totalLabel.label.contains(total))
            XCTAssertTrue(totalLabel.label.contains("Not an approved dispensing instruction"))
        }

        for _ in 0..<8 where !app.segmentedControls["gabapentin.purpose"].isHittable { app.swipeDown() }
        app.segmentedControls["gabapentin.purpose"].buttons["Fractious"].tap()
        for _ in 0..<8 where !amount.isHittable { app.swipeUp() }
        XCTAssertTrue(amount.label.contains("500"))
        sleep(2)

        app.buttons["dose.done"].tap()
        app.tabBars.buttons["My Clinic"].tap()
        XCTAssertTrue(app.navigationBars["My Clinic"].waitForExistence(timeout: 3))
        sleep(2)

        app.tabBars.buttons["Breeds"].tap()
        let breedSearch = app.textFields["Search breed or condition…"]
        breedSearch.tap()
        breedSearch.typeText("German")
        XCTAssertTrue(app.staticTexts["German Shepherd Dog"].waitForExistence(timeout: 3))
        sleep(3)
    }

    func testNutritionTabDogAndCatSmokeFlow() throws {
        app.tabBars.buttons["Nutrition"].tap()
        XCTAssertTrue(app.staticTexts["Nutrition & weight plan"].waitForExistence(timeout: 4))
        let weight = app.textFields["nutrition.weight"]
        XCTAssertTrue(weight.exists)
        app.segmentedControls.buttons["kg"].tap()
        replaceNutritionText(weight, with: "12")
        let score = app.buttons["nutrition.bcs.7"]
        scrollNutritionTo(score)
        score.tap()
        let status = app.staticTexts["nutrition.result.status"]
        scrollNutritionTo(status)
        XCTAssertEqual(status.label, "Obese (PNA)")
        XCTAssertEqual(app.staticTexts["nutrition.result.idealWeight"].label, "~10 kg / 22.05 lb")
        assertNutritionCalories("315 kcal/day")
        let cat = app.segmentedControls.buttons["Cat"]
        scrollNutritionTo(cat, towardTop: true)
        cat.tap()
        replaceNutritionText(weight, with: "6")
        scrollNutritionTo(status)
        XCTAssertEqual(status.label, "Obese (PNA)")
        XCTAssertEqual(app.staticTexts["nutrition.result.idealWeight"].label, "~5 kg / 11.03 lb")
        assertNutritionCalories("187 kcal/day")
    }

    func testNutritionReproductiveStatusAndWeightUnitConversion() throws {
        app.tabBars.buttons["Nutrition"].tap()
        app.segmentedControls.buttons["kg"].tap()
        let weight = app.textFields["nutrition.weight"]
        replaceNutritionText(weight, with: "10")
        assertNutritionCalories("551 kcal/day")

        let intact = app.segmentedControls.buttons["Intact"]
        scrollNutritionTo(intact, towardTop: true)
        intact.tap()
        assertNutritionCalories("630 kcal/day")

        let pounds = app.segmentedControls.buttons["lb"]
        scrollNutritionTo(pounds, towardTop: true)
        pounds.tap()
        XCTAssertEqual(Double(weight.value as? String ?? "") ?? .nan, 22.05, accuracy: 0.00001)
        let currentWeight = app.staticTexts["nutrition.result.weight"]
        scrollNutritionTo(currentWeight)
        XCTAssertEqual(currentWeight.label, "22.05 lb / 10 kg")
        assertNutritionCalories("630 kcal/day")

        let cat = app.segmentedControls.buttons["Cat"]
        scrollNutritionTo(cat, towardTop: true)
        cat.tap()
        app.segmentedControls.buttons["kg"].tap()
        replaceNutritionText(weight, with: "4")
        assertNutritionCalories("277 kcal/day")
        let neutered = app.segmentedControls.buttons["Spayed / Neutered"]
        scrollNutritionTo(neutered, towardTop: true)
        neutered.tap()
        let status = app.staticTexts["nutrition.result.status"]
        scrollNutritionTo(status)
        XCTAssertEqual(status.label, "Ideal range")
        XCTAssertEqual(app.staticTexts["nutrition.result.idealWeight"].label, "~4 kg / 8.82 lb")
        assertNutritionCalories("238 kcal/day")
    }

    func testNutritionUnderweightNeedsClinicalPlanEvenWithTarget() throws {
        app.tabBars.buttons["Nutrition"].tap()
        app.segmentedControls.buttons["kg"].tap()
        replaceNutritionText(app.textFields["nutrition.weight"], with: "10")
        assertNutritionCalories("551 kcal/day")

        let thin = app.buttons["nutrition.bcs.3"]
        scrollNutritionTo(thin, towardTop: true)
        thin.tap()
        let status = app.staticTexts["nutrition.result.status"]
        scrollNutritionTo(status)
        XCTAssertEqual(status.label, "Underweight")
        XCTAssertTrue(app.staticTexts["nutrition.result.idealUnavailable"].exists)
        let unavailable = app.staticTexts["nutrition.result.unavailable"]
        scrollNutritionTo(unavailable)
        XCTAssertFalse(app.staticTexts["nutrition.result.calories"].exists)

        let target = app.textFields["nutrition.clinicianTarget"]
        scrollNutritionTo(target, towardTop: true)
        replaceNutritionText(target, with: "12")
        let recordedTarget = app.staticTexts["nutrition.result.clinicianTarget"]
        scrollNutritionTo(recordedTarget)
        XCTAssertEqual(recordedTarget.label, "12 kg / 26.46 lb")
        scrollNutritionTo(unavailable)
        XCTAssertFalse(app.staticTexts["nutrition.result.calories"].exists)

        // Species changes must not turn an underweight patient's reference
        // target or target RER into an automatic calorie prescription.
        let cat = app.segmentedControls.buttons["Cat"]
        scrollNutritionTo(cat, towardTop: true)
        cat.tap()
        scrollNutritionTo(status)
        XCTAssertEqual(status.label, "Underweight")
        scrollNutritionTo(unavailable)
        XCTAssertFalse(app.staticTexts["nutrition.result.calories"].exists)
    }

    func testNutritionIntakeOverrideFloorAndRecovery() throws {
        app.tabBars.buttons["Nutrition"].tap()
        app.segmentedControls.buttons["kg"].tap()
        replaceNutritionText(app.textFields["nutrition.weight"], with: "12")
        let score = app.buttons["nutrition.bcs.7"]
        scrollNutritionTo(score)
        score.tap()
        assertNutritionCalories("315 kcal/day")

        let intake = app.textFields["nutrition.currentCalories"]
        scrollNutritionTo(intake, towardTop: true)
        replaceNutritionText(intake, with: "600")
        assertNutritionCalories("480 kcal/day")

        scrollNutritionTo(intake, towardTop: true)
        replaceNutritionText(intake, with: "100")
        scrollNutritionTo(app.staticTexts["nutrition.result.unavailable"])
        XCTAssertFalse(app.staticTexts["nutrition.result.calories"].exists,
                       "A below-floor intake must clear the previous calorie recommendation")
        let caution = app.staticTexts["nutrition.result.caution"]
        scrollNutritionTo(caution)
        XCTAssertTrue(caution.label.contains("60%"))

        scrollNutritionTo(intake, towardTop: true)
        replaceNutritionText(intake, with: "")
        assertNutritionCalories("315 kcal/day")
        XCTAssertFalse(app.staticTexts["nutrition.result.unavailable"].exists)
    }

    private func scrollNutritionTo(_ element: XCUIElement, towardTop: Bool = false,
                                   file: StaticString = #filePath, line: UInt = #line) {
        // Full-screen flicks can skip an entire row of the lazy BCS grid.
        // Use bounded drags and correct direction when a materialized target
        // is above the viewport. Do not change any clinical expectations.
        let top = app.frame.minY + 130
        let bottom = app.frame.maxY - 100
        for _ in 0..<32 {
            let exists = element.exists
            let frame = exists ? element.frame : .zero
            if exists && element.isHittable && frame.minY >= top && frame.maxY <= bottom { return }
            let down = exists && !frame.isEmpty ? frame.minY < top : towardTop
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.46 : 0.64))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.64 : 0.46))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(element.exists && element.isHittable,
                      "Nutrition control did not become visible: \(element)", file: file, line: line)
        XCTAssertGreaterThanOrEqual(element.frame.minY, top, file: file, line: line)
        XCTAssertLessThanOrEqual(element.frame.maxY, bottom, file: file, line: line)
    }

    private func replaceNutritionText(_ field: XCUIElement, with text: String,
                                      file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(field.isHittable, file: file, line: line)
        field.tap()
        let prior = field.value as? String ?? ""
        // An empty TextField reports its placeholder as value on some iOS
        // versions; only erase an actual numeric entry.
        if !prior.isEmpty && Double(prior) != nil {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: prior.count))
        }
        if !text.isEmpty { field.typeText(text) }
        let done = app.buttons["nutrition.keyboard.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 3), file: file, line: line)
        done.tap()
    }

    private func assertNutritionCalories(_ expected: String,
                                        file: StaticString = #filePath, line: UInt = #line) {
        let calories = app.staticTexts["nutrition.result.calories"]
        scrollNutritionTo(calories, file: file, line: line)
        XCTAssertEqual(calories.label, expected, file: file, line: line)
    }

    func testInsulinStrengthMismatchCannotCalculate() throws {
        let search = app.textFields["Search medications…"]
        search.tap()
        search.typeText("Insulin glargine")
        let medication = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Insulin glargine (")).firstMatch
        XCTAssertTrue(medication.waitForExistence(timeout: 4))
        medication.tap()
        let weight = app.textFields["dose.sheet.weight"]
        weight.tap()
        weight.typeText("22.046226218")
        if app.buttons["dose.keyboard.done"].exists { app.buttons["dose.keyboard.done"].tap() }
        let concentration = app.textFields["dose.concentration"]
        for _ in 0..<10 where !concentration.isHittable { app.swipeUp() }
        concentration.tap()
        let prior = concentration.value as? String ?? "100"
        concentration.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: prior.count))
        concentration.typeText("300")
        let error = app.staticTexts["dose.concentration.error"]
        XCTAssertTrue(error.waitForExistence(timeout: 3))
        XCTAssertTrue(error.label.contains("requires U-100"))
        if app.buttons["dose.keyboard.done"].exists { app.buttons["dose.keyboard.done"].tap() }
        let calculate = app.buttons["dose.calculate"]
        for _ in 0..<12 where !calculate.exists { app.swipeUp() }
        XCTAssertTrue(calculate.waitForExistence(timeout: 3))
        XCTAssertFalse(calculate.isEnabled)
    }

    func testInvalidConcentrationCannotCalculate() throws {
        let search = app.textFields["Search medications…"]
        search.tap()
        search.typeText("Metacam maintenance")
        let medication = app.staticTexts["Meloxicam (Metacam maintenance)"]
        XCTAssertTrue(medication.waitForExistence(timeout: 4))
        medication.tap()
        let weight = app.textFields["dose.sheet.weight"]
        weight.tap()
        weight.typeText("22.046226218")
        if app.buttons["dose.keyboard.done"].exists { app.buttons["dose.keyboard.done"].tap() }
        let concentration = app.textFields["dose.concentration"]
        for _ in 0..<4 where !concentration.isHittable { app.swipeUp() }
        concentration.tap()
        let prior = concentration.value as? String ?? "1.5"
        concentration.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: prior.count))
        concentration.typeText("0")
        XCTAssertTrue(app.staticTexts["dose.concentration.error"].exists)
        if app.buttons["dose.keyboard.done"].exists { app.buttons["dose.keyboard.done"].tap() }
        let calculate = app.buttons["dose.calculate"]
        for _ in 0..<12 where !calculate.exists { app.swipeUp() }
        XCTAssertTrue(calculate.exists)
        XCTAssertFalse(calculate.isEnabled)
    }

    func testInjectionExactMathUsesExplicitPrescriptionOnly() throws {
        let search = app.textFields["Search medications…"]
        search.tap(); search.typeText("Propofol")
        let medication = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Propofol")).firstMatch
        XCTAssertTrue(medication.waitForExistence(timeout: 4)); medication.tap()
        app.segmentedControls.buttons["kg"].tap()
        let weight = app.textFields["dose.sheet.weight"]
        weight.tap(); weight.typeText("10")
        app.buttons["dose.keyboard.done"].tap()
        let dose = app.textFields["dose.injection.prescribed"]
        revealDoseControl(dose)
        XCTAssertFalse(app.buttons["dose.level.low"].exists)
        XCTAssertFalse(app.buttons["dose.level.high"].exists)
        XCTAssertFalse(app.buttons["dose.level.midpoint"].exists)
        XCTAssertFalse(app.buttons["dose.level.recommended"].exists)
        let exact = app.buttons["dose.exact"]
        XCTAssertFalse(exact.isEnabled, "A ranged injection must not choose a dose automatically")
        let amount = app.staticTexts["dose.candidate.amount"]
        for (prescribed, expected) in [("2", "20 mg"), ("4", "40 mg"), ("6", "60 mg")] {
            revealDoseControl(dose, towardEarlierFields: true)
            dose.tap()
            let prior = dose.value as? String ?? ""
            if Double(prior) != nil { dose.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: prior.count)) }
            dose.typeText(prescribed)
            app.buttons["dose.keyboard.done"].tap()
            XCTAssertTrue(exact.isEnabled); exact.tap()
            XCTAssertTrue(amount.waitForExistence(timeout: 4))
            XCTAssertTrue(amount.label.contains(expected), amount.label)
            let calculate = app.buttons["dose.calculate"]
            revealDoseControl(calculate, towardEarlierFields: true); calculate.tap()
            XCTAssertTrue(amount.label.contains(expected), amount.label)
        }
        revealDoseControl(dose, towardEarlierFields: true); dose.tap()
        dose.typeText(XCUIKeyboardKey.delete.rawValue + "7")
        app.buttons["dose.keyboard.done"].tap()
        XCTAssertFalse(exact.isEnabled, "Out-of-protocol dose must not calculate")
        XCTAssertFalse(amount.exists, "Changing the prescription clears the old result")
    }

    func testPotassiumNeedsExplicitPrescription() throws {
        let search = app.textFields["Search medications…"]
        search.tap()
        search.typeText("potassium chloride")
        let medication = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Potassium chloride")).firstMatch
        XCTAssertTrue(medication.waitForExistence(timeout: 4))
        medication.tap()
        let weight = app.textFields["dose.sheet.weight"]
        XCTAssertTrue(weight.waitForExistence(timeout: 4))
        weight.tap()
        weight.typeText("22.046226218")
        app.buttons["dose.keyboard.done"].tap()
        let rate = app.textFields["dose.potassium.prescribed.rate"]
        for _ in 0..<8 where !rate.isHittable { app.swipeUp() }
        XCTAssertTrue(rate.exists)
        let calculate = app.buttons["dose.calculate"]
        for _ in 0..<3 where !calculate.isHittable { app.swipeUp() }
        XCTAssertFalse(calculate.isEnabled)
        for _ in 0..<3 where !rate.isHittable { app.swipeDown() }
        rate.tap()
        rate.typeText("0.6")
        app.buttons["dose.keyboard.done"].tap()
        for _ in 0..<3 where !calculate.isHittable { app.swipeUp() }
        XCTAssertFalse(calculate.isEnabled)
        for _ in 0..<3 where !rate.isHittable { app.swipeDown() }
        rate.tap()
        rate.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "0.1")
        app.buttons["dose.keyboard.done"].tap()
        for _ in 0..<3 where !calculate.isHittable { app.swipeUp() }
        XCTAssertTrue(calculate.isEnabled)
        for _ in 0..<12 where !calculate.isHittable { app.swipeUp() }
        calculate.tap()
        XCTAssertEqual(app.state, .runningForeground)
        let result = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "mEq/hr")).firstMatch
        for _ in 0..<4 where !result.exists { app.swipeUp() }
        XCTAssertTrue(result.exists)
        let exact = app.buttons["dose.level.exact"]
        revealDoseControl(exact,towardEarlierFields:true)
        XCTAssertEqual(exact.label, "Exact Math")
        exact.tap()
        XCTAssertFalse(app.alerts["Recommended Dose"].exists)
        XCTAssertTrue(result.waitForExistence(timeout: 4))
    }
    func testMedicationInputsPrecedeCalculateAndSelectionsSurvive() throws {
        let search = app.textFields["Search medications…"]
        search.tap(); search.typeText("Cefpodoxime")
        let med = app.staticTexts["Cefpodoxime proxetil (Simplicef)"]
        XCTAssertTrue(med.waitForExistence(timeout: 4)); med.tap()
        app.segmentedControls.buttons["kg"].tap()
        let weight = app.textFields["dose.sheet.weight"]
        weight.tap(); weight.typeText("10")
        app.buttons["dose.keyboard.done"].tap()
        let low = app.buttons["dose.level.low"], high = app.buttons["dose.level.high"], recommendation = app.buttons["dose.level.recommended"]
        revealDoseControl(low)
        XCTAssertTrue(low.label.contains("Low Dose")); XCTAssertTrue(low.label.contains("5 mg/kg"))
        XCTAssertTrue(high.label.contains("High Dose")); XCTAssertTrue(high.label.contains("10 mg/kg"))
        XCTAssertTrue(recommendation.label.contains("Recommended / Mid-range"))
        XCTAssertTrue(recommendation.label.contains("7.5 mg/kg"))
        recommendation.tap()
        XCTAssertFalse(app.alerts["Recommended Dose"].exists)
        let midpointCalculate = app.buttons["dose.calculate"]
        // Recommended now calculates and scrolls to the result; Calculate is above it.
        revealDoseControl(midpointCalculate,towardEarlierFields:true)
        midpointCalculate.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap()
        let midpointAmount = app.staticTexts["dose.candidate.amount"]
        XCTAssertTrue(midpointAmount.waitForExistence(timeout:5))
        XCTAssertTrue(midpointAmount.label.contains("75 mg"),midpointAmount.label)
        revealDoseControl(high,towardEarlierFields:true); high.tap()
        let frequency = app.buttons["dose.frequency.recommended"]
        for _ in 0..<8 where !frequency.isHittable { app.swipeUp() }
        XCTAssertTrue(frequency.exists)
        let days = app.buttons["dose.supply.7"]
        revealDoseControl(days)
        days.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap()
        XCTAssertFalse(app.staticTexts["dose.candidate.amount"].exists)
        let calculate = app.buttons["dose.calculate"]
        revealDoseControl(calculate)
        calculate.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap()
        let amount = app.staticTexts["dose.candidate.amount"]
        for _ in 0..<8 where !amount.isHittable { app.swipeUp() }
        XCTAssertTrue(amount.label.contains("100 mg"))
        let quantity = app.staticTexts["dose.result.quantity"]
        XCTAssertTrue(quantity.label.contains("Exact math: 1 tablet(s) equivalent"))
        let supply = app.staticTexts["dose.supply.summary"]
        for _ in 0..<8 where !supply.isHittable { app.swipeUp() }
        XCTAssertTrue(supply.label.contains("Give 1 tablet PO q24 hours for 7 days"))
        XCTAssertTrue(supply.label.contains("Quantity: 7 tablets"))
        let candidateShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        candidateShot.name = "Medication-candidate-first"; candidateShot.lifetime = .keepAlways; add(candidateShot)
        // A changed weight must clear the old calculated candidate, not show stale math.
        for _ in 0..<16 where !weight.isHittable { app.swipeDown() }
        weight.tap(); weight.typeText("0")
        app.buttons["dose.keyboard.done"].tap()
        XCTAssertFalse(app.staticTexts["dose.candidate.amount"].exists)
    }

    func testMyClinicCreateSearchFavoriteChecklistAndShare() throws {
        app.tabBars.buttons["My Clinic"].tap()
        XCTAssertFalse(app.tabBars.buttons["X-Ray"].exists)
        app.buttons["clinic.new"].tap()
        let title = "Exam kit " + UUID().uuidString.prefix(6)
        let titleField = app.textFields["clinic.editor.title"]
        XCTAssertTrue(titleField.waitForExistence(timeout: 4))
        titleField.tap(); titleField.typeText(title)
        app.buttons["clinic.keyboard.done"].tap()
        app.buttons["clinic.editor.add.step"].tap()
        let step = app.descendants(matching: .any).matching(identifier: "clinic.editor.step").firstMatch
        step.tap(); step.typeText("Check room supplies")
        app.buttons["clinic.keyboard.done"].tap()
        let equipmentButton = app.buttons["clinic.editor.add.equipment"]
        for _ in 0..<8 where !equipmentButton.isHittable { app.swipeUp() }
        equipmentButton.tap()
        let equipment = app.textFields["clinic.editor.equipment"].firstMatch
        for _ in 0..<6 where !equipment.isHittable { app.swipeUp() }
        equipment.tap(); equipment.typeText("Stethoscope")
        app.buttons["clinic.keyboard.done"].tap()
        app.buttons["clinic.editor.save"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 4)); search.tap(); search.typeText(title)
        if app.keyboards.buttons["Search"].exists { app.keyboards.buttons["Search"].tap() }
        let row = app.buttons["clinic.item." + title]
        XCTAssertTrue(row.waitForExistence(timeout: 4)); row.tap()
        let check = app.buttons["1. Check room supplies"]
        XCTAssertTrue(check.waitForExistence(timeout: 4)); check.tap()
        XCTAssertEqual(check.value as? String, "Checked")
        app.buttons["clinic.favorite"].tap()
        let pdf = app.buttons["clinic.share.pdf"]
        for _ in 0..<16 where !pdf.isHittable { app.swipeUp() }
        XCTAssertTrue(pdf.exists)
        pdf.tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 5) || app.buttons["Copy"].exists || app.buttons["Save to Files"].exists)
        let shareShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shareShot.name = "MyClinic-PDF-share-sheet"; shareShot.lifetime = .keepAlways; add(shareShot)
        // Persistence survives a normal app restart.
        app.terminate(); app.launch()
        XCTAssertTrue(app.staticTexts["Automatic dose calculator"].waitForExistence(timeout: 8))
        app.tabBars.buttons["My Clinic"].tap()
        app.segmentedControls.buttons["Favorites"].tap()
        let saved = app.buttons["clinic.item." + title]
        XCTAssertTrue(saved.waitForExistence(timeout: 4)); saved.tap()
        XCTAssertEqual(app.buttons["1. Check room supplies"].value as? String, "Not checked")
        let editable = app.buttons["clinic.share.file"]
        for _ in 0..<16 where !editable.isHittable { app.swipeUp() }
        XCTAssertTrue(editable.exists); editable.tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 5) || app.buttons["Copy"].exists || app.buttons["Save to Files"].exists)
    }

    func testSharingSettingsPersistRecipients() throws {
        app.tabBars.buttons["My Clinic"].tap()
        let settings = app.buttons["clinic.sharing.settings"]
        for _ in 0..<12 where !settings.isHittable { app.swipeUp() }
        settings.tap()
        let email = app.textFields["clinic.email.recipient"]
        for _ in 0..<8 where !email.isHittable { app.swipeUp() }
        email.tap()
        if let old = email.value as? String, old.contains("@") {
            email.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count))
        }
        email.typeText("review@example.com")
        app.swipeUp()
        let phone = app.textFields["clinic.text.recipient"]
        for _ in 0..<8 where !phone.isHittable { app.swipeUp() }
        phone.tap()
        if let old = phone.value as? String, old.contains("555") {
            phone.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count))
        }
        phone.typeText("2125550100")
        app.navigationBars.buttons["Done"].tap()
        app.terminate(); app.launch()
        XCTAssertTrue(app.staticTexts["Automatic dose calculator"].waitForExistence(timeout: 10))
        app.tabBars.buttons["My Clinic"].tap()
        XCTAssertTrue(app.navigationBars["My Clinic"].waitForExistence(timeout: 5))
        for _ in 0..<12 where !settings.isHittable { app.swipeUp() }
        settings.tap()
        for _ in 0..<8 where !email.isHittable { app.swipeUp() }
        XCTAssertEqual(email.value as? String, "review@example.com")
        for _ in 0..<8 where !phone.isHittable { app.swipeUp() }
        XCTAssertEqual(phone.value as? String, "2125550100")
    }

    func testEmailAndTextExportOfferShareFallbackOnSimulator() throws {
        app.tabBars.buttons["My Clinic"].tap()
        app.buttons["clinic.new"].tap()
        let titleField = app.textFields["clinic.editor.title"]
        XCTAssertTrue(titleField.waitForExistence(timeout: 4))
        titleField.tap(); titleField.typeText("Export fallback " + UUID().uuidString.prefix(6))
        app.buttons["clinic.keyboard.done"].tap()
        app.buttons["clinic.editor.save"].tap()
        let email = app.buttons["clinic.email.pdf"]
        for _ in 0..<16 where !email.isHittable { app.swipeUp() }
        email.tap()
        XCTAssertTrue(app.alerts["Email setup needed"].waitForExistence(timeout: 5))
        app.alerts.buttons["Choose email app"].tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 5) || app.buttons["Copy"].exists || app.buttons["Save to Files"].exists)
        app.terminate(); app.launch()
        XCTAssertTrue(app.staticTexts["Automatic dose calculator"].waitForExistence(timeout: 10))
        app.tabBars.buttons["My Clinic"].tap()
        XCTAssertTrue(app.navigationBars["My Clinic"].waitForExistence(timeout: 5))
        let text = app.buttons["clinic.text.file"]
        for _ in 0..<16 where !text.isHittable { app.swipeUp() }
        text.tap()
        XCTAssertTrue(app.alerts["Messages setup needed"].waitForExistence(timeout: 5))
        app.alerts.buttons["Choose sharing app"].tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 5) || app.buttons["Copy"].exists || app.buttons["Save to Files"].exists)
    }

}