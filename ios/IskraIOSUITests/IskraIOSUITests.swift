import XCTest

final class IskraIOSUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func isolatedApp(language: String = "ru") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(\(language))", "-AppleLocale", language == "en" ? "en_US" : "ru_RU"]
        app.launchEnvironment["ISKRA_UI_CHECKPOINT_NAMESPACE"] = UUID().uuidString
        return app
    }

    // Keep native reference frames in the local test report for comparison
    // across device sizes. Only the isolated game window is captured.
    private func recordScreen(_ app: XCUIApplication, _ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    private func chooseCampaign(_ app: XCUIApplication) {
        let tab = app.buttons["campaignMode"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        if !tab.isSelected { tab.tap() }
        XCTAssertTrue(app.buttons["launchRun"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["launchQuickSortie"].exists)
    }

    func testHangarPreviewDoesNotChangePilotOrModeAndOpensBestiary() {
        let app = isolatedApp()
        app.launch()
        let start = app.buttons["launchQuickSortie"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        XCTAssertTrue(start.isHittable)
        recordScreen(app, "hangar-ru")
        let pilot = app.buttons["pickRobot"]
        let pilotName = pilot.value as? String
        let next = app.buttons["hangarNextPreview"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        next.tap()
        let book = app.buttons["openHangarBestiary"]
        XCTAssertTrue(book.waitForExistence(timeout: 5))
        book.tap()
        XCTAssertTrue(app.staticTexts["encounterNotebook"].waitForExistence(timeout: 5))
        recordScreen(app, "bestiary-ru")
        app.buttons["Закрыть"].tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertEqual(pilot.value as? String, pilotName)
        chooseCampaign(app)
        XCTAssertTrue(app.buttons["pickMap"].isHittable)
        recordScreen(app, "hangar-campaign-ru")
        app.buttons["sortieMode"].tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["pickMap"].exists)
    }

    func testIgnitionReturnsToTheSamePausedMachine() {
        let app = isolatedApp()
        app.launch()
        let stage = app.descendants(matching: .any)["hangarRobotStage"]
        XCTAssertTrue(stage.waitForExistence(timeout: 10))
        let pause = app.buttons["hangarPausePreview"]
        if pause.exists { pause.tap() }
        let name = stage.value as? String
        let ignition = app.buttons["hangarIgniteReactor"]
        XCTAssertTrue(ignition.waitForExistence(timeout: 4))
        XCTAssertEqual(ignition.label,"Запустить реактор")
        XCTAssertTrue(ignition.isHittable)
        ignition.tap()
        let rearmed = NSPredicate(format: "enabled == true")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: rearmed, object: ignition)],
                                      timeout: 5), .completed)
        XCTAssertEqual(name,stage.value as? String)
        XCTAssertTrue(app.buttons["launchQuickSortie"].isHittable)
    }

    func testFieldLootGuideExplainsTheMagnetInBothLanguages() {
        for (language, hint) in [("ru", "Магнит притягивает весь опыт на поле."),
                                 ("en", "The magnet draws in all XP on the field.")] {
            let app = isolatedApp(language: language)
            app.launch()
            let help = app.buttons["controlHelp"]
            XCTAssertTrue(help.waitForExistence(timeout: 10))
            help.tap()
            let guide = app.descendants(matching: .any).matching(identifier: "fieldLootGuide").firstMatch
            XCTAssertTrue(guide.waitForExistence(timeout: 5))
            for _ in 0..<2 where !guide.isHittable { app.swipeUp() }
            guide.tap()
            XCTAssertTrue(app.staticTexts[hint].waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    func testEnglishSettingsAndQuickSortie() {
        let app = isolatedApp(language: "en")
        app.launch()

        let settings = app.buttons["openSettings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        for _ in 0..<2 where !settings.isHittable { app.scrollViews.firstMatch.swipeUp() }
        settings.tap()
        let music = app.sliders["musicVolume"]
        XCTAssertTrue(music.waitForExistence(timeout: 5))
        XCTAssertEqual(music.label, "Music")
        app.buttons["Close"].tap()

        let launch = app.buttons["launchQuickSortie"]
        XCTAssertTrue(launch.waitForExistence(timeout: 5))
        XCTAssertEqual(launch.label, "Quick sortie · 5–7 min")
        XCTAssertEqual(app.buttons["campaignMode"].label, "Campaign")
        recordScreen(app, "hangar-en")
        app.buttons["sortieDetails"].tap()
        XCTAssertTrue(app.staticTexts["quickSortieTargets"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["quickSortieTargets"].label, "Rust Wastes · Hammer → Scorcher → Rust Hive")
        app.buttons["Close"].tap()
        XCTAssertTrue(launch.waitForExistence(timeout: 5))
        for _ in 0..<2 where !launch.isHittable { app.scrollViews.firstMatch.swipeUp() }
        launch.tap()

        let pause = app.buttons["pauseRun"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        XCTAssertEqual(pause.label, "Pause")
        pause.tap()
        XCTAssertEqual(app.buttons["resumeRun"].label, "Resume")
        let end = app.buttons["quitRun"]
        XCTAssertEqual(end.label, "End sortie")
        end.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["End"].tap()
        let result = app.staticTexts["runResultTitle"]
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        XCTAssertEqual(result.label, "Sortie ended")
        XCTAssertEqual(app.buttons["returnHangar"].label, "Return to hangar")
    }

    func testCollectionTrialKeepsTheSelectedRobotAndDoesNotUnlockIt() {
        let app = isolatedApp()
        app.launch()
        let hub = app.buttons["openHangarReadyBuilds"]
        XCTAssertTrue(hub.waitForExistence(timeout: 10))
        for _ in 0..<3 where !hub.isHittable { app.scrollViews.firstMatch.swipeUp() }
        hub.tap()
        let collection = app.segmentedControls["robotHubPage"].buttons["Коллекция"]
        XCTAssertTrue(collection.waitForExistence(timeout: 5))
        collection.tap()
        let secret = app.buttons["evolutionEntry-liveWire"]
        XCTAssertTrue(secret.waitForExistence(timeout: 5))
        XCTAssertEqual(secret.value as? String, "Не открыто")
        secret.tap()
        XCTAssertFalse(app.buttons["tryEvolution"].exists)
        let fan = app.buttons["evolutionEntry-carousel"]
        fan.tap()
        let trial = app.buttons["tryEvolution"]
        XCTAssertTrue(trial.waitForExistence(timeout: 5))
        for _ in 0..<3 where !trial.isHittable { app.scrollViews.firstMatch.swipeUp() }
        trial.tap()
        let pause = app.buttons["pauseRun"]
        XCTAssertTrue(pause.waitForExistence(timeout: 8))
        pause.tap()
        let back = app.buttons["returnToCollection"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        for _ in 0..<3 where !back.isHittable { app.scrollViews.firstMatch.swipeUp() }
        back.tap()
        XCTAssertTrue(fan.waitForExistence(timeout: 6))
        XCTAssertTrue(fan.isSelected)
        XCTAssertEqual(fan.value as? String, "Не открыто")
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    func testDailySortieOffersInviteAndReturnsWithoutCampaignRewards() {
        let app = isolatedApp()
        app.launch()
        let day = app.buttons["openDailySortie"]
        XCTAssertTrue(day.waitForExistence(timeout: 10))
        for _ in 0..<3 where !day.isHittable { app.scrollViews.firstMatch.swipeUp() }
        day.tap()
        let start = app.buttons["startDailySortie"]
        XCTAssertTrue(start.waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["shareDailySortie"].exists)
        for _ in 0..<3 where !start.isHittable { app.scrollViews.firstMatch.swipeUp() }
        start.tap()
        let home = endCurrentRun(app)
        XCTAssertTrue(app.staticTexts["independentSortieResult"].waitForExistence(timeout: 5))
        home.tap()
        XCTAssertTrue(day.waitForExistence(timeout: 5))
    }

    func testReadyBuildPracticeFromHangarReturnsToTheSameBuild() {
        let app = isolatedApp()
        app.launch()

        let gallery = app.buttons["openHangarReadyBuilds"]
        XCTAssertTrue(gallery.waitForExistence(timeout: 10))
        for _ in 0..<2 where !gallery.isHittable { app.scrollViews.firstMatch.swipeUp() }
        gallery.tap()

        let rocket = app.buttons["readyBuild-rocket"]
        XCTAssertTrue(rocket.waitForExistence(timeout: 5))
        rocket.tap()
        let start = app.buttons["launchWorkshopReadyBuild"]
        XCTAssertTrue(start.isHittable)
        XCTAssertEqual(start.label, "Испытать сборку")
        start.tap()

        let pause = app.buttons["pauseRun"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        pause.tap()
        let returnToBuilds = app.buttons["returnReadyBuilds"]
        XCTAssertTrue(returnToBuilds.waitForExistence(timeout: 5))
        returnToBuilds.tap()

        XCTAssertTrue(rocket.waitForExistence(timeout: 5))
        XCTAssertTrue(rocket.isSelected)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        app.buttons["closeWorkshopReadyBuilds"].tap()
        XCTAssertTrue(gallery.waitForExistence(timeout: 5))
        chooseCampaign(app)
        XCTAssertEqual(app.buttons["launchRun"].label, "В бой со стартовой сборкой")
    }

    func testFramePracticeReturnsToSelectedFrameAndCanOpenCore() {
        let app = isolatedApp()
        app.launch()
        let gallery = app.buttons["openHangarReadyBuilds"]
        XCTAssertTrue(gallery.waitForExistence(timeout: 10))
        for _ in 0..<2 where !gallery.isHittable { app.scrollViews.firstMatch.swipeUp() }
        gallery.tap()
        let frames = app.segmentedControls["workshopSeries"].buttons["Корпуса"]
        XCTAssertTrue(frames.waitForExistence(timeout: 5))
        frames.tap()
        let frame = app.buttons["readyBuild-frame-D"]
        XCTAssertTrue(frame.waitForExistence(timeout: 5))
        frame.tap()
        XCTAssertTrue(frame.isSelected)
        XCTAssertFalse(app.switches["bastionSnakeVariant"].exists)
        let rack = app.switches["fullFrameRack"]
        XCTAssertTrue(rack.waitForExistence(timeout: 3))
        XCTAssertEqual(rack.value as? String, "0")
        rack.tap()
        XCTAssertEqual(rack.value as? String, "1")
        XCTAssertTrue(frame.isSelected)
        app.buttons["rotateReadyBuild"].tap()
        app.buttons["igniteReadyFrame"].tap()
        app.buttons["launchWorkshopReadyBuild"].tap()
        let pause = app.buttons["pauseRun"]
        XCTAssertTrue(pause.waitForExistence(timeout: 8))
        pause.tap()
        let back = app.buttons["returnReadyBuilds"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(frame.waitForExistence(timeout: 5))
        XCTAssertTrue(frame.isSelected)
        XCTAssertEqual(rack.value as? String, "1")
        app.buttons["editWorkshopReadyBuild"].tap()
        XCTAssertTrue(app.buttons["openWorkshopReadyBuilds"].waitForExistence(timeout: 6))
    }

    func testBastionCanTryDonorWeaponWithoutChangingTheOtherMounts() {
        let app = isolatedApp()
        app.launch()

        openReadyBuild("tank", in: app)
        let donorMenu = app.buttons["weapon-ready-parts"]
        XCTAssertTrue(donorMenu.waitForExistence(timeout: 5))
        donorMenu.tap()
        app.buttons["weapon-ready-part-fire"].tap()

        let practice = app.buttons["launchPractice"]
        XCTAssertEqual(practice.label, "Испытать примерку")
        let install = app.buttons["installWeapon"]
        for _ in 0..<2 where !install.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(install.isHittable)
        install.tap()
        XCTAssertEqual(practice.label, "Испытать сборку")

        app.buttons["showMounts"].tap()
        let otherArm = app.buttons["slot-armR"]
        XCTAssertTrue(otherArm.waitForExistence(timeout: 5))
        XCTAssertTrue(otherArm.label.contains("Миниган"))
        practice.tap()
        XCTAssertTrue(app.buttons["pauseRun"].waitForExistence(timeout: 5))
    }

    func testRocketCanTrySnakeLocomotionWithoutInstallingIt() {
        let app = isolatedApp()
        app.launch()

        openReadyBuild("rocket", in: app)
        let donorMenu = app.buttons["chassis-ready-parts"]
        XCTAssertTrue(donorMenu.waitForExistence(timeout: 5))
        donorMenu.tap()
        app.buttons["chassis-ready-part-snake"].tap()

        XCTAssertTrue(app.buttons["installChassisPart"].exists)
        let practice = app.buttons["launchPractice"]
        XCTAssertEqual(practice.label, "Испытать примерку")
        practice.tap()
        XCTAssertTrue(app.buttons["pauseRun"].waitForExistence(timeout: 5))
    }

    func testRocketCanFitACompleteCoreAndArmsWithoutLosingShoulderWeapons() {
        let app = isolatedApp()
        app.launch()
        openReadyBuild("rocket", in: app)
        let inspector = app.scrollViews.firstMatch
        let back = app.buttons["showChassisParts"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        let core = app.buttons["model-chassis-slot-core"]
        XCTAssertTrue(core.waitForExistence(timeout: 5))
        core.tap()
        let turbine = app.buttons["workshopModuleDemo"]
        XCTAssertTrue(turbine.waitForExistence(timeout: 5))
        XCTAssertEqual(turbine.label,"Запустить реактор")
        turbine.tap()
        XCTAssertTrue(app.descendants(matching: .any)["reactorRank"].waitForExistence(timeout: 5))

        let donors = app.buttons["chassis-ready-parts"]
        XCTAssertTrue(donors.waitForExistence(timeout: 5))
        for _ in 0..<2 where !donors.isHittable { inspector.swipeUp() }
        donors.tap()
        app.buttons["chassis-ready-part-pulse"].tap()
        let status = app.staticTexts["workshopFittingStatus"]
        let practice = app.buttons["launchPractice"]
        XCTAssertEqual(status.label, "Примерка")
        XCTAssertEqual(practice.label, "Испытать примерку")
        let fitted = app.descendants(matching: .any)["mountedChassisPart"]
        let isLive = NSPredicate(format: "value == %@", "Объёмная модель")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: isLive, object: fitted)], timeout: 5), .completed)

        let closeUp = app.buttons["toggleChassisMountView"]
        XCTAssertTrue(closeUp.waitForExistence(timeout: 5))
        closeUp.tap()
        XCTAssertTrue(app.descendants(matching: .any)["isolatedChassisPart"].waitForExistence(timeout: 5))
        closeUp.tap()
        XCTAssertTrue(fitted.waitForExistence(timeout: 5))
        let install = app.buttons["installChassisPart"]
        for _ in 0..<2 where !install.isHittable { inspector.swipeUp() }
        XCTAssertTrue(install.isHittable)
        install.tap()
        XCTAssertEqual(status.label, "Установлено")

        for _ in 0..<2 where !back.isHittable { inspector.swipeDown() }
        back.tap()
        let arms = app.buttons["model-chassis-slot-arms"]
        XCTAssertTrue(arms.waitForExistence(timeout: 5))
        arms.tap()
        for _ in 0..<2 where !donors.isHittable { inspector.swipeUp() }
        donors.tap()
        app.buttons["chassis-ready-part-tank"].tap()
        XCTAssertEqual(status.label, "Примерка")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: isLive, object: fitted)], timeout: 5), .completed)
        let armDemo = app.buttons["workshopModuleDemo"]
        XCTAssertTrue(armDemo.waitForExistence(timeout: 5))
        armDemo.tap()
        recordScreen(app, "Arms-heavy-mounted")
        closeUp.tap()
        let arm = app.descendants(matching: .any)["isolatedChassisPart"]
        XCTAssertTrue(arm.waitForExistence(timeout: 5))
        let armName = arm.label
        XCTAssertTrue(armDemo.isHittable)
        armDemo.tap()
        recordScreen(app, "Arms-heavy-isolated")
        let rotateArm = app.buttons["rotateChassisPreview"]
        XCTAssertTrue(rotateArm.waitForExistence(timeout: 5))
        rotateArm.tap()
        XCTAssertTrue(arm.waitForExistence(timeout: 5))
        XCTAssertEqual(arm.label, armName)
        recordScreen(app, "Arms-heavy-reverse")
        closeUp.tap()
        XCTAssertTrue(fitted.waitForExistence(timeout: 5))
        XCTAssertEqual(status.label, "Примерка")
        for _ in 0..<2 where !install.isHittable { inspector.swipeUp() }
        install.tap()
        XCTAssertEqual(status.label, "Установлено")

        app.segmentedControls["workshopMode"].buttons["Орудия"].tap()
        let rack = app.buttons["slot-shR"]
        let drones = app.buttons["slot-shL"]
        XCTAssertTrue(rack.waitForExistence(timeout: 5))
        XCTAssertTrue(drones.exists)
        XCTAssertTrue(rack.label.localizedCaseInsensitiveContains("ракет"))
        XCTAssertTrue(drones.label.localizedCaseInsensitiveContains("дрон"))
        XCTAssertEqual(practice.label, "Испытать сборку")
        practice.tap()
        XCTAssertTrue(app.buttons["pauseRun"].waitForExistence(timeout: 5))
    }

    private func openReadyBuild(_ id: String, in app: XCUIApplication) {
        let gallery = app.buttons["openHangarReadyBuilds"]
        XCTAssertTrue(gallery.waitForExistence(timeout: 10))
        for _ in 0..<2 where !gallery.isHittable { app.scrollViews.firstMatch.swipeUp() }
        gallery.tap()
        let preset = app.buttons["readyBuild-\(id)"]
        XCTAssertTrue(preset.waitForExistence(timeout: 5))
        preset.tap()
        app.buttons["editWorkshopReadyBuild"].tap()

        let confirmation = app.buttons["Открыть сборку"]
        if confirmation.waitForExistence(timeout: 1) { confirmation.tap() }
    }

    func testMapSelectionAndNativeRunLifecycle() {
        let app = isolatedApp()
        app.launch()

        chooseCampaign(app)
        let launch = app.buttons["launchRun"]
        XCTAssertTrue(launch.waitForExistence(timeout: 10))
        let maps = app.buttons["pickMap"]
        XCTAssertTrue(maps.isHittable)
        maps.tap()
        let rust = app.buttons["map-rust"]
        XCTAssertTrue(rust.waitForExistence(timeout: 5))
        XCTAssertTrue(rust.isHittable)
        XCTAssertTrue(app.descendants(matching: .any)["map-cryo"].exists)
        rust.tap()
        XCTAssertTrue(launch.waitForExistence(timeout: 5))
        launch.tap()

        let pause = app.buttons["pauseRun"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        pause.tap()
        let resume = app.buttons["resumeRun"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        resume.tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        pause.tap()

        app.buttons["quitRun"].tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Остаться"].tap()
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        app.buttons["quitRun"].tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Закончить"].tap()
        XCTAssertTrue(app.staticTexts["runResultTitle"].waitForExistence(timeout: 5))
        app.buttons["returnHangar"].tap()
        XCTAssertTrue(launch.waitForExistence(timeout: 5))
    }

    func testRunBlueprintPreservesElapsedTimeAndPauseOrigin() {
        let app = isolatedApp()
        app.launch()
        let launch = app.buttons["launchQuickSortie"]
        XCTAssertTrue(launch.waitForExistence(timeout: 10))
        for _ in 0..<2 where !launch.isHittable { app.scrollViews.firstMatch.swipeUp() }
        launch.tap()

        let robot = app.buttons["runRobotCard"]
        XCTAssertTrue(robot.waitForExistence(timeout: 8))
        robot.tap()
        let elapsed = app.descendants(matching: .any)["runBlueprintElapsed"]
        XCTAssertTrue(elapsed.waitForExistence(timeout: 5))
        let frozen = elapsed.label
        app.buttons["runBlueprintRotateRight"].tap()
        app.buttons["runBlueprintRotateLeft"].tap()
        app.buttons["runBlueprintMap"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["runBlueprintNextStep"].waitForExistence(timeout: 4))
        app.buttons["runBlueprintAssembly"].tap()
        XCTAssertTrue(elapsed.waitForExistence(timeout: 4))
        XCTAssertEqual(elapsed.label, frozen)
        app.buttons["closeRunBlueprint"].tap()
        XCTAssertTrue(robot.waitForExistence(timeout: 4))

        app.buttons["pauseRun"].tap()
        let inspectPaused = app.buttons["pauseRobotCard"]
        XCTAssertTrue(inspectPaused.waitForExistence(timeout: 5))
        inspectPaused.tap()
        XCTAssertTrue(elapsed.waitForExistence(timeout: 5))
        app.buttons["closeRunBlueprint"].tap()
        let resume = app.buttons["resumeRun"]
        XCTAssertTrue(resume.waitForExistence(timeout: 4))
        resume.tap()
        XCTAssertTrue(robot.waitForExistence(timeout: 4))
    }

    /// Play the actual first upgrade. No test-only inventory or direct simulation commands.
    func testQuickSortieCanInspectCancelAndInstallASecondWeapon() {
        let app = isolatedApp()
        app.launch()
        let launch = app.buttons["launchQuickSortie"]
        XCTAssertTrue(launch.waitForExistence(timeout: 10))
        for _ in 0..<2 where !launch.isHittable { app.scrollViews.firstMatch.swipeUp() }
        launch.tap()

        // Idle play reaches the first regular choice at 22 s of simulation time.
        let open = app.buttons["openWeaponCopy"]
        XCTAssertTrue(open.waitForExistence(timeout: 65))
        let offered = open.value as? String ?? ""
        XCTAssertTrue(offered.contains("×2"), offered)
        XCTAssertTrue(offered.localizedCaseInsensitiveContains("левая рука"), offered)
        XCTAssertGreaterThanOrEqual(open.frame.height, 44)
        recordScreen(app, "run-first-pair-fitting-ru")
        let left = app.buttons["copy-blaster-armL"]
        for install in [false, true] {
            XCTAssertTrue(open.waitForExistence(timeout: 5))
            for _ in 0..<3 where !open.isHittable { app.swipeUp() }
            open.tap()
            XCTAssertTrue(left.waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["copy-blaster-shL"].exists)
            XCTAssertTrue(app.buttons["copy-blaster-shR"].exists)
            XCTAssertFalse(app.buttons["copy-blaster-armR"].exists)
            if install {
                for _ in 0..<2 where !left.isHittable { app.swipeUp() }
                left.tap()
            } else {
                recordScreen(app, "run-choose-second-blaster-ru")
                let cancel = app.buttons["cancelWeaponCopy"]
                for _ in 0..<2 where !cancel.isHittable { app.swipeDown() }
                cancel.tap()
            }
        }

        // The equipment dock comes back after the mechanical fitting finishes.
        let robot = app.buttons["runRobotCard"]
        XCTAssertTrue(robot.waitForExistence(timeout: 10))
        XCTAssertFalse(open.exists)
        recordScreen(app, "run-paired-equipped-hud-ru")
        robot.tap()
        let right = app.buttons["runBlueprintSlot-armR"]
        XCTAssertTrue(right.waitForExistence(timeout: 5))
        for slot in ["armL", "armR"] {
            let item = app.buttons["runBlueprintSlot-\(slot)"]
            XCTAssertTrue(item.label.localizedCaseInsensitiveContains("бластер"), item.label)
        }
        recordScreen(app, "run-paired-blasters-ru")
        app.buttons["closeRunBlueprint"].tap()
        XCTAssertTrue(robot.waitForExistence(timeout: 5))
    }

    private func checkCombatTargets(_ app: XCUIApplication) {
        let bounds = app.frame.insetBy(dx: -1, dy: -1)
        var controls = [CGRect]()
        for name in ["runRobotCard", "dashRun", "overdriveRun", "pauseRun"] {
            let item = app.buttons[name]
            XCTAssertTrue(item.waitForExistence(timeout: 5), name)
            let rect = item.frame
            XCTAssertGreaterThanOrEqual(rect.width, 44, name)
            XCTAssertGreaterThanOrEqual(rect.height, 44, name)
            XCTAssertTrue(bounds.contains(rect), "\(name) \(rect) outside \(bounds)")
            XCTAssertFalse(controls.contains(where: { $0.intersects(rect) }), "Overlapping \(name)")
            controls.append(rect)
        }
    }

    func testLargeTextAndReducedMotionKeepCombatTargetsSeparate() {
        let app = isolatedApp()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        app.launch()
        let settings = app.buttons["openSettings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let picker = app.descendants(matching: .any)["gameMotion"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        for _ in 0..<4 where !picker.isHittable { app.swipeUp() }
        picker.tap()
        let reduced = app.buttons["Меньше"]
        XCTAssertTrue(reduced.waitForExistence(timeout: 5))
        reduced.tap()
        XCTAssertEqual(picker.value as? String, "Меньше")
        app.buttons["Закрыть"].tap()
        let launch = app.buttons["launchQuickSortie"]
        XCTAssertTrue(launch.waitForExistence(timeout: 5))
        for _ in 0..<6 where !launch.isHittable { app.swipeUp() }
        XCTAssertTrue(launch.isHittable)
        launch.tap()
        checkCombatTargets(app)
        recordScreen(app, "quick-sortie-accessibility-reduced")
        app.buttons["runRobotCard"].tap()
        XCTAssertTrue(app.buttons["closeRunBlueprint"].waitForExistence(timeout: 5))
        recordScreen(app, "blueprint-accessibility-reduced")
    }

    func testQuickSortieCountdownAndCampaignAreSeparate() {
        let app = isolatedApp()
        app.launch()

        let quickStart = app.buttons["launchQuickSortie"]
        XCTAssertTrue(quickStart.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["launchRun"].exists)
        app.buttons["sortieDetails"].tap()
        XCTAssertTrue(app.staticTexts["quickSortieTargets"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["quickSortieTargets"].label, "Ржавые пустоши · Молот → Прожигатель → Ржавый улей")
        XCTAssertTrue(app.staticTexts["quickSortieRewards"].label.contains("без зачёта кампании"))
        app.buttons["Закрыть"].tap()
        XCTAssertTrue(quickStart.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["campaignMode"].label, "Кампания")
        for _ in 0..<2 where !quickStart.isHittable { app.scrollViews.firstMatch.swipeUp() }
        quickStart.tap()

        let timer = app.descendants(matching: .any)["quickSortieTimer"]
        XCTAssertTrue(timer.waitForExistence(timeout: 5))
        checkCombatTargets(app)
        recordScreen(app, "quick-sortie-ru")
        let returnToHangar = endCurrentRun(app)
        XCTAssertTrue(app.buttons["resultShareRunBuild"].exists)
        returnToHangar.tap()

        chooseCampaign(app)
        let campaign = app.buttons["launchRun"]
        XCTAssertTrue(campaign.waitForExistence(timeout: 5))
        for _ in 0..<2 where !campaign.isHittable { app.scrollViews.firstMatch.swipeUp() }
        campaign.tap()
        XCTAssertTrue(app.buttons["pauseRun"].waitForExistence(timeout: 5))
        XCTAssertFalse(timer.exists)
    }

    func testReturningFromBackgroundKeepsTheRunPausedAndRetryStartsFresh() {
        let app = isolatedApp()
        app.launch()

        chooseCampaign(app)
        let launch = app.buttons["launchRun"]
        XCTAssertTrue(launch.waitForExistence(timeout: 10))
        launch.tap()

        let pause = app.buttons["pauseRun"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        XCUIDevice.shared.press(.home)
        app.activate()

        let resume = app.buttons["resumeRun"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        resume.tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        pause.tap()
        app.buttons["quitRun"].tap()

        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Закончить"].tap()
        let retry = app.buttons["retryRun"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        retry.tap()

        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["dashRun"].isEnabled)
        XCTAssertFalse(app.staticTexts["runResultTitle"].exists)
        XCTAssertFalse(resume.exists)
    }

    func testQuickSortieRestoresClockAfterProcessTermination() throws {
        let app = isolatedApp()
        app.launch()

        let start = app.buttons["launchQuickSortie"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        for _ in 0..<2 where !start.isHittable { app.scrollViews.firstMatch.swipeUp() }
        start.tap()

        let timer = app.descendants(matching: .any)["quickSortieTimer"]
        XCTAssertTrue(timer.waitForExistence(timeout: 5))
        let clockMoved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard timer.exists, let remaining = self.quickSortieSeconds(from: timer.label) else { return false }
            return remaining <= 416
        }, object: nil)
        wait(for: [clockMoved], timeout: 15)
        let savedSeconds = try XCTUnwrap(quickSortieSeconds(from: timer.label))
        let pause = app.buttons["pauseRun"]
        pause.tap()
        let resume = app.buttons["resumeRun"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))

        app.terminate()
        app.launch()
        let saved = app.buttons["resumeSavedRun"]
        XCTAssertTrue(saved.waitForExistence(timeout: 10))
        for _ in 0..<2 where !saved.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertFalse(start.exists)
        app.buttons["chooseNewRun"].tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        app.buttons["backToSavedRun"].tap()
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        saved.tap()
        XCTAssertTrue(resume.waitForExistence(timeout: 20))
        resume.tap()
        XCTAssertTrue(timer.waitForExistence(timeout: 5))
        let resumedSeconds = try XCTUnwrap(quickSortieSeconds(from: timer.label))
        XCTAssertLessThanOrEqual(resumedSeconds, savedSeconds)
        XCTAssertGreaterThanOrEqual(resumedSeconds, savedSeconds - 8)

        endCurrentRun(app).tap()
        app.terminate()
        app.launch()
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        XCTAssertFalse(saved.exists)
    }

    private func quickSortieSeconds(from label: String) -> Int? {
        for piece in label.split(whereSeparator: { !$0.isNumber && $0 != ":" }) {
            let fields = piece.split(separator: ":")
            if fields.count == 2, let minutes = Int(fields[0]), let seconds = Int(fields[1]) {
                return minutes * 60 + seconds
            }
        }
        return nil
    }

    func testWholeRobotGoalCanBePreviewedAndRestoredInQuickSortie() {
        let app = isolatedApp()
        app.launch()
        buildGoalFromHangar(app).tap()
        let wholeRobot = app.segmentedControls["goalType"].buttons["Весь робот"]
        XCTAssertTrue(wholeRobot.waitForExistence(timeout: 5))
        wholeRobot.tap()
        let turn = app.buttons["goalPreviewRotate"]
        XCTAssertTrue(turn.waitForExistence(timeout: 5))
        if !turn.isHittable { app.swipeUp() }
        turn.tap()
        app.buttons["goalPreviewReverse"].tap()
        let select = app.buttons["buildGoal-family:fort"]
        XCTAssertTrue(select.waitForExistence(timeout: 5))
        if !select.isHittable { app.swipeUp() }
        select.tap()
        XCTAssertTrue(app.buttons["openBuildGoal"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertEqual(buildGoalFromHangar(app).value as? String, "Подвижный форт")
        let launch = app.buttons["launchQuickSortie"]
        for _ in 0..<3 where !launch.isHittable { app.swipeDown() }
        launch.tap()
        let pause = app.buttons["pauseRun"]
        XCTAssertTrue(pause.waitForExistence(timeout: 8))
        pause.tap()
        let goal = app.buttons["pauseBuildGoal"]
        XCTAssertTrue(goal.waitForExistence(timeout: 5))
        XCTAssertEqual(goal.value as? String, "Подвижный форт")
    }

    func testBuildGoalSurvivesRelaunchAndPauseChangeCarriesIntoRetry() {
        let app = isolatedApp()
        app.launch()

        let entry = buildGoalFromHangar(app)
        entry.tap()
        let bastion = app.buttons["buildGoal-part:core:A"]
        XCTAssertTrue(bastion.waitForExistence(timeout: 5))
        if !bastion.isHittable { app.scrollViews.firstMatch.swipeUp() }
        bastion.tap()

        app.terminate()
        app.launch()
        XCTAssertEqual(buildGoalFromHangar(app).value as? String, "Бастион")
        chooseCampaign(app)
        app.buttons["launchRun"].tap()

        let pause = app.buttons["pauseRun"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        pause.tap()
        let pausedGoal = app.buttons["pauseBuildGoal"]
        XCTAssertTrue(pausedGoal.waitForExistence(timeout: 5))
        XCTAssertEqual(pausedGoal.value as? String, "Бастион")
        pausedGoal.tap()
        let phoenix = app.buttons["buildGoal-part:core:B"]
        XCTAssertTrue(phoenix.waitForExistence(timeout: 5))
        if !phoenix.isHittable { app.scrollViews.firstMatch.swipeUp() }
        phoenix.tap()

        app.buttons["quitRun"].tap()
        let confirm = app.alerts.firstMatch.buttons["Закончить"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        let retry = app.buttons["retryRun"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        retry.tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        pause.tap()
        XCTAssertTrue(pausedGoal.waitForExistence(timeout: 5))
        XCTAssertEqual(pausedGoal.value as? String, "Феникс")

        pausedGoal.tap()
        let clear = app.buttons["buildGoal-none"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        clear.tap()
        XCTAssertTrue(pausedGoal.waitForExistence(timeout: 5))
        XCTAssertEqual(pausedGoal.value as? String, "Без цели")
    }

    private func buildGoalFromHangar(_ app: XCUIApplication) -> XCUIElement {
        let entry = app.buttons["openBuildGoal"]
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        for _ in 0..<3 where !entry.isHittable { app.scrollViews.firstMatch.swipeUp() }
        return entry
    }

    func testPracticeFromCollectionReturnsToTheSameWeapon() {
        let app = isolatedApp()
        app.launch()

        let collection = app.buttons["home-collection"]
        XCTAssertTrue(collection.waitForExistence(timeout: 10))
        collection.tap()

        let blaster = app.buttons["arsenal-blaster"]
        XCTAssertTrue(blaster.waitForExistence(timeout: 5))
        blaster.tap()

        let practice = app.buttons["tryCatalogWeapon"]
        XCTAssertTrue(practice.waitForExistence(timeout: 5))
        practice.tap()

        let pause = app.buttons["pauseRun"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        pause.tap()
        app.buttons["quitRun"].tap()

        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Закончить"].tap()
        let returnButton = app.buttons["returnHangar"]
        XCTAssertTrue(returnButton.waitForExistence(timeout: 5))
        returnButton.tap()

        XCTAssertTrue(practice.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Импульсный бластер"].exists)
    }

    func testChassisFittingCommitsToWorkshopDraft() {
        let app = isolatedApp()
        app.launch()

        let workshop = app.buttons["home-workshop"]
        XCTAssertTrue(workshop.waitForExistence(timeout: 10))
        workshop.tap()

        let mode = app.segmentedControls["workshopMode"]
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        mode.buttons["Корпус"].tap()

        let fittingStatus = app.staticTexts["workshopFittingStatus"]
        XCTAssertTrue(fittingStatus.waitForExistence(timeout: 5))
        XCTAssertEqual(fittingStatus.label, "Установлено")
        let legs = app.buttons["model-chassis-slot-legs"]
        XCTAssertTrue(legs.waitForExistence(timeout: 5))
        legs.tap()

        let rankFive = app.buttons["chassis-rank-5"]
        XCTAssertTrue(rankFive.waitForExistence(timeout: 5))
        let expectedRank = rankFive.isSelected ? 4 : 5
        app.buttons["chassis-rank-\(expectedRank)"].tap()

        let install = app.buttons["installChassisPart"]
        XCTAssertTrue(install.waitForExistence(timeout: 5))
        XCTAssertEqual(fittingStatus.label, "Примерка")
        XCTAssertEqual(app.buttons["launchPractice"].label, "Испытать примерку")
        XCTAssertTrue(app.staticTexts["workshopSaveScope"].exists)
        install.tap()
        XCTAssertEqual(fittingStatus.label, "Установлено")
        XCTAssertEqual(app.buttons["launchPractice"].label, "Испытать сборку")
        XCTAssertFalse(app.staticTexts["workshopSaveScope"].exists)

        mode.buttons["Орудия"].tap()
        mode.buttons["Корпус"].tap()
        XCTAssertTrue(app.buttons["chassis-rank-\(expectedRank)"].isSelected)
        XCTAssertFalse(install.exists)
    }

    func testWorkshopTrialReturnsAnOutcomeToItsComparison() {
        let app = isolatedApp()
        app.launch()

        let workshop = app.buttons["home-workshop"]
        XCTAssertTrue(workshop.waitForExistence(timeout: 10))
        workshop.tap()
        app.buttons["openWorkshopLibrary"].tap()
        app.buttons["openWorkshopComparison"].tap()

        let seed = app.staticTexts["comparisonSeed"]
        XCTAssertTrue(seed.waitForExistence(timeout: 5))
        let originalSeed = seed.label
        app.buttons["captureComparison-A"].tap()
        let run = app.buttons["runComparison-A"]
        XCTAssertTrue(run.isEnabled)
        run.tap()

        let pause = app.buttons["pauseRun"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        pause.tap()
        app.buttons["quitRun"].tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Закончить"].tap()
        let returnButton = app.buttons["returnHangar"]
        XCTAssertTrue(returnButton.waitForExistence(timeout: 5))
        returnButton.tap()

        XCTAssertTrue(seed.waitForExistence(timeout: 5))
        XCTAssertEqual(seed.label, originalSeed)
        XCTAssertEqual(run.label, "Повторить A")
        let outcomes = app.descendants(matching: .any)["comparisonResults"]
        if !outcomes.exists { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(outcomes.exists)
    }

    func testFriendChallengeImportsOneChangeAndReturnsToItsPreview() throws {
        let app = isolatedApp()
        app.launch()

        let workshop = app.buttons["home-workshop"]
        XCTAssertTrue(workshop.waitForExistence(timeout: 10))
        workshop.tap()
        app.buttons["openWorkshopLibrary"].tap()
        app.buttons["exchangeWorkshopBuilds"].tap()
        app.buttons["importWorkshopBuild"].tap()

        let fit = #"{"base":"iskra","parts":{},"slots":{"armL":{"id":"blaster","level":1,"stage":1}}}"#
        let envelope = try JSONSerialization.data(withJSONObject: [
            "version": 1, "hundredths": 1925, "name": "Сборка друга", "fit": fit
        ])
        let code = "challenge=" + envelope.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let input = app.textViews["workshopBlueprintCode"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText(code)
        app.buttons["openImportedWorkshopBuild"].tap()
        XCTAssertTrue(app.staticTexts["friendChallengeTarget"].waitForExistence(timeout: 5))

        let replacement = app.buttons["chooseFriendChallengeReplacement"]
        if !replacement.isHittable { app.scrollViews.firstMatch.swipeUp() }
        replacement.tap()
        app.buttons["friendReplacementSlot-armL"].tap()
        app.buttons["friendWeapon-armL-0"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["friendChallengeReplacement"].firstMatch.exists)
        app.buttons["startFriendChallenge"].tap()

        let pause = app.buttons["pauseRun"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        pause.tap()
        app.buttons["quitRun"].tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Закончить"].tap()

        let outcome = app.descendants(matching: .any)["friendChallengeResult"].firstMatch
        XCTAssertTrue(outcome.waitForExistence(timeout: 5))
        app.buttons["returnHangar"].tap()
        XCTAssertTrue(app.buttons["startFriendChallenge"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["friendChallengeReplacement"].firstMatch.exists)
    }

    func testHelmetCanRunInCloseUpAndOnTheSameRobot() {
        let app = isolatedApp()
        app.launch()
        openReadyBuild("rocket", in: app)
        let back = app.buttons["showChassisParts"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        let head = app.buttons["model-chassis-slot-head"]
        XCTAssertTrue(head.waitForExistence(timeout: 5))
        head.tap()

        let toggle = app.buttons["toggleChassisMountView"]
        let closeUp = app.descendants(matching: .any)["isolatedChassisPart"]
        let activate = app.buttons["workshopModuleDemo"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertTrue(activate.waitForExistence(timeout: 5))
        XCTAssertFalse(closeUp.exists)
        activate.tap()
        toggle.tap()
        XCTAssertTrue(closeUp.waitForExistence(timeout: 5))
        let helmet = closeUp.label
        XCTAssertTrue(helmet.contains("Красный визор"))
        activate.tap()
        app.buttons["rotateChassisPreview"].tap()
        XCTAssertTrue(closeUp.waitForExistence(timeout: 5))
        XCTAssertEqual(closeUp.label, helmet)
        toggle.tap()
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: closeUp)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 5), .completed)
        XCTAssertTrue(activate.isHittable)
        XCTAssertFalse(app.buttons["installChassisPart"].exists)
    }

    func testModulePracticeReturnsToTheUninstalledChassisPreview() {
        let app = isolatedApp()
        app.launch()
        let workshop = app.buttons["home-workshop"]
        XCTAssertTrue(workshop.waitForExistence(timeout: 10))
        workshop.tap()
        let mode = app.segmentedControls["workshopMode"]
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        mode.buttons["Корпус"].tap()

        let head = app.buttons["model-chassis-slot-head"]
        XCTAssertTrue(head.waitForExistence(timeout: 5))
        head.tap()
        let rankFive = app.buttons["chassis-rank-5"]
        XCTAssertTrue(rankFive.waitForExistence(timeout: 5))
        let preview = rankFive.isSelected ? app.buttons["chassis-rank-4"] : rankFive
        preview.tap()
        let install = app.buttons["installChassisPart"]
        XCTAssertTrue(install.waitForExistence(timeout: 5))

        let trial = app.buttons["launchChassisModulePractice"]
        XCTAssertTrue(trial.waitForExistence(timeout: 5))
        if !trial.isHittable { app.scrollViews.firstMatch.swipeDown() }
        trial.tap()
        let activeModule = app.staticTexts["activePracticeModule"]
        XCTAssertTrue(activeModule.waitForExistence(timeout: 5))
        let activeModuleTitle = activeModule.label
        XCTAssertFalse(activeModuleTitle.isEmpty)

        let pause = app.buttons["pauseRun"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        pause.tap()
        XCTAssertFalse(app.buttons["pauseBuildGoal"].exists)
        app.buttons["modulePracticeResults"].tap()
        let resultModule = app.descendants(matching: .any)["resultPracticeModule"]
        XCTAssertTrue(resultModule.waitForExistence(timeout: 5))
        XCTAssertTrue(resultModule.label.contains(activeModuleTitle))
        let retry = app.buttons["retryRun"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        retry.tap()

        XCTAssertTrue(activeModule.waitForExistence(timeout: 5))
        XCTAssertEqual(activeModule.label, activeModuleTitle)
        pause.tap()
        let returnButton = app.buttons["returnToPracticeModule"]
        XCTAssertTrue(returnButton.waitForExistence(timeout: 5))
        returnButton.tap()

        XCTAssertTrue(trial.waitForExistence(timeout: 5))
        XCTAssertTrue(install.exists)
        XCTAssertTrue(preview.isSelected)
    }

    func testAbilityTrialFromTheIndexCanReplayAndReturnsToQuickTrials() {
        let app = isolatedApp()
        app.launch()

        let abilityIndex = app.buttons["openAbilityIndex"]
        XCTAssertTrue(abilityIndex.waitForExistence(timeout: 10))
        abilityIndex.tap()
        let quickTrials = app.buttons["abilityIndexQuickTrials"]
        XCTAssertTrue(quickTrials.waitForExistence(timeout: 5))
        quickTrials.tap()

        let stunTrial = app.buttons["launchAbilityTrial-stun"]
        XCTAssertTrue(stunTrial.waitForExistence(timeout: 5))
        for _ in 0..<6 where !stunTrial.isHittable { app.scrollViews.firstMatch.swipeUp() }
        stunTrial.tap()

        let pause = app.buttons["pauseRun"]
        let outcome = app.descendants(matching: .any)["abilityTrialResult"]
        for attempt in 0..<2 {
            XCTAssertTrue(pause.waitForExistence(timeout: 5))
            pause.tap()
            XCTAssertFalse(app.buttons["pauseBuildGoal"].exists)
            app.buttons["quitRun"].tap()
            let confirm = app.alerts.firstMatch.buttons["Закончить"]
            XCTAssertTrue(confirm.waitForExistence(timeout: 5))
            confirm.tap()
            XCTAssertTrue(outcome.waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["Оглушение"].exists)
            if attempt == 0 { app.buttons["retryRun"].tap() }
        }

        app.buttons["returnHangar"].tap()
        XCTAssertTrue(stunTrial.waitForExistence(timeout: 5))
    }

    func testWorkshopCopyKeepsOriginalAndCanBeCancelledBeforeFitting() {
        let app = isolatedApp()
        app.launch()
        let editor = app.buttons["home-workshop"]
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.tap()
        let initial = app.buttons["slot-armR"]
        XCTAssertTrue(initial.waitForExistence(timeout: 5))
        let original = initial.label
        XCTAssertTrue(original.localizedCaseInsensitiveContains("бластер"))
        for commit in [false, true] {
            initial.tap()
            let copy = app.buttons["workshopCopyWeapon"]
            XCTAssertTrue(copy.waitForExistence(timeout: 5))
            copy.tap()
            let target = app.buttons["workshopCopyTo-armL"]
            XCTAssertTrue(target.waitForExistence(timeout: 5))
            target.tap()
            let install = app.buttons["installWeapon"]
            XCTAssertTrue(install.waitForExistence(timeout: 5))
            XCTAssertEqual(install.label, "Установить копию")
            XCTAssertEqual(app.buttons["launchPractice"].label, "Испытать примерку")
            if commit {
                for _ in 0..<3 where !install.isHittable { app.scrollViews.firstMatch.swipeUp() }
                install.tap()
                XCTAssertEqual(app.buttons["launchPractice"].label, "Испытать сборку")
            }
            let back = app.buttons["showMounts"]
            for _ in 0..<3 where !back.isHittable { app.scrollViews.firstMatch.swipeDown() }
            back.tap()
            XCTAssertTrue(initial.waitForExistence(timeout: 5))
            XCTAssertEqual(initial.label, original)
            XCTAssertTrue(app.buttons["slot-armL"].label.localizedCaseInsensitiveContains(commit ? "бластер" : "Свободно"))
        }
        recordScreen(app, "workshop-twin-wrists")
    }

    func testPairedTrialCanOpenAllFourWeaponsForEditing() {
        let app = isolatedApp()
        app.launch()
        let editor = app.buttons["home-workshop"]
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.tap()
        app.buttons["openAbilityTrials"].tap()
        let four = app.buttons["launchAbilityTrial-cyclone"]
        XCTAssertTrue(four.waitForExistence(timeout: 5))
        four.tap()
        let pause = app.buttons["pauseRun"]
        XCTAssertTrue(pause.waitForExistence(timeout: 8))
        pause.tap()
        let quit = app.buttons["quitRun"]
        for _ in 0..<3 where !quit.isHittable { app.scrollViews.firstMatch.swipeUp() }
        quit.tap()
        let finish = app.alerts.firstMatch.buttons["Закончить"]
        XCTAssertTrue(finish.waitForExistence(timeout: 4))
        finish.tap()
        let edit = app.buttons["editTrialBuild"]
        XCTAssertTrue(edit.waitForExistence(timeout: 6))
        for _ in 0..<3 where !edit.isHittable { app.scrollViews.firstMatch.swipeUp() }
        edit.tap()
        let back = app.buttons["showMounts"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        for key in ["armL", "armR", "shL", "shR"] {
            let mount = app.buttons["slot-\(key)"]
            XCTAssertTrue(mount.waitForExistence(timeout: 5))
            XCTAssertTrue(mount.label.contains("Ураган"))
        }
        XCTAssertTrue(app.buttons["saveBlueprint"].isEnabled)
        recordScreen(app, "workshop-four-miniguns")
    }

    func testPairedLoadoutsCanBePlayedWithoutChangingWorkshop() {
        let app = isolatedApp()
        app.launch()
        let workshop = app.buttons["home-workshop"]
        XCTAssertTrue(workshop.waitForExistence(timeout: 10))
        workshop.tap()
        let trials = app.buttons["openAbilityTrials"]
        XCTAssertTrue(trials.waitForExistence(timeout: 5))
        trials.tap()
        let scenarios = [("pairedFlame", "Двойное пламя"), ("cyclone", "Четыре минигана"),
                         ("fireworks", "Фейерверк"), ("boomerang", "Электрический шторм"), ("prism", "Два бластера")]
        for (scenario, title) in scenarios {
            let card = app.buttons["launchAbilityTrial-\(scenario)"]
            XCTAssertTrue(card.waitForExistence(timeout: 5))
            XCTAssertTrue(card.label.contains(title))
            for _ in 0..<5 where !card.isHittable { app.scrollViews.firstMatch.swipeUp() }
            XCTAssertTrue(card.isHittable)
            recordScreen(app, "trial-card-\(scenario)")
            card.tap()
            let pause = app.buttons["pauseRun"]
            XCTAssertTrue(pause.waitForExistence(timeout: 8))
            recordScreen(app, "trial-\(scenario)")
            pause.tap()
            let quit = app.buttons["quitRun"]
            for _ in 0..<3 where !quit.isHittable { app.scrollViews.firstMatch.swipeUp() }
            quit.tap()
            let finish = app.alerts.firstMatch.buttons["Закончить"]
            XCTAssertTrue(finish.waitForExistence(timeout: 4))
            finish.tap()
            XCTAssertTrue(app.descendants(matching: .any)["abilityTrialResult"].waitForExistence(timeout: 5))
            app.buttons["returnHangar"].tap()
            XCTAssertTrue(card.waitForExistence(timeout: 5))
        }
    }

    func testWorkshopRunsBothFieldDrillsAndReturnsToCurrentBuild() {
        let app = isolatedApp()
        app.launch()
        let editor = app.buttons["home-workshop"]
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.tap()
        app.buttons["openAbilityTrials"].tap()
        for (scenario, title) in [("encirclement", "Окружение"), ("patrol", "Ударный патруль")] {
            let launch = app.buttons["launchFieldDrill-\(scenario)"]
            XCTAssertTrue(launch.waitForExistence(timeout: 5))
            launch.tap()
            for attempt in 1...2 {
                let pause = app.buttons["pauseRun"]
                XCTAssertTrue(pause.waitForExistence(timeout: 8))
                if attempt == 1 { recordScreen(app, "range-\(scenario)") }
                pause.tap()
                XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5))
                let quit = app.buttons["quitRun"]
                for _ in 0..<3 where !quit.isHittable { app.scrollViews.firstMatch.swipeUp() }
                quit.tap()
                let confirm = app.alerts.firstMatch.buttons["Закончить"]
                XCTAssertTrue(confirm.waitForExistence(timeout: 5))
                confirm.tap()
                let retry = app.buttons["retryRun"]
                XCTAssertTrue(retry.waitForExistence(timeout: 5))
                XCTAssertEqual(retry.label, "Повторить испытание")
                if attempt == 1 { retry.tap() }
            }
            let exit = app.buttons["returnHangar"]
            XCTAssertEqual(exit.label, "К испытаниям")
            exit.tap()
            XCTAssertTrue(launch.waitForExistence(timeout: 5))
        }
    }

    func testBossDuelsOpenFromWorkshopAndReturnToThePicker() {
        let app = isolatedApp()
        app.launch()

        let workshop = app.buttons["home-workshop"]
        XCTAssertTrue(workshop.waitForExistence(timeout: 10))
        workshop.tap()
        app.buttons["openAbilityTrials"].tap()

        for (scenario, title) in [("twins", "Близнецы"), ("breaker", "Раскол")] {
            let launch = app.buttons["launchBossDuel-\(scenario)"]
            XCTAssertTrue(launch.waitForExistence(timeout: 5))
            for _ in 0..<6 where !launch.isHittable { app.scrollViews.firstMatch.swipeUp() }
            launch.tap()
            let status = app.descendants(matching: .any)["battleBossStatus"]
            XCTAssertTrue(status.waitForExistence(timeout: 5))
            recordScreen(app, "boss-\(scenario)")

            app.buttons["pauseRun"].tap()
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5))
            let quit = app.buttons["quitRun"]
            if !quit.isHittable { app.scrollViews.firstMatch.swipeUp() }
            quit.tap()
            let confirm = app.alerts.firstMatch.buttons["Закончить"]
            XCTAssertTrue(confirm.waitForExistence(timeout: 5))
            confirm.tap()

            let retry = app.buttons["retryRun"]
            XCTAssertTrue(retry.waitForExistence(timeout: 5))
            XCTAssertEqual(retry.label, "Повторить дуэль")
            XCTAssertEqual(app.buttons["returnHangar"].label, "К испытаниям")
            app.buttons["returnHangar"].tap()
            XCTAssertTrue(launch.waitForExistence(timeout: 5))
        }
    }

    func testDevelopmentTreeFollowsCatalystAndReturnsFromPreview() {
        let app = isolatedApp()
        app.launch()

        let index = app.buttons["openAbilityIndex"]
        XCTAssertTrue(index.waitForExistence(timeout: 10))
        index.tap()
        app.buttons["openAbilityDevelopment"].tap()
        XCTAssertTrue(app.staticTexts["developmentTree"].waitForExistence(timeout: 5))

        let sections = app.segmentedControls["developmentSections"]
        sections.buttons["Орудия"].tap()
        let catalyst = app.buttons["developmentCatalyst-arms"]
        XCTAssertTrue(catalyst.waitForExistence(timeout: 5))
        catalyst.tap()
        XCTAssertTrue(app.buttons["developmentPart-arms"].exists)
        app.buttons["developmentTreeBack"].tap()
        XCTAssertTrue(catalyst.waitForExistence(timeout: 5))

        let preview = app.buttons["developmentPreview-annihilator"]
        for _ in 0..<3 where !preview.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(preview.isHittable)
        preview.tap()
        XCTAssertTrue(app.staticTexts["progressionPreviewTitle"].waitForExistence(timeout: 5))
        let rotate = app.buttons["rotateProgressionPreview"]
        if !rotate.isHittable { app.scrollViews.firstMatch.swipeUp() }
        rotate.tap()
        app.buttons["closeProgressionPreview"].tap()
        XCTAssertTrue(app.staticTexts["developmentTree"].waitForExistence(timeout: 5))
        app.buttons["closeDevelopmentTree"].tap()
        XCTAssertTrue(app.staticTexts["abilityIndex"].waitForExistence(timeout: 5))
    }

    func testPauseSavesTheCurrentCampaignBuildToWorkshop() throws {
        let app = isolatedApp()
        app.launch()

        chooseCampaign(app)
        let launch = app.buttons["launchRun"]
        XCTAssertTrue(launch.waitForExistence(timeout: 10))
        launch.tap()
        let pause = app.buttons["pauseRun"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        pause.tap()

        app.buttons["pauseSaveRunBuild"].tap()
        let nameField = app.textFields["libraryBuildName"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        let defaultName = try XCTUnwrap(nameField.value as? String)
        let savedName = "Run \(UUID().uuidString.prefix(8))"
        nameField.tap()
        nameField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: defaultName.count) + savedName)
        XCTAssertEqual(nameField.value as? String, savedName)
        app.buttons["saveLibraryBuild"].tap()

        let resume = app.buttons["resumeRun"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        resume.tap()
        endCurrentRun(app).tap()

        app.buttons["home-workshop"].tap()
        app.buttons["openWorkshopLibrary"].tap()
        XCTAssertTrue(app.staticTexts[savedName].waitForExistence(timeout: 5))
    }

    func testLatestCampaignBuildCanBeInspectedInWorkshopLibrary() {
        let app = isolatedApp()
        app.launch()

        chooseCampaign(app)
        let launch = app.buttons["launchRun"]
        XCTAssertTrue(launch.waitForExistence(timeout: 10))
        launch.tap()
        endCurrentRun(app).tap()

        app.buttons["home-workshop"].tap()
        app.buttons["openWorkshopLibrary"].tap()
        let preview = app.buttons["lastCombatBuildPreview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        preview.tap()
        let rotate = app.buttons["rotateWorkshopBuildPreview"]
        XCTAssertTrue(rotate.waitForExistence(timeout: 5))
        rotate.tap()
        app.buttons["closeWorkshopBuildPreview"].tap()
        XCTAssertTrue(app.buttons["loadLastCombatBuild"].waitForExistence(timeout: 5))
    }

    func testWorkshopArenasLaunchAndDockRetryKeepsItsRoute() {
        let app = isolatedApp()
        app.launch()

        let workshop = app.buttons["home-workshop"]
        XCTAssertTrue(workshop.waitForExistence(timeout: 10))
        workshop.tap()

        for (id, option, fullName) in [
            ("foundry", "Литейная", "Индукционная литейная"),
            ("dock", "Док", "Сборочный док")
        ] {
            let picker = app.buttons["openWorkshopArenas"]
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            if !picker.isHittable { app.scrollViews.firstMatch.swipeUp() }
            picker.tap()
            let choices = app.segmentedControls["workshopArenaChoices"]
            XCTAssertTrue(choices.waitForExistence(timeout: 5))
            choices.buttons[option].tap()
            let launch = app.buttons["launchWorkshopArena-\(id)"]
            if !launch.isHittable { app.scrollViews.firstMatch.swipeUp() }
            launch.tap()

            let arenaName = app.staticTexts["activeSupplementalArenaName"]
            XCTAssertTrue(arenaName.waitForExistence(timeout: 5))
            XCTAssertEqual(arenaName.label, fullName)
            let returnButton = endCurrentRun(app)
            XCTAssertTrue(app.descendants(matching: .any)["supplementalArenaResult"].exists)
            XCTAssertFalse(app.buttons["resultSaveRunBuild"].exists)
            if id == "dock" {
                app.buttons["retryRun"].tap()
                XCTAssertTrue(arenaName.waitForExistence(timeout: 5))
                XCTAssertEqual(arenaName.label, fullName)
                endCurrentRun(app).tap()
            } else {
                returnButton.tap()
            }
        }
        XCTAssertTrue(app.buttons["openWorkshopArenas"].waitForExistence(timeout: 5))
    }

    func testExpeditionPickerShowsTheCampaignUnlockBeforeLaunch() {
        let app = isolatedApp()
        app.launch()

        chooseCampaign(app)
        let maps = app.buttons["pickMap"]
        XCTAssertTrue(maps.waitForExistence(timeout: 10))
        maps.tap()
        let expeditions = app.buttons["mapPickerExpeditions"]
        for _ in 0..<3 where !expeditions.isHittable { app.scrollViews.firstMatch.swipeUp() }
        expeditions.tap()
        XCTAssertTrue(app.staticTexts["supplementalExpeditionsTitle"].waitForExistence(timeout: 5))
        let foundry = app.buttons["launchSupplementalExpedition-foundry"]
        XCTAssertTrue(foundry.waitForExistence(timeout: 5))
        let gate = app.descendants(matching: .any)["supplementalExpeditionGate-foundry"]
        XCTAssertEqual(foundry.isEnabled, !gate.exists)

        app.buttons["closeSupplementalExpeditions"].tap()
        XCTAssertTrue(app.buttons["mapPickerExpeditions"].waitForExistence(timeout: 5))
    }

    func testOperationReceiptReturnsToItsListAndUpdatesRecord() {
        let app = isolatedApp()
        app.launch()

        chooseCampaign(app)
        let campaign = app.buttons["launchRun"]
        XCTAssertTrue(campaign.waitForExistence(timeout: 10))
        app.buttons["pickMap"].tap()
        let operationsFromMaps = app.buttons["mapPickerOperations"]
        XCTAssertTrue(operationsFromMaps.waitForExistence(timeout: 5))
        for _ in 0..<3 where !operationsFromMaps.isHittable { app.scrollViews.firstMatch.swipeUp() }
        operationsFromMaps.tap()

        let operations = app.staticTexts["operationsTitle"]
        XCTAssertTrue(operations.waitForExistence(timeout: 5))
        let beacon = app.buttons["launchOperation-beacon"]
        if !beacon.exists {
            let gate = app.descendants(matching: .any)["operationGate-beacon"]
            XCTAssertTrue(gate.exists)
            app.buttons["operationsBack"].tap()
            campaign.tap()
            endCurrentRun(app).tap()
            XCTAssertTrue(campaign.waitForExistence(timeout: 5))
            app.buttons["openOperations"].tap()
        }

        XCTAssertTrue(beacon.waitForExistence(timeout: 5))
        beacon.tap()
        let returnToOperations = endCurrentRun(app)
        XCTAssertEqual(app.staticTexts["runResultTitle"].label, "Операция прервана")
        returnToOperations.tap()

        XCTAssertTrue(operations.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["operationRecord-beacon"].exists)
        XCTAssertTrue(beacon.isEnabled)
        app.buttons["operationsBack"].tap()
        XCTAssertTrue(campaign.waitForExistence(timeout: 5))
    }

    private func endCurrentRun(_ app: XCUIApplication) -> XCUIElement {
        let pause = app.buttons["pauseRun"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        pause.tap()
        app.buttons["quitRun"].tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Закончить"].tap()
        let returnButton = app.buttons["returnHangar"]
        XCTAssertTrue(returnButton.waitForExistence(timeout: 5))
        return returnButton
    }
}
