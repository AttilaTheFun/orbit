import Foundation

/// Drive the browser's touch, keyboard and gamepad inputs. Read back the
/// visible controls and timeline without consulting game state.
struct BrowserFlight {
    let page: Chrome
    let downloads: URL

    private static let observe = #"""
        const check = window.orbitCheck = {frames:0, draws:0, starts:0, seconds:0, peak:0, errors:[]};
        check.maxQueue = 0;
        check.modelFrames = 0;
        const viewport = GPURenderPassEncoder.prototype.setViewport;
        GPURenderPassEncoder.prototype.setViewport = function(x, y, w, h, ...depth) {
            if (x > 0 && y > 0 && w > 0 && w === h) check.modelFrames++;
            return viewport.call(this, x, y, w, h, ...depth);
        };
        const configure = GPUCanvasContext.prototype.configure;
        GPUCanvasContext.prototype.configure = function(options) {
            options.device.addEventListener("uncapturederror", e => check.errors.push(e.error.message));
            return configure.call(this, options);
        };
        for (const [type, method, counter] of [
            [GPUQueue, "submit", "frames"], [GPURenderPassEncoder, "draw", "draws"]
        ]) {
            const call = type.prototype[method];
            type.prototype[method] = function(...args) { check[counter]++; return call.apply(this, args); };
        }
        const start = AudioBufferSourceNode.prototype.start;
        AudioBufferSourceNode.prototype.start = function(...args) {
            const b = this.buffer;
            if (b && b.numberOfChannels === 2) {
                check.starts++;
                check.seconds += b.duration;
                check.maxQueue = Math.max(check.maxQueue, args[0] + b.duration - this.context.currentTime);
                const left = b.getChannelData(0), right = b.getChannelData(1);
                for (let i=0; i<left.length; i+=16) check.peak = Math.max(check.peak, Math.abs(left[i]), Math.abs(right[i]));
            }
            return start.apply(this, args);
        };
        """#

    /// Oppose the controller's forward motion with a backward drag. When
    /// the browser cancels that finger the unchanged stick must still walk.
    private func cancelTouch(at stick: [Double]) throws {
        try touch("touchStart", stick)
        try touch("touchMove", [stick[0], stick[1] + 54])
        _ = try page.evaluate("""
            Object.defineProperty(navigator, "getGamepads", {configurable:true, value:() =>
                [{mapping:"standard", axes:[0,-1,0,0], buttons:[]}]}); true
            """)
        defer { _ = try? page.evaluate("delete navigator.getGamepads") }
        try wait("Left stick toward the bell")
        guard try !text().contains("Move") else { throw Failure("Touch stick did not move") }
        try touch("touchCancel")
        try wait("Move")
        try wait("♪ 2/6")
    }

    func verifyUnavailableGraphics() throws {
        for gpu in ["undefined", "{ requestAdapter: async () => null }"] {
            try page.open(downloads: downloads)
            try page.send("Page.addScriptToEvaluateOnNewDocument", ["source":
                "Object.defineProperty(navigator, 'gpu', { value: \(gpu) })"])
            try size(390, 844)
            try page.send("Page.navigate", ["url": Site.address])
            try wait("Try again")
            let labels = try text()
            guard labels.contains("Back to Orbit"), labels.contains(where: { $0.contains("WebGPU") }),
                  !labels.contains("Begin flight"), !page.loaded.contains("app.wasm") else {
                throw Failure("Expected recovery options before loading an unplayable flight")
            }
        }
    }

    func run(pilot: Bool, tour: Bool) throws {
        try page.open(downloads: downloads)
        try page.send("Page.addScriptToEvaluateOnNewDocument", ["source": Self.observe])
        try size(390, 844)
        try page.send("Page.navigate", ["url": Site.address + (tour ? "?traceEdits" : "")])
        try wait("Begin flight", timeout: 45)
        guard try page.evaluate("!!window.orbitCheck") as? Bool == true else { throw Failure("No browser instrumentation") }
        var tide: String?
        if pilot {
            tide = try journey()
            try checkFrameAndSound()
            try tap("Title screen")
            try tap("Flights")
            try missedLanding()
            try tap("Title screen")
            try tap("Flights")
        }
        try tap("Begin flight")
        try wait("Jump to Frost")
        try checkListing()
        try tap("Jump")
        try wait("IN FLIGHT")
        try wait("FROST")
        try wait("Drag Move toward the bell")
        let stick = try center("Move")
        try refuseCheckpoint()
        try cancelTouch(at: stick)
        try tap("Move")
        try wait("Jump to Tide")
        try recoverCheckpoint()
        try tap("Switch")
        try wait("Repel")
        print("Orbit touch reached Frost, lit the beacon and switched tools.")
        try branch()
        try checkFrameAndSound()
        let profile = try savedFlight()
        if let tide { try staleCheckpoint(tide) }
        if tour {
            try pause()
            try tap("Title screen")
            try wait("Continue")
            try size(844, 468)
            try tap("Flights")
            try tap("Watch flight")
            try wait("Take over")
            try wait("IN FLIGHT")
            for text in ["FROST", "TIDE", "EMBER", "CHIME", "Jump to swing around Eclipse", "Glide home", "Dawn returns"] {
                try wait(text, timeout: 45)
            }
            try wait("Six voices brought the sun back.")
            try checkPacing()
            print("Orbit's guided flight completed in landscape.")
            try checkFrameAndSound()
            let atDawn = try savedFlight()
            try padMenus()
            guard try savedFlight() == atDawn else { throw Failure("A menu press replaced Continue") }
            try tap("Flights")
            try tap("Watch flight")
            try wait("IN FLIGHT")
            try interruptGuide()
            try tap("Take over")
            try wait("Move")
            try tap("Switch")
            try wait("Repel")
            try key("p", "KeyP", 80)
            try wait("Flight paused")
            try checkFrameAndSound()
            guard try page.evaluate("performance.getEntriesByName('Orbit.orbitFlight').length") as? Int == 1 else {
                throw Failure("A second flight changed the benchmark count")
            }
        } else {
            try pause()
        }
        try remix()
        try shareReplay(keeping: profile)
        try shareAnalogFlight(keeping: profile)
    }

    /// Start at Dawn. Keep Right down across Watch and Take over, and
    /// check that neither Repel nor a jump slipped into the first live ticks.
    private func padMenus() throws {
        _ = try page.evaluate("""
            (() => {
                let mask = 0, polls = 0;
                Object.defineProperty(navigator, "getGamepads", {configurable:true, value:() => {
                    polls++;
                    return [{mapping:"standard", axes:[0,0,0,0],
                             buttons:Array.from({length:17}, (_,i) => ({pressed:!!(mask & (1<<i))}))}];
                }});
                window.padSteps = async states => {
                    for (const buttons of states) {
                        mask = buttons;
                        const target = polls + 2;
                        for (let i=0; polls<target && i<100; i++) await new Promise(requestAnimationFrame);
                        if (polls < target) return false;
                    }
                    return true;
                };
            })(); true
            """)
        defer { _ = try? page.evaluate("delete navigator.getGamepads; delete window.padSteps") }
        func send(_ buttons: Int...) throws {
            guard try page.evaluate("padSteps(\(buttons))") as? Bool == true else { throw Failure("Missing gamepad poll") }
        }
        let accept = 1, left = 1 << 14, right = 1 << 15, pause = 1 << 9
        try send(left, 0, accept, 0)
        try wait("Continue")
        try send(right, 0, accept, 0)
        try wait("Watch flight")
        try send(right, 0, right, right | accept)
        try wait("Take over")
        try send(right, right | accept, 0)
        try wait("Move")
        let hud = try text()
        guard hud.contains("Attract"), hud.contains("Jump to Frost · bottom button") else {
            throw Failure("Controller menu input reached live flight: \(hud.prefix(12))")
        }
        try send(pause, 0)
        try wait("Flight paused")
        try send(left, 0, accept, 0)
        try wait("Continue")
        print("Orbit gamepad opened Flights, watched, took over and returned to title.")
    }

    private func checkPacing() throws {
        struct Report: Decodable {
            struct Target: Decodable { let frame, tick, width, height, samples: Int }
            let status: String
            let won: Bool
            let frames, ticks, voices, failures, gpuCompleted, gpuPending, gpuErrors: Int
            let flightSeconds: Double
            let frameTicks: [Int]
            let intervalsMs: [Double]
            let targets: [Target]
        }
        // The victory card can appear before the final GPU callback.
        let deadline = Date().addingTimeInterval(6)
        repeat {
            if let json = try page.evaluate("JSON.stringify(performance.getEntriesByName('Orbit.orbitFlight')[0]?.detail)") as? String {
                let r = try JSONDecoder().decode(Report.self, from: Data(json.utf8))
                guard r.status == "complete", r.won, r.failures == 0, r.voices == 6,
                      r.frames > 1, r.gpuCompleted == r.frames, r.gpuPending == 0, r.gpuErrors == 0,
                      r.frameTicks.count == r.frames, r.frameTicks.last == r.ticks,
                      zip(r.frameTicks, r.frameTicks.dropFirst()).allSatisfy({ $0 <= $1 }),
                      r.intervalsMs.count == r.frames - 1, r.intervalsMs.allSatisfy({ $0 >= 0 }),
                      r.flightSeconds > 0, abs(r.intervalsMs.reduce(0, +) - r.flightSeconds * 1000) < 0.01,
                      r.targets.first?.frame == 0, r.targets.allSatisfy({
                          r.frameTicks.indices.contains($0.frame) && r.frameTicks[$0.frame] == $0.tick
                              && $0.width > 0 && $0.height > 0 && $0.samples > 0
                      }) else { throw Failure("Invalid Orbit pacing report (\(r.status), \(r.gpuCompleted)/\(r.frames))") }
                print("Orbit completed \(r.frames) GPU submissions in \(r.flightSeconds) seconds.")
                return
            }
            Thread.sleep(forTimeInterval: 0.08)
        } while Date() < deadline
        throw Failure("Missing Orbit pacing report")
    }

    private func interruptGuide() throws {
        // Exercise the same host path as switching tabs. A blur stops the
        // active sources immediately and no queued inputs may resume them.
        let starts = try page.evaluate("window.dispatchEvent(new Event('blur')); orbitCheck.starts") as? Int
        try wait("Flight paused")
        guard let starts, starts > 0, try page.evaluate("orbitCheck.starts") as? Int == starts else {
            throw Failure("The watched flight did not stop its audio when the page lost focus")
        }
        _ = try page.evaluate("window.dispatchEvent(new Event('focus')); true")
        try tap("Resume")
        try wait("Take over")
        try wait("FROST")
        guard let after = try page.evaluate("orbitCheck.starts") as? Int, after > starts else {
            throw Failure("Audio did not restart with the watched flight")
        }
    }

    private func missedLanding() throws {
        try tap("Begin flight")
        try wait("Jump to Frost")
        // Launch and hold right on the very same frame, independent of
        // renderer speed. Overshooting Frost lands on Tide with zero falls.
        _ = try page.evaluate("""
            for (const [type, code] of [["keydown","Space"], ["keyup","Space"], ["keydown","KeyD"]]) {
                window.dispatchEvent(new KeyboardEvent(type, {code, bubbles:true, cancelable:true}));
            }
            true
            """)
        try wait("IN FLIGHT")
        try wait("Retry from your last beacon")
        try page.send("Input.dispatchKeyEvent", ["type": "keyUp", "key": "d", "code": "KeyD", "windowsVirtualKeyCode": 68])
        try wait("TIDE")
        try key("t", "KeyT", 84)
        try wait("Last jump")
        let original = try timeline()
        try tap("Export")
        try download("Replay file", "Flight.orbit")
        try FileManager.default.moveItem(at: downloads.appendingPathComponent("Flight.orbit"),
                                         to: downloads.appendingPathComponent("Overshoot.orbit"))
        try tap("Test first missed landing")
        try download("Save test", "Landing.orbit")
        try tap("Close")
        guard try timeline() == original else { throw Failure("Export changed the frozen playhead") }
        try tap("Last jump")
        _ = try timeline { $0[0] < original[0] }
        try tap("Play here")
        try wait("Jump to Frost")
        try tap("Jump")
        try wait("FROST")
        try wait("Drag Move toward the bell")
        try pause()
        print("Orbit saved a missed landing on Tide and landed on Frost after rewinding.")
    }

    /// A stopped pilot and a finished tour both have a Title screen button.
    /// No crossings are needed to test the controls and the very first ticks.
    private func remix() throws {
        try tap("Title screen")
        try wait("Flights")
        try size(1160, 706)
        try tap("Flights")
        try tap("Begin flight")
        try tap("Edit")
        try wait("Gravity")
        try tap("Focus")
        try wait("Follow")
        try slider("End", 35)
        try wait("40.0 m/s²")
        try slider("End", 35, row: 3)
        try wait("2.5 m")
        try tap("Undo")
        try wait("0.8 m")
        try tap("Redo")
        try wait("2.5 m")
        guard let frames = try page.evaluate("orbitCheck.modelFrames") as? Int, frames > 0 else {
            throw Failure("The orbit editor did not draw the planet in its own viewport")
        }
        try tap("Follow")
        try wait("Focus")
        try tap("Traveler")
        try wait("Run")
        try slider("Home", 36)
        try wait("1.0 m/s")
        try tap("Swift")
        try wait("Boost −12…12 m/s · Jump 2…14 m/s")
        try download("Swift ZIP", "Orbit-Swift.zip")

        // Keep the public Copy link action off the machine's clipboard.
        _ = try page.evaluate("""
            Object.defineProperty(navigator.clipboard, "writeText",
                {value: async value => { window.copiedOrbit = value; }}); true
            """)
        try tap("Copy link")
        try wait("Link copied · Includes Gravity.swift and settings")
        guard let link = try page.evaluate("window.copiedOrbit") as? String,
              link.hasPrefix(Site.address + "#orbit1."), link.utf8.count <= Site.address.utf8.count + 16_384 else {
            throw Failure("Expected an Orbit remix link on the same site")
        }

        try page.open(downloads: downloads)
        try size(1160, 706, initial: true)
        try page.send("Page.navigate", ["url": link])
        try wait("3 inspector changes", timeout: 45)
        try wait("Review this remix before running its Swift.")
        guard !page.loaded.contains("ftls.wasm") else { throw Failure("Compiler loaded before accepting the remix") }
        try tap("Play remix")
        try wait("Edit", timeout: 35)
        guard page.loaded.contains("ftls.wasm") else { throw Failure("Remix did not load the compiler") }
        try tap("Edit")
        try wait("40.0 m/s²")
        try wait("2.5 m")
        try tap("Traveler")
        try wait("1.0 m/s")
        try tap("Planet")
        try wait("Gravity")
        try tap("Done")
        try wait("Edit")
        // A second launch in the same remix keeps both the planet and
        // Traveler settings, even after the first take is discarded.
        try key("p", "KeyP", 80)
        try tap("Title screen")
        try wait("Open replay")
        if try text().contains("Flights") { try tap("Flights") }
        try tap("Begin flight")
        try tap("Edit")
        try wait("40.0 m/s²")
        try wait("2.5 m")
        try tap("Traveler")
        try wait("1.0 m/s")
        try tap("Done")
        try wait("Edit")
        try editJump()
        try tap("Jump")
        try wait("IN FLIGHT")
        try key("t", "KeyT", 84)
        try tap("Export")
        try download("Replay file", "Flight.orbit")
    }

    /// Edit the running remix through its real code editor. The next jump
    /// goes into the same take the recipient opens and the native CLI replays.
    private func editJump() throws {
        let field = #"document.querySelector('textarea[aria-label="Gravity.swift"]')"#
        let stock = "Ground 0.00 Air 0.00 Jump 5.20 m/s"
        let edited = "Ground 2.00 Air 4.00 Jump 7.20 m/s"
        func samples(_ expected: String) throws {
            let deadline = Date().addingTimeInterval(15)
            repeat {
                if try text().contains(where: { $0.split(separator: " ").joined(separator: " ") == expected }) {
                    return
                }
                Thread.sleep(forTimeInterval: 0.08)
            } while Date() < deadline
            throw Failure("Expected '\(expected)', saw \(try text().prefix(12))")
        }
        try tap("Swift")
        try samples(stock)
        guard let source = try page.evaluate("\(field).value") as? String else {
            throw Failure("Missing Gravity.swift editor")
        }
        @discardableResult
        func apply(boost: String, lift: String) throws -> String {
            let draft = source.replacingOccurrences(of: "return 0", with: "return " + boost)
                .replacingOccurrences(of: "return jump", with: "return " + lift)
            _ = try page.evaluate("\(field).focus(); \(field).select(); true")
            try page.send("Input.insertText", ["text": draft])
            try wait("Draft · Apply to try it in flight")
            try tap("Apply")
            return draft
        }
        let valid = try apply(boost: "2.0 + 2.0 * airborne", lift: "jump + 2.0")
        try samples(edited)
        try tap("Undo")
        try samples(stock)
        try tap("Redo")
        try samples(edited)

        // Only the second lift probe is out of range (12.2 then 15.2).
        // Its otherwise valid boost must never replace the working one.
        try apply(boost: "9.0", lift: "jump + speed + 2.0")
        try wait("A test jump failed. Boost must be −12 to 12 and Jump 2 to 14 m/s.")
        try samples(edited)
        try tap("Undo")
        try wait("Running")
        // The native text area can take another render to reflect Undo.
        // Select the restored source, not the rejected draft on its way out.
        let deadline = Date().addingTimeInterval(5)
        while try page.evaluate("\(field)?.value") as? String != valid {
            guard Date() < deadline else { throw Failure("Undo did not restore Gravity.swift") }
            Thread.sleep(forTimeInterval: 0.04)
        }
        // Both sample speeds (5 and 8) pass. At rest the new takeoff
        // returns 15. The real jump must roll back both results together.
        try apply(boost: "9.0", lift: "15.0 - speed")
        try samples("Ground 9.00 Air 9.00 Jump 10.00 m/s")
        try tap("Done")
    }

    private func savedFlight() throws -> String {
        guard let profile = try page.evaluate("localStorage.getItem('orbit-lost-chord-log-v1@/game/')") as? String,
              !profile.isEmpty else { throw Failure("Missing checkpoint for replay comparison") }
        return profile
    }

    /// The branch is approaching Frost again. Give a second tab the real
    /// Tide checkpoint from the pilot, then finish this tab's older route.
    private func staleCheckpoint(_ tide: String) throws {
        try wait("FROST")
        try wait("Drag Move toward the bell")
        try pause()
        // In side-by-side windows both documents may stay focused. Give a
        // second player a turn without sending the first one a blur event.
        let yielded = try page.evaluate("""
            (async () => {
                const slot = "orbit-lost-chord-log-v1@/game/";
                const other = new BroadcastChannel(slot);
                try {
                    const state = await navigator.locks.query();
                    if (!state.held.some(lock => lock.name === slot)) return false;
                    const ready = navigator.locks.request(slot, { signal: AbortSignal.timeout(4000) }, () => true);
                    other.postMessage("turn");
                    return await ready;
                } finally { other.close(); }
            })()
            """)
        guard yielded as? Bool == true else { throw Failure("The focused game did not yield the writer") }
        let data = try JSONEncoder().encode(tide)
        let opened = try page.send("Runtime.evaluate", [
            "userGesture": true, "returnByValue": true, "expression": """
                (() => {
                    const other = window.open("about:blank", "_blank");
                    if (!other) return false;
                    try {
                        const key = "orbit-lost-chord-log-v1@/game/";
                        const next = \(String(decoding: data, as: UTF8.self));
                        if (!other.localStorage.getItem(key) || other.localStorage.getItem(key) === next) return false;
                        other.localStorage.setItem(key, next);
                        return true;
                    } finally { other.close(); }
                })()
                """,
        ])
        try page.send("Page.bringToFront")
        guard (opened["result"] as? Object)?["value"] as? Bool == true,
              tide.contains("\nTide\n"), try savedFlight() == tide else {
            throw Failure("The second tab did not save the Tide checkpoint")
        }
        try tap("Resume")
        try hold("Move") { try wait("♪ 2/6") }
        try pause()
        guard try savedFlight() == tide else { throw Failure("A stale tab overwrote Tide at the Frost beacon") }
        try wait("Another tab changed Continue.")
        guard try !text().contains("Retry save") else { throw Failure("A conflict offered to overwrite Tide") }
        try tap("Resume")
        try wait("Jump to Tide")
        try settle(1)
        try tap("Jump")
        try wait("TIDE")
        try settle(0.85)
        try hold("Move") { try wait("Hold Pull to catch the pearl") }
        try hold("Pull") { try wait("♪ 3/6") }
        try wait("Jump to Ember")
        try settle(1)
        try tap("Jump")
        try wait("EMBER")
        try pause()
        try wait("Another tab changed Continue.")
        guard try savedFlight() == tide else { throw Failure("Resuming authorized a later stale checkpoint") }
        try tap("Open newer save")
        try wait("TIDE")
        try wait("♪ 3/6")
        guard try savedFlight() == tide else { throw Failure("Opening the newer save rewrote Continue") }
        print("Orbit protected Tide across two stale checkpoints and opened the other tab’s save from Ember.")
    }

    private func refuseCheckpoint() throws {
        _ = try page.evaluate("""
            (() => {
                const key = "orbit-lost-chord-log-v1@/game/";
                const save = Storage.prototype.setItem;
                const test = window.saveCheck = {prior:localStorage.getItem(key), attempts:[], retained:[]};
                // Removing a project does not remove the player's profile.
                // Those keys still occupy space and must survive quota recovery.
                const old = test.prior || "2\\n0\\n0\\n\\n";
                for (let i = 0; i < 3; i++) {
                    const other = key + "another-folder-" + crypto.randomUUID();
                    save.call(localStorage, other, old);
                    test.retained.push([other, old]);
                }
                test.intact = () => test.retained.every(([name, bytes]) => localStorage.getItem(name) === bytes);
                Storage.prototype.setItem = function(k, value) {
                    if (this === localStorage && k === key) {
                        test.attempts.push(value);
                        if (test.attempts.length <= 2) throw new DOMException("Full", "QuotaExceededError");
                        Storage.prototype.setItem = save;
                    }
                    return save.call(this, k, value);
                };
            })()
            """)
    }

    private func recoverCheckpoint() throws {
        try pause()
        try wait("Couldn’t save progress.")
        try tap("Retry save")
        let unchanged = try page.evaluate("""
            saveCheck.attempts.length === 2 && saveCheck.intact() &&
                saveCheck.prior === localStorage.getItem("orbit-lost-chord-log-v1@/game/")
            """)
        guard unchanged as? Bool == true else { throw Failure("A failed save changed Continue or retried automatically") }
        try tap("Retry save")
        let profile = try savedFlight()
        guard let attempts = try page.evaluate("saveCheck.attempts") as? [String],
              attempts == [profile, profile, profile], profile.contains("\nFrost\n"),
              try page.evaluate("saveCheck.intact()") as? Bool == true,
              try !text().contains("Retry save") else { throw Failure("Retry did not save the original Frost checkpoint") }
        try tap("Resume")
        try wait("Jump to Tide")
        print("Orbit retained the previous profile after two refused saves and retried the exact Frost checkpoint.")
    }

    /// The sender played a Swift remix. The recipient only needs the
    /// downloaded inputs. Their existing Continue slot must stay theirs.
    private func shareReplay(keeping profile: String) throws {
        _ = try page.evaluate("""
            Object.defineProperty(navigator.clipboard, "writeText",
                {value: async value => { window.copiedReplay = value; }}); true
            """)
        try tap("Copy replay link")
        try wait("Replay link copied")
        let remix = downloads.appendingPathComponent("Remix.orbit")
        try FileManager.default.moveItem(at: downloads.appendingPathComponent("Flight.orbit"), to: remix)
        let file = try Data(contentsOf: remix)
        let encoded = file.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
        let link = Site.address + "#take1." + encoded + ".0"
        guard try page.evaluate("window.copiedReplay") as? String == link else {
            throw Failure("Copy replay link disagrees with the downloaded flight")
        }

        try page.open(downloads: downloads)
        try size(390, 844, initial: true)
        let data = try JSONEncoder().encode(profile)
        try page.send("Page.addScriptToEvaluateOnNewDocument", [
            "source": """
                if (location.protocol === "https:") {
                    localStorage.setItem("orbit-lost-chord-log-v1@/game/", \(String(decoding: data, as: UTF8.self)));
                }
                """
        ])
        try page.send("Page.navigate", ["url": link])
        try wait("Shared flight", timeout: 45)
        try tap("Watch replay")
        try wait("THEATER")
        try tap("Last jump")
        try tap("Play here")
        try wait("Edit")
        try tap("Jump")
        try wait("IN FLIGHT")
        try pause("Replay paused")
        try tap("Title screen")
        try wait("Continue")
        guard try savedFlight() == profile else { throw Failure("Playing from a replay replaced Continue") }
        print("Orbit copied a replay from a Swift remix, branched it and preserved the receiving profile.")
    }

    /// Open a normal, too-large-for-a-link file with the browser's picker.
    /// The recipient gets just the URL. Check every tick after reopening it.
    private func shareAnalogFlight(keeping profile: String) throws {
        let controls: [Object] = (0..<360).map { tick in
            let input: Object = [
                "move": [Double(tick % 48) / 64, -Double(tick % 13) / 32],
                "turn": Double(tick % 32) / 32, "jump": tick == 18,
                "action": false, "reset": false, "encore": false,
            ]
            return ["time": tick, "value": input]
        }
        let take: Object = ["orbit": 1, "tickRate": 120, "ticks": controls.count, "controls": controls]
        let original = try JSONSerialization.data(withJSONObject: take)
        let file = downloads.appendingPathComponent("Analog.orbit")
        try original.write(to: file, options: .withoutOverwriting)
        try page.send("Page.setInterceptFileChooserDialog", ["enabled": true])
        try tap("Open replay")
        guard let root = try page.send("DOM.getDocument")["root"] as? Object,
              let document = root["nodeId"] as? Int,
              let field = try page.send("DOM.querySelector", [
                "nodeId": document, "selector": "input[type=file][accept*='.orbit']",
              ])["nodeId"] as? Int, field > 0 else { throw Failure("No Orbit replay picker") }
        try page.send("DOM.setFileInputFiles", ["nodeId": field, "files": [file.path]])
        try tap("Watch replay")
        try wait("Play")
        _ = try timeline { $0 == [3, 3] }
        try tap("Export")
        _ = try page.evaluate("""
            Object.defineProperty(navigator.clipboard, "writeText",
                {value: async value => { window.copiedReplay = value; }}); true
            """)
        try tap("Copy replay link")
        try wait("Replay link copied")
        let prefix = Site.address + "#take1."
        guard let link = try page.evaluate("window.copiedReplay") as? String,
              link.hasPrefix(prefix), link.hasSuffix(".0"),
              link.utf8.count <= Site.address.utf8.count + 16_384 else {
            throw Failure("No compact replay link")
        }
        let payload = link.dropFirst(prefix.count).dropLast(2)
            .replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        guard let bytes = Data(base64Encoded: payload), bytes.count < original.count,
              let packed = try JSONSerialization.jsonObject(with: bytes) as? Object,
              packed["orbit"] as? Int == 2 else { throw Failure("Expected a packed flight") }
        try bytes.write(to: downloads.appendingPathComponent("Packed.orbit"), options: .withoutOverwriting)
        guard try savedFlight() == profile else { throw Failure("Opening an analog file replaced Continue") }

        try page.open(downloads: downloads)
        try page.send("Page.addScriptToEvaluateOnNewDocument", ["source": BrowserMovie.observe])
        try size(390, 844, initial: true)
        try page.send("Page.navigate", ["url": link])
        try wait("Shared flight", timeout: 45)
        try tap("Watch replay")
        try wait("Play")
        try tap("Export")
        let output = downloads.appendingPathComponent("Flight.orbit")
        try download("Replay file", "Flight.orbit")
        let received = try Data(contentsOf: output)
        let decoded = try JSONSerialization.jsonObject(with: received)
        let unpacked = try JSONSerialization.data(withJSONObject: decoded, options: .sortedKeys)
        let expected = try JSONSerialization.data(withJSONObject: JSONSerialization.jsonObject(with: original),
                                                  options: .sortedKeys)
        guard unpacked == expected else {
            let index = zip(unpacked, expected).prefix { $0.0 == $0.1 }.count
            let a = String(decoding: expected.dropFirst(index).prefix(70), as: UTF8.self)
            let b = String(decoding: unpacked.dropFirst(index).prefix(70), as: UTF8.self)
            throw Failure("Analog replay link differed at byte \(index), expected \(a), got \(b)")
        }
        print("Orbit kept all \(controls.count) analog samples in \(link.utf8.count) URL bytes from \(original.count) bytes of JSON.")
        try movie()
        try joinFlight(at: String(link.dropLast()) + "120")
        try joinFlight(at: String(link.dropLast()) + "120", racing: true)
        try raceOpening()
    }

    /// An ordinary file starts at zero. The route and inspector values
    /// belong to the race, the original pilot's first action does not.
    private func raceOpening() throws {
        let idle: Object = ["move": [0, 0], "turn": 0, "jump": false, "action": false,
                            "reset": false, "encore": false]
        var trial = idle, setting = idle, charge = idle
        trial["countermelody"] = true
        setting["tune"] = ["property": "jumpSpeed", "value": 7, "planet": 0] as Object
        charge["action"] = true
        let controls: [Object] = [
            ["time": 0, "value": trial], ["time": 1, "value": setting],
            ["time": 2, "value": charge], ["time": 92, "value": idle]
        ]
        let take: Object = ["orbit": 1, "tickRate": 120, "ticks": 240, "controls": controls]
        let data = try JSONSerialization.data(withJSONObject: take)
        let encoded = data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
        try page.open(downloads: downloads)
        try size(390, 844, initial: true)
        try page.send("Page.navigate", ["url": Site.address + "#take1." + encoded + ".0"])
        try wait("Shared flight", timeout: 45)
        try tap("Race echo")
        try wait("MEADOW SPRING")
        try pause("Replay paused")
        try tap("Race again")
        try wait("MEADOW SPRING")
        try key("t", "KeyT", 84)
        try wait("Swap takes")
        try tap("Export")
        let file = downloads.appendingPathComponent("Flight.orbit")
        try FileManager.default.moveItem(at: file, to: downloads.appendingPathComponent("Received.orbit"))
        try download("Replay file", "Flight.orbit")
        let branch = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? Object
        let events = branch?["controls"] as? [Object] ?? []
        let values = events.compactMap { $0["value"] as? Object }
        guard values.count >= 2, values[0]["countermelody"] as? Bool == true,
              (values[1]["tune"] as? Object)?["value"] as? Int == 7,
              !values.contains(where: { $0["action"] as? Bool == true }) else {
            throw Failure("Race echo changed the route, lost the tuning or played the sender’s first action")
        }
        print("Orbit raced from tick zero with Meadow spring and Jump 7, without charging the original pilot’s spring.")
    }

    private func joinFlight(at url: String, racing: Bool = false) throws {
        // The saved jump is at tick 18. Enter one second in, during the
        // jump, without first watching a movie or advancing the playhead.
        try page.open(downloads: downloads)
        try size(320, 568, initial: true)
        try page.send("Page.navigate", ["url": url])
        try wait("Shared flight", timeout: 45)
        try wait("Watch from start")
        try wait("Race echo")
        if racing {
            try key("ArrowDown", "ArrowDown", 40)
            try key("ArrowDown", "ArrowDown", 40)
            try key("Enter", "Enter", 13)
        } else {
            try tap("Play here")
        }
        try wait("IN FLIGHT")
        if racing {
            try key("p", "KeyP", 80)
            try wait("Race again")
            try key("ArrowUp", "ArrowUp", 38)
            try key("Enter", "Enter", 13)
            try wait("IN FLIGHT")
        }
        // A recipient can steer the new take before returning to Theater.
        try tap("Switch")
        try wait("Repel")
        try key("t", "KeyT", 84)
        try wait("Swap takes")
        let branch = try timeline()
        guard branch[1] >= 1, branch[1] < 3 else { throw Failure("Joined the wrong frame at \(branch)") }
        if racing { try key("Enter", "Enter", 13) }
        else { try tap("Swap takes") }
        _ = try timeline { $0[1] == 3 }
        guard try page.evaluate("localStorage.getItem('orbit-lost-chord-log-v1@/game/') === null") as? Bool == true else {
            throw Failure("Joining a replay wrote the visitor's checkpoint")
        }
        print("Orbit joined a shared jump, branched at \(branch[1])s and retained the original three-second flight.")
    }

    private func movie() throws {
        let proof = BrowserMovie(page: page, downloads: downloads)
        // Pick a frame away from both ends. The recorder needs normal
        // speed even while the player is studying this jump in slow motion.
        try tap("Close")
        try wait("Play")
        for second in [2.0, 1.0] {
            try key("j", "KeyJ", 74)
            _ = try timeline { $0 == [second, 3] }
        }
        try tap("1×")
        try wait("¼×")
        try tap("+")
        func checkSelection() throws {
            try wait("Play")
            let position = try timeline()
            guard position == [1, 3], try text().contains("¼×") else {
                throw Failure("Movie changed the paused frame or playback speed at \(position)")
            }
        }

        try tap("Export")
        try tap("Movie")
        try proof.waitForAudio()
        try tap("Cancel")
        try checkSelection()
        try tap("Export")
        try tap("Movie")
        try wait("Save movie", timeout: 25)
        try proof.checkStop(2)
        try tap("Save movie")
        try proof.checkDownload()

        try tap("Close")
        try checkSelection()
        try tap("Export")
        // A context can still report running with a stopped audio clock.
        // The last buffer must time out, with no stale movie to download.
        _ = try page.evaluate("window.movieCheck.freeze = true")
        try tap("Movie")
        try wait("Recording was interrupted", timeout: 20)
        try wait("Movie from 1.0s to 3.0s")
        guard try page.evaluate("movieCheck.recovered") as? Bool == true,
              try !text().contains("Save movie") else { throw Failure("Stuck movie still offered for download") }
        try tap("Close")
        try checkSelection()
        try tap("Export")
        try tap("Movie")
        try proof.waitForAudio()
        try tap("Finish movie")
        try wait("Save movie")
        try proof.checkStop(4)
        try tap("Close")
        try checkSelection()
    }

    private func slider(_ name: String, _ number: Int, row: Int = 0) throws {
        let focused = try page.evaluate("""
            (() => {
                const slider = document.querySelectorAll('input[type=range]')[\(row)];
                slider?.focus();
                return document.activeElement === slider;
            })()
            """)
        guard focused as? Bool == true else { throw Failure("Missing inspector slider") }
        try key(name, name, number)
    }

    private func key(_ name: String, _ code: String, _ number: Int) throws {
        for type in ["rawKeyDown", "keyUp"] {
            try page.send("Input.dispatchKeyEvent", [
                "type": type, "key": name, "code": code, "windowsVirtualKeyCode": number,
            ])
        }
    }

    private func download(_ label: String, _ name: String) throws {
        try tap(label)
        let deadline = Date().addingTimeInterval(12)
        while !FileManager.default.fileExists(atPath: downloads.appendingPathComponent(name).path) {
            guard Date() < deadline else { throw Failure("Missing Orbit download \(name)") }
            Thread.sleep(forTimeInterval: 0.05)
        }
    }

    private func checkListing() throws {
        func draft() throws -> String {
            let deadline = Date().addingTimeInterval(10)
            repeat {
                if let text = try page.evaluate("document.querySelector('textarea')?.value") as? String,
                   !text.isEmpty { return text }
                Thread.sleep(forTimeInterval: 0.08)
            } while Date() < deadline
            throw Failure("Missing Gravity.swift draft")
        }
        try tap("Swift")
        let original = try draft()
        defer { _ = try? page.send("Emulation.setEmulatedMedia", ["features": []]) }
        for scheme in ["light", "dark"] {
            try page.send("Emulation.setEmulatedMedia", [
                "features": [["name": "prefers-color-scheme", "value": scheme]],
            ])
            try tap("Files")
            try tap("OpeningSettings.swift")
            try wait("Read only")
            // Measure a plain identifier, keyword and type against the actual
            // translucent layers of the listing and panel, in paint order.
            let ratios = try page.evaluate(#"""
                (() => {
                    if (!matchMedia('(prefers-color-scheme: \#(scheme))').matches) return [];
                    const spans = [...document.querySelectorAll('span')].filter(
                        s => !s.childElementCount && s.getBoundingClientRect().width);
                    const tokens = ['changes:', 'enum', 'FlightTuning'].map(
                        part => spans.find(s => s.textContent.includes(part)));
                    if (tokens.some(t => !t)) return [];
                    const colors = tokens.map(t => getComputedStyle(t).color);
                    if (new Set(colors).size !== 3) return [];
                    function over(bg, css) {
                        const [r,g,b,a=1] = css.match(/[\d.]+/g).map(Number);
                        return [r,g,b].map((v,i) => v*a + bg[i]*(1-a));
                    }
                    function luminance(rgb) {
                        const [r,g,b] = rgb.map(v => v/255).map(v =>
                            v <= 0.04045 ? v/12.92 : ((v+0.055)/1.055)**2.4);
                        return 0.2126*r + 0.7152*g + 0.0722*b;
                    }
                    const layers = [];
                    for (let e=tokens[0]; e; e=e.parentElement) layers.push(getComputedStyle(e).backgroundColor);
                    const bg = layers.reverse().reduce(over, [255,255,255]);
                    const base = luminance(bg) + 0.05;
                    return colors.map(c => {
                        const ink = luminance(over(bg,c)) + 0.05;
                        return Math.max(base, ink) / Math.min(base, ink);
                    });
                })()
                """#) as? [Double] ?? []
            guard ratios.count == 3, ratios.allSatisfy({ $0 >= 4.5 }) else {
                throw Failure("OpeningSettings.swift \(scheme) contrast for identifier, keyword and type: \(ratios)")
            }
            try tap("Gravity.swift")
            guard try draft() == original else { throw Failure("Browsing Swift changed the Gravity.swift draft") }
        }
        try tap("Done")
        try wait("Jump to Frost")
        print("Orbit checked read-only Swift contrast in light and dark mode and preserved the draft.")
    }

    /// Follow the same hints as a player. Each landing and interaction
    /// must show the expected body, prompt and number of restored voices.
    private func journey() throws -> String {
        func see(_ place: String, _ voices: Int, _ prompts: String...) throws {
            let end = Date().addingTimeInterval(30)
            repeat {
                let hud = try text()
                guard !hud.contains("Take over") else { throw Failure("The touch pilot entered Watch flight") }
                if hud.contains(place), hud.contains("♪ \(voices)/6"), hud.contains("Jump"),
                   let hint = prompts.first(where: hud.contains) {
                    print("Orbit touch \(place) \(voices)/6 • \(hint)")
                    return
                }
                Thread.sleep(forTimeInterval: 0.04)
            } while Date() < end
            throw Failure("Expected \(place) \(voices)/6 \(prompts), saw \(try text().prefix(12))")
        }

        try tap("Begin flight")
        try see("MEADOW", 1, "Jump to Frost")
        try settle(0.8)
        try tap("Jump")
        try see("FROST", 1, "Drag Move toward the bell")
        try settle(0.8)
        try hold("Move", grip: 12) {
            try see("FROST", 2, "Jump to Tide")
            guard try !text().contains("Move") else { throw Failure("Move stayed centered during a drag") }
        }
        try wait("Move")

        try settle(1)
        try tap("Jump")
        try see("TIDE", 2, "Walk to the beacon")
        try settle(0.85)
        try hold("Move") { try see("TIDE", 2, "Hold Pull to catch the pearl") }
        try checkLocalAction("Pull")
        try hold("Pull") { try see("TIDE", 3, "Jump to Ember") }
        try wait("Switch")
        let tide = try savedFlight()

        try settle(1)
        try tap("Jump")
        try see("EMBER", 3, "Walk into the glowing arch")
        try settle(1.25)
        try hold("Move") { try see("EMBER", 3, "Tap Flip to walk the ceiling") }
        try checkLocalAction("Flip")
        try settle(0.3)
        try tap("Flip")
        try see("EMBER", 3, "Walk the ceiling to the bell")
        try settle(0.75)
        try hold("Move") { try see("EMBER", 3, "Jump to drop back down") }
        try settle(0.7)
        try tap("Jump")
        try see("EMBER", 3, "Let go to face the beacon")
        try see("EMBER", 3, "Walk to the beacon")
        try hold("Move") { try see("EMBER", 4, "Jump to Chime") }

        try settle(0.9)
        try tap("Jump")
        try see("CHIME", 4, "Walk to the beacon")
        try settle(0.85)
        try hold("Move") { try see("CHIME", 4, "Wait for the bubble", "Tap Ring now") }
        try checkLocalAction("Ring")
        // The first visible pulse might be ending as we release the stick.
        // A missed press must wait for another pulse, just like the player.
        let ring = try center("Ring")
        for _ in 0..<3 {
            try see("CHIME", 4, "Tap Ring now")
            try tap(at: ring)
            try settle(0.2)
            if try text().contains("♪ 5/6") { break }
        }
        try see("CHIME", 5, "Jump to swing around Eclipse")
        try settle(0.9)
        try tap("Jump")
        try see("IN FLIGHT", 5, "Ride the curve")
        try see("IN FLIGHT", 6, "Glide home")
        try see("MEADOW", 6, "Carry the chord to the beacon")
        try settle(0.85)
        try hold("Move") { try see("MEADOW", 6, "The lost chord rings again", "The whole sky sings") }
        try wait("Dawn returns", timeout: 30)
        try wait("Six voices brought the sun back.")
        print("Orbit touch pilot reached dawn with all six voices.")

        let saved = try savedFlight()
        try tap("Explore")
        try wait("MEADOW")
        try pause()
        try tap("Return to Dawn")
        try wait("Dawn returns")
        guard try savedFlight() == saved else { throw Failure("Reopening Dawn changed Continue") }
        // The first item is Countermelody. Choose the adjacent ordinary Encore.
        try key("ArrowRight", "ArrowRight", 39)
        try key("Enter", "Enter", 13)
        try see("MEADOW", 1, "Jump to Frost")
        try pause()
        guard try !text().contains("Return to Dawn") else { throw Failure("Dawn remained available in Encore") }
        return tide
    }

    /// Orbit emits a stereo block every few simulation ticks. Count the
    /// duration of submitted audio so a slow renderer gets the same time
    /// to settle after landing as a fast one. No game clock or state hooks.
    private func settle(_ seconds: Double) throws {
        func elapsed() throws -> Double {
            guard let value = try page.evaluate("orbitCheck.seconds") as? Double else {
                throw Failure("Missing stereo clock")
            }
            return value
        }
        let target = try elapsed() + seconds
        let end = Date().addingTimeInterval(20)
        while try elapsed() < target {
            guard Date() < end else { throw Failure("Stereo clock stalled on \(try text().prefix(12))") }
            Thread.sleep(forTimeInterval: 0.04)
        }
    }

    private func hold(_ name: String, grip: Double = 0, until reached: () throws -> Void) throws {
        var point = try center(name)
        point[0] += grip
        try touch("touchStart", point)
        do {
            if grip != 0 {
                // Rest a thumb on the knob, then drag straight up from there.
                try settle(0.2)
                guard try text().contains("Move") else { throw Failure("Grabbing Move steered before dragging") }
            }
            if name == "Move" { try touch("touchMove", [point[0], point[1] - 54]) }
            try reached()
        } catch {
            try? touch("touchEnd")
            throw error
        }
        try touch("touchEnd")
    }

    private func refocusController(at launch: [Double]) throws {
        // Hold the bottom button in another window. Wait for actual device
        // polls so a slow renderer can't skip either the hold or the release.
        let ready = try page.evaluate("""
            (async () => {
                const button = {pressed:false};
                let polls = 0;
                Object.defineProperty(navigator, "getGamepads", {configurable:true, value:() => {
                    polls++;
                    return [{mapping:"standard", axes:[0,0,0,0], buttons:[button]}];
                }});
                async function sampled() {
                    const target = polls + 3;
                    for (let i = 0; polls < target && i < 100; i++) await new Promise(requestAnimationFrame);
                    return polls >= target;
                }
                if (!await sampled()) return false;
                window.dispatchEvent(new Event("blur"));
                button.pressed = true;
                window.dispatchEvent(new Event("focus"));
                if (!await sampled()) return false;
                button.pressed = false;
                return sampled();
            })()
            """)
        guard ready as? Bool == true else { throw Failure("Orbit stopped polling the controller on refocus") }
        guard try text().contains("Play"), try timeline() == launch else {
            throw Failure("A button held outside Orbit started playback on refocus")
        }
    }

    private func theaterControls(at launch: [Double]) throws {
        // The clock displays tenths. Compare a one-second seek against
        // the frame selected by tapping Last jump, including the duration.
        let nextSecond = (launch[0] * 10).rounded() + 10
        try key("l", "KeyL", 76)
        _ = try timeline { ($0[0] * 10).rounded() == nextSecond && $0[1] == launch[1] }
        try key("j", "KeyJ", 74)
        _ = try timeline { $0 == launch }

        // A fresh press after refocus should still give us one Play
        // edge, and Space should pause the same take partway through.
        do {
            defer { _ = try? page.evaluate("delete navigator.getGamepads") }
            try refocusController(at: launch)
            _ = try page.evaluate("navigator.getGamepads()[0].buttons[0].pressed = true")
            try wait("Pause")
            _ = try timeline { $0[0] > launch[0] }
            try key(" ", "Space", 32)
            try wait("Play")
        }
        let paused = try timeline()
        guard launch[0] < paused[0], paused[0] < paused[1], paused[1] == launch[1] else {
            throw Failure("Expected controller playback and Space to pause inside the original take, saw \(paused)")
        }

        try tap("Export")
        try wait("Replay file")
        try key("l", "KeyL", 76)
        try key("f", "KeyF", 70)
        try key("Escape", "Escape", 27)
        try wait("Last jump")
        guard try timeline() == paused else { throw Failure("Theater shortcuts changed the take during export") }
        try key("r", "KeyR", 82)
        _ = try timeline { $0 == launch }
        print("Orbit Theater checked J/L, gamepad Play, Space, Escape from Export and R to rewind.")
    }

    private func branch() throws {
        try pause()
        try tap("Theater")
        try wait("Last jump")
        let end = try timeline()
        guard end[0] == end[1], end[0] > 0 else { throw Failure("Theater did not open at the live frame") }
        guard try !text().contains("Race echo") else { throw Failure("No future to race at the live frame") }
        try tap("Last jump")
        let launch = try timeline { $0[0] < end[0] }
        try wait("Race echo")
        try theaterControls(at: launch)
        try tap("Play")
        try wait("Pause")
        _ = try timeline { $0[0] >= launch[0] + 0.4 }
        try tap("Pause")
        try wait("Play")
        let frozen = try timeline()
        guard launch[0] < frozen[0], frozen[0] < frozen[1], frozen[1] == end[1] else {
            throw Failure("Playback did not advance into the rewound jump")
        }
        let image = try picture()
        try touch("touchStart", [130, 320])
        try touch("touchMove", [195, 350])
        try touch("touchMove", [275, 410])
        // Finish the drag at rest. A fast flick can turn the following
        // tap into a request to stop kinetic scrolling in Chromium.
        Thread.sleep(forTimeInterval: 0.15)
        try touch("touchEnd")
        Thread.sleep(forTimeInterval: 0.35)
        guard try picture() != image, try timeline() == frozen else {
            throw Failure("The free camera must move without advancing the frozen take")
        }
        // Race alongside the original from inside the jump. Ordinary
        // Play here remains available and is exercised on the shared take.
        try wait("Play here")
        try tap("Race echo")
        try wait("IN FLIGHT")
        // Resume clears the live clock. Make a real input change and see
        // it take effect before pausing, even on a slow software renderer.
        try wait("Attract")
        try tap("Switch")
        try wait("Repel")
        try tap("Switch")
        try wait("Anchor")
        try pause()
        try tap("Theater")
        try wait("Swap takes")
        let branch = try timeline()
        guard branch[0] == branch[1], frozen[0] < branch[1], branch[1] < end[1] else {
            throw Failure("Expected a shorter race from \(frozen), got \(branch) for original \(end)")
        }
        guard try !text().contains("Race echo") else { throw Failure("Echo offered past the end of the new take") }
        try tap("Swap takes")
        _ = try timeline { $0 == [branch[0], end[1]] }
        try tap("Swap takes")
        _ = try timeline { $0 == branch }
        try tap("Back")
        try tap("Resume")
        try wait("Anchor")
        try wait("♪ 1/6")
        print("Orbit Theater raced the echo from \(frozen[0])s and swapped the \(branch[1])s take with the \(end[1])s original.")
    }

    private func size(_ width: Int, _ height: Int, initial: Bool = false) throws {
        try page.send("Emulation.setDeviceMetricsOverride", [
            "width": width, "height": height, "deviceScaleFactor": 1, "mobile": true,
        ])
        // CDP acknowledges the override before the old portrait surface
        // has necessarily been laid out again. Observe the actual canvas
        // before asking for the center of a button in the new orientation.
        if width > height && !initial {
            let ready = try page.evaluate("""
                (async () => {
                    let stable = 0;
                    for (let i=0; i<100; i++) {
                        await new Promise(requestAnimationFrame);
                        const ready = Array.from(document.querySelectorAll("canvas")).some(c => {
                            const r = c.getBoundingClientRect();
                            return r.width >= innerWidth * 0.9 && r.height >= innerHeight * 0.9 &&
                                r.width > r.height && c.width > c.height;
                        });
                        if (innerWidth == \(width) && innerHeight == \(height) && ready) {
                            if (++stable == 3) return true;
                        } else stable = 0;
                    }
                    return false;
                })()
                """)
            guard ready as? Bool == true else { throw Failure("The game did not resize to landscape") }
        }
    }

    private func checkLocalAction(_ label: String) throws {
        let hud = try text()
        guard hud.contains(label), !hud.contains("Switch") else {
            throw Failure("A local \(label) action must replace the gravity tool and its Switch button")
        }
    }

    private func text() throws -> [String] {
        let value = try page.evaluate("document.body?.innerText || ''") as? String ?? ""
        return value.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private func wait(_ label: String, timeout: TimeInterval = 15) throws {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if try text().contains(label) { return }
            Thread.sleep(forTimeInterval: 0.08)
        } while Date() < deadline
        throw Failure("Expected '\(label)', saw \(try text().prefix(12))")
    }

    private func timeline(_ ready: ([Double]) -> Bool = { _ in true }) throws -> [Double] {
        let deadline = Date().addingTimeInterval(5)
        repeat {
            let times: [Double] = try text().compactMap { $0.hasSuffix("s") ? Double($0.dropLast()) : nil }
            if times.count == 2 && ready(times) { return times }
            Thread.sleep(forTimeInterval: 0.05)
        } while Date() < deadline
        throw Failure("Unexpected Theater timeline \(try text().prefix(12))")
    }

    private func center(_ label: String) throws -> [Double] {
        let expression = """
            (async () => {
                let previous;
                for (let i=0; i<20; i++) {
                    await new Promise(requestAnimationFrame);
                    const el = Array.from(document.body.querySelectorAll('*')).find(
                        e => !e.childElementCount && e.innerText === '\(label)' && e.getBoundingClientRect().width);
                    if (!el) continue;
                    const r = el.getBoundingClientRect(), p = [r.x+r.width/2, r.y+r.height/2];
                    if (r.left < 0 || r.top < 0 || r.right > innerWidth || r.bottom > innerHeight) continue;
                    if (previous && Math.hypot(previous[0]-p[0], previous[1]-p[1]) < 1) return p;
                    previous = p;
                }
                return null;
            })()
            """
        guard let point = try page.evaluate(expression) as? [Double], point.count == 2 else {
            throw Failure("No hit target for \(label) on \(try text().prefix(12))")
        }
        return point
    }

    private func touch(_ kind: String, _ point: [Double] = []) throws {
        let points = point.isEmpty ? [] : [["x": point[0], "y": point[1], "id": 0]]
        try page.send("Input.dispatchTouchEvent", ["type": kind, "touchPoints": points])
    }

    private func tap(_ label: String) throws {
        try wait(label)
        try tap(at: center(label))
    }

    private func tap(at point: [Double]) throws {
        try touch("touchStart", point)
        Thread.sleep(forTimeInterval: 0.065)
        try touch("touchEnd")
    }

    private func pause(_ expected: String = "Flight paused") throws {
        // Center of the icon-only pause button at this portrait size.
        try tap(at: [347, 79])
        try wait(expected)
    }

    private func picture() throws -> String {
        let shot = try page.send("Page.captureScreenshot", [
            "format": "png", "clip": ["x": 65, "y": 200, "width": 260, "height": 360, "scale": 0.5],
        ])
        guard let png = shot["data"] as? String, png.count > 1500 else { throw Failure("Empty Theater image") }
        return png
    }

    private func checkFrameAndSound() throws {
        let snapshot = try page.evaluate("""
            (async () => ({...orbitCheck, saved:!!localStorage.getItem("orbit-lost-chord-log-v1@/game/")
                    && localStorage.getItem("orbit-lost-chord-log-v1") === null,
                storage:[...Object.keys(localStorage), ...Object.keys(sessionStorage), ...await caches.keys()],
                databases:await indexedDB.databases()}))()
            """)
        func owned(_ key: String) -> Bool {
            key.hasPrefix("com.LoganShire.Orbit-") || key.hasPrefix("orbit-lost-chord-")
        }
        func database(_ entry: Object) -> Bool {
            guard let name = entry["name"] as? String else { return false }
            // The WASI filesystem opens a shared IndexedDB keyed by bundle
            // identifier. Its name is not a valid app storage or cache key.
            if name == "isomer-files" {
                return entry["version"] as? Int == 1 && page.loaded.contains("runtime/file_system.js")
            }
            return owned(name)
        }
        guard let report = snapshot as? Object,
              let errors = report["errors"] as? [String], errors.isEmpty,
              let frames = report["frames"] as? Int, frames > 10,
              let draws = report["draws"] as? Int, draws > frames,
              let starts = report["starts"] as? Int, starts > 3,
              let queue = report["maxQueue"] as? Double, queue > 0, queue <= 0.200001,
              let peak = report["peak"] as? Double, peak > 0, peak < 1,
              report["saved"] as? Bool == true,
              let storage = report["storage"] as? [String], storage.allSatisfy(owned),
              let databases = report["databases"] as? [Object], databases.allSatisfy(database),
              page.loaded.isSuperset(of: ["index.html", "runtime/boot.js", "app.wasm", "ViewportHost.js"]) else {
            throw Failure("Orbit rendering, audio, storage or load failure: \(String(describing: snapshot).prefix(500))")
        }
        print("Orbit checked \(frames) GPU submissions, \(starts) stereo buffers, a peak queue of \(queue * 1000) ms and \(page.loaded.count) local resources.")
    }
}
