import Foundation
import Testing
@testable import OrbitLibrary

private extension Flight {
    func prompt(_ input: WalkControl, embedded: Bool = false) -> String {
        controlPrompt(keyboard: embedded, trial: trialPresentation, walk: input).text
    }
}

@MainActor @Test func aGamepadPilotCanFollowTheWholeFlightWithEitherActionButton() {
    for button: UInt32 in [1 << 2, 1 << 7] {
        let controls = OrbitControls()
        var flight = Flight()
        var actions = [String]()
        var jumps = 0
        var held = false
        for sample in FlightTour.inputs {
            let buttons: UInt32 = sample.jump ? 1 : sample.action ? button : 0
            controls.gamepad(left: [sample.move.x, -sample.move.y], right: .zero, buttons: buttons)
            let input = controls.sample(for: flight)
            if input.jump {
                #expect(controls.nextCommand() == .confirm)
                #expect(flight.prompt(controls.walkControl).contains("bottom button"))
                jumps += 1
            }
            if input.action && !held {
                let pad = flight.controlPrompt(keyboard: true, trial: nil, walk: controls.walkControl)
                #expect(pad.text.contains(button == 1 << 2 ? "left face button" : "right trigger"))
                #expect(flight.prompt(.keyboard).contains(" F "))
                #expect(flight.prompt(.touch).contains(pad.action))
                #expect(!flight.prompt(.watching).contains("Tap"))
                actions.append(pad.action)
            }
            held = input.action
            flight.step(input)
        }
        #expect(jumps == 6 && actions == ["Pull", "Flip", "Ring"])
        #expect(flight.won && flight.failures == 0)
    }
}

@MainActor @Test func directionalPressesSelectVisibleFlightsWithoutSwitchingToolsOrJumping() {
    let controls = OrbitControls(menu: true)
    let right: UInt32 = 1 << 15
    func pad(_ mask: UInt32) {
        controls.gamepad(left: .zero, right: .zero, buttons: mask)
    }
    let fresh = FlightMenu.title(saved: false, unlocked: false, compact: false, list: false)
    let saved = FlightMenu.title(saved: true, unlocked: true, compact: false, list: false)
    let list = FlightMenu.title(saved: true, unlocked: true, compact: false, list: true)
    #expect(fresh.items == [.begin, .watch, .openReplay])
    #expect(saved.items == [.resumeSave, .flights, .openReplay])
    #expect(list.items == [.resumeSave, .begin, .watch, .trials, .watchTrials, .back])
    #expect(FlightMenu.title(saved: false, unlocked: false, compact: true, list: false).items == [.begin, .flights, .openReplay])
    #expect(FlightMenu.title(saved: false, unlocked: false, compact: true, list: true).items == [.begin, .watch, .back])
    #expect(saved.select(nil) == .resumeSave)
    #expect(saved.select(nil, step: 1) == .flights)
    #expect(list.select(.resumeSave, step: -1) == .back)

    for (button, step) in [(12, -1), (13, 1), (14, -1), (15, 1)] {
        pad(0)
        for _ in 0..<4 { pad(1 << button) }
        #expect(controls.nextCommand() == .navigate(step))
        #expect(controls.nextCommand() == nil)
        #expect(controls.sample() == FlightInput())
    }
    pad(right | 1)
    #expect(controls.nextCommand() == .confirm)
    controls.changeStage(theater: false)
    pad(right | 1)
    #expect(controls.nextCommand() == nil)
    #expect(controls.sample() == FlightInput())
    pad(0)
    pad(right | 1)
    #expect(controls.sample() == FlightInput(jump: true, tool: .repel))
}

@Test func replayFocusFollowsOnlyTheButtonsPresentAtTheSharedFrame() {
    let start = FlightMenu.replay(start: 0, canRace: true)
    let midair = FlightMenu.replay(start: 216, canRace: true)
    let ending = FlightMenu.replay(start: 5270, canRace: false)
    #expect(start.items == [.watchReplay, .playReplay, .raceReplay, .cancelReplay])
    #expect(midair.items == [.watchReplay, .playReplay, .raceReplay, .watchFromStart, .cancelReplay])
    #expect(ending.items == [.watchReplay, .playReplay, .watchFromStart, .cancelReplay])
    #expect(start.select(.openReplay) == .watchReplay)
    #expect(ending.select(.raceReplay) == .watchReplay)
    #expect(midair.select(nil, step: -1) == .cancelReplay)
    #expect(FlightMenu.failedReplay.select(nil) == .openReplay)
    #expect(FlightMenu.failedReplay.select(nil, step: 1) == .cancelReplay)
}

@MainActor @Test func fromTitleToReplayRaceAndBackThroughPauseWithEitherDevice() {
    let title = FlightMenu.title(saved: true, unlocked: false, compact: true, list: false)
    let card = FlightMenu.replay(start: 216, canRace: true)
    let pause = FlightMenu.pause(complete: false, listen: false, issue: nil, theater: true)
    for keyboard in [true, false] {
        let controls = OrbitControls(menu: true)
        func press(_ key: String, _ mask: UInt32) -> OrbitCommand? {
            if keyboard {
                controls.key(key, down: true)
                controls.key(key, down: false)
            } else {
                controls.gamepad(left: .zero, right: .zero, buttons: mask)
                controls.gamepad(left: .zero, right: .zero, buttons: 0)
            }
            return controls.nextCommand()
        }
        #expect(press("ArrowUp", 1 << 12) == .navigate(-1))
        #expect(title.navigable(with: controls.walkControl))
        #expect(title.select(nil, step: -1) == .openReplay)
        #expect(press("Enter", 1) == .confirm)
        controls.releaseAll()
        #expect(card.navigable(with: controls.walkControl))
        var choice = card.primary
        for _ in 0..<2 {
            #expect(press("ArrowDown", 1 << 13) == .navigate(1))
            choice = card.select(choice, step: 1)
        }
        #expect(choice == .raceReplay)
        #expect(press("Enter", 1) == .confirm)
        controls.changeStage(theater: false)
        #expect(controls.sample() == FlightInput())
        #expect(press("Escape", 1 << 1) == .back)
        controls.changeStage(theater: false, menu: true)
        #expect(pause.navigable(with: controls.walkControl))
        #expect(press("ArrowLeft", 1 << 14) == .navigate(-1))
        #expect(pause.select(nil, step: -1) == .title)
        #expect(press("Enter", 1) == .confirm)
        #expect(controls.nextCommand() == nil)
    }
}

@Test func pauseAndDawnOfferOnlyAvailableChoicesAndRetainTheirPrimaryAction() {
    let race = FlightMenu.pause(complete: false, listen: false, issue: nil, theater: true, race: true)
    #expect(race.select(nil) == .resume)
    #expect(race.select(nil, step: -1) == .raceAgain)
    #expect(!FlightMenu.pause(complete: true, listen: false, issue: nil, theater: true, race: true)
        .items.contains(.raceAgain))
    let pause = FlightMenu.pause(complete: false, listen: true, issue: .storage, theater: true)
    #expect(pause.items == [.listen, .retrySave, .resume, .checkpoint, .theater, .mute, .title])
    #expect(pause.select(nil) == .resume)
    #expect(pause.select(nil, step: -1) == .retrySave)
    let conflict = FlightMenu.pause(complete: false, listen: true, issue: .conflict, theater: true)
    #expect(conflict.items == [.listen, .openNewerSave, .resume, .checkpoint, .theater, .mute, .title])
    #expect(conflict.select(.retrySave) == .resume)
    #expect(conflict.select(nil, step: -1) == .openNewerSave)
    let saved = FlightMenu.pause(complete: false, listen: true, issue: nil, theater: true)
    #expect(saved.select(.retrySave) == .resume)
    #expect(saved.select(nil, step: -1) == .listen)
    let opening = FlightMenu.pause(complete: false, listen: false, issue: nil, theater: false)
    #expect(opening.items == [.resume, .checkpoint, .mute, .title])
    let dawn = FlightMenu.pause(complete: true, listen: true, issue: nil, theater: true)
    #expect(dawn.items == [.countermelody, .encore, .explore, .theater, .mute, .title])
    #expect(dawn.select(nil) == .countermelody)
    #expect(dawn.select(nil, step: -1) == .title)
    #expect(dawn.select(.title, step: 1) == .countermelody)
}

@MainActor @Test func returnToDawnIsAnExplicitChoiceBeforeResumeOnBothInputDevices() {
    let pause = FlightMenu.pause(complete: false, listen: true, issue: .storage, theater: true, afterDawn: true)
    #expect(pause.items == [.listen, .retrySave, .returnToDawn, .resume, .checkpoint, .theater, .mute, .title])
    #expect(pause.primary == .resume && !pause.navigable(with: .touch))
    let dawn = FlightMenu.pause(complete: true, listen: true, issue: nil, theater: true, afterDawn: true)
    #expect(!dawn.items.contains(.returnToDawn))
    for keyboard in [true, false] {
        let controls = OrbitControls(menu: true)
        func press(_ key: String, _ mask: UInt32) {
            if keyboard {
                controls.key(key, down: true)
                controls.key(key, down: false)
            } else {
                controls.gamepad(left: .zero, right: .zero, buttons: mask)
                controls.gamepad(left: .zero, right: .zero, buttons: 0)
            }
        }
        press("ArrowUp", 1 << 12)
        #expect(pause.navigable(with: controls.walkControl))
        #expect(controls.nextCommand() == .navigate(-1))
        #expect(pause.select(nil, step: -1) == .returnToDawn)
        press("Enter", 1)
        #expect(controls.nextCommand() == .confirm)
        controls.changeStage(theater: false, menu: true)
        press("ArrowRight", 1 << 15)
        #expect(dawn.navigable(with: controls.walkControl))
        #expect(controls.nextCommand() == .navigate(1))
        #expect(dawn.select(nil, step: 1) == .encore)
        press("Enter", 1)
        #expect(controls.nextCommand() == .confirm)
        controls.changeStage(theater: false)
        #expect(controls.sample() == FlightInput())
    }
}

@MainActor @Test func controllerNamesFollowTheActiveButtonAcrossACombinedHold() {
    let controls = OrbitControls()
    let labels = PadButtons(jump: "Cross", action: "R2", retry: "Triangle", face: "Square")
    func poll(_ mask: UInt32) {
        controls.gamepad(left: .zero, right: .zero, buttons: mask, labels: labels)
    }
    poll(1)
    #expect(Flight().prompt(controls.walkControl).contains("Cross"))
    var flight = Flight()
    flight.checkpoint = .ember
    flight.ground = .chime
    flight.goal = .chime
    flight.position = flight.planet(.chime).beacon
    poll(1 << 2)
    #expect(flight.prompt(controls.walkControl, embedded: true) == "Press Square to ring now")
    poll(0)
    controls.gamepad(left: [0, -1], right: .zero, buttons: 0, labels: labels)
    #expect(flight.prompt(controls.walkControl) == "Press Square to ring now")
    flight.actionLock = true
    poll(1 << 2 | 1 << 7)
    poll(1 << 7)
    #expect(flight.prompt(controls.walkControl) == "Release R2")
    controls.key("KeyF", down: true)
    poll(1 << 7)
    #expect(flight.prompt(controls.walkControl) == "Release F")
    controls.usedTouchControls()
    #expect(flight.prompt(controls.walkControl) == "Release for the next pulse")
    #expect(PadButtons(jump: "", action: "An unusually long controller label", retry: " ") == PadButtons())
}

@MainActor @Test func topButtonRetriesOnceOnlyWhereRetryIsAvailable() {
    let controls = OrbitControls()
    var missed = Flight()
    missed.ground = .tide
    func press() {
        controls.gamepad(left: .zero, right: .zero, buttons: 0)
        controls.gamepad(left: .zero, right: .zero, buttons: 1 << 3)
    }
    press()
    #expect(!controls.sample().reset)
    #expect(!controls.sample(for: missed).reset)
    press()
    #expect(!controls.sample(for: missed, allowPadRetry: false).reset)
    #expect(!controls.sample(for: missed).reset)
    press()
    #expect(!controls.sample(for: Flight()).reset)
    press()
    controls.releaseAll()
    controls.gamepad(left: .zero, right: .zero, buttons: 1 << 3)
    #expect(!controls.sample(for: missed).reset)
    press()
    #expect(missed.prompt(controls.walkControl) == "Press top button to retry")
    #expect(controls.sample(for: missed).reset)
    #expect(!controls.sample(for: missed).reset)
    var trial = Flight()
    trial.step(.init(countermelody: true))
    press()
    #expect(controls.sample(for: trial).reset)
}

@Test func allSixTrialsNameTheActiveControlWithoutChangingTheTool() {
    var flight = Flight()
    var actions = Set<PlanetID>(), jumps = Set<PlanetID>()
    for input in FlightTour.countermelody {
        if flight.objective == .trial, let id = flight.trialWorld, let trial = flight.trialPresentation {
            let pad = flight.controlPrompt(keyboard: false, trial: trial, walk: .controller)
            if pad.text.contains("right trigger"), actions.insert(id).inserted {
                #expect(pad.action == trial.tool.rawValue.capitalized)
                #expect(flight.prompt(.keyboard).contains(" F"))
                #expect(flight.prompt(.touch) == trial.hint)
            }
            if pad.text.contains("bottom button"), jumps.insert(id).inserted {
                #expect(flight.prompt(.keyboard).contains("Space"))
            }
            if pad.text.contains("Tap") || flight.prompt(.watching).contains("Tap") {
                Issue.record("Unexpected touch cue for \(id)")
                return
            }
        }
        flight.step(input)
    }
    #expect(actions == Set(PlanetID.allCases))
    #expect(jumps == [.ember, .chime])
    #expect(flight.won)
}
