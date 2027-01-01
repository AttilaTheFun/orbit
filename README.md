# Orbit · The Lost Chord

Six worlds are singing out of tune. Step off the Meadow, follow the sound
and bring all six voices home. After the first flight, listen for the
overtones. Each changes what you hear on the next trip.

## Clone and run

Use Git and Swift 6.2 or later on macOS or Linux. The first SwiftPM build
needs access to GitHub for any dependencies missing from your cache.

```sh
git clone https://github.com/AttilaTheFun/orbit.git
cd orbit
swift test
swift run OrbitCLI --verify
```

The command-line player flies a guided route, rewinds the last jump and
checks that the ending matches. Look for `6 voices`, `0 falls` and
`rewind verified`. Linux supports the command-line player and tests.

On macOS 14 or later, start the game with `swift run Orbit`. You can also
open `Package.swift` in Xcode and run the **Orbit** scheme on your Mac.
After the build, you can play offline.

## Open the checkout in Shaker

In Shaker 0.75 on macOS, choose **File → Open…** and select the `orbit`
folder containing `Package.swift`. Under **Files**, open
`Sources/OrbitCLI/OrbitCLI.swift`. Add `print("Flight check")` just above
`try await OrbitCommandLine.run`. Shaker saves the file in your checkout.

Choose **OrbitCLI** in the toolbar, then **Project → Run**. Review the
files and dependencies. A native build can fetch dependencies and execute
their code. Choose **Trust, Build and Run Once** if you trust them.
Look for `Flight check` above the flight results. Remove the print line
to undo your edit.

Select **Orbit** to run the game. Both products use **OrbitLibrary**.
Choosing the library itself checks the build without starting a flight.

## Your first flight

Choose **Begin flight**. If you see **Continue**, choose **Flights → Begin
flight** to start on the Meadow. At **Jump to Frost**, click inside the
game and press **Space**, or tap **Jump**. Coast to Frost without steering.
After landing, walk to the beacon to hear the second voice.

- Move with WASD, turn with ← and → or drag to look. Keys 1–4 select
  Attract, Repel, Anchor and Tether. Hold F or the right mouse button
  to use the tool. R returns to a checkpoint and P pauses.
- On a touchscreen, move with the left stick and drag to look. Tap **Switch**
  to cycle through tools and press the named tool to use it.

## Try the jump again

After a jump, press **T** or choose **Pause → Theater**. Choose **Last jump**
or drag the timeline, then drag the scene to change the camera. **Back**
returns to the moment you opened Theater. **Play here** lets you fly from
the selected moment. After taking a different path, reopen Theater and
choose **Swap takes** to compare it with the original. In Theater,
press Return or down on the D-pad to switch between takes.

To see both paths at once, rewind at least half a second and pause.
Choose **Race echo**, press **E**, or press up on the controller’s D-pad.
Jump again and steer a little to one side. A pale blue pilot follows your
old flight as the paths separate. Watch for the time difference when you
both land on the next world. Try changing takeoff speed before you jump.
The echo follows the original inputs and fades at the end of the take.
It can’t ring bells or change your new recording.
Choose **Pause → Race again** to retry from the same frame. This replaces
your attempt. Export it first if you want to keep it.

## Share a flight

In **Theater → Export**, choose **Replay file**. Share the resulting
`.orbit` file offline. On the title screen, choose **Open replay** and
select the file.

**Copy replay link** in the browser uses the current player page, so
the recipient needs access to it. The link carries the flight and opens
at the playhead. Copy at the end to start at the beginning. Native builds
offer file sharing by default. If you host your own web player, set the
`OrbitPlayerURL` string in the app's `Info.plist` to its HTTPS address
without credentials, query or fragment to enable **Create replay link**.

Choose **Watch replay** to see the sender's flight, **Play here** to
take the controls at the shared moment, or **Race echo** to fly against
the sender. To challenge a friend, share at least half a second before
the end. Open **Theater → Swap takes** to compare your paths.
Use the arrow keys or D-pad to select an action on a shared flight.
Press Return or the bottom face button to choose it. Taking control
from the beginning keeps the sender’s route and opening settings.
You make the first move.

Replays contain only flight inputs. Watching, joining or racing a shared
flight leaves **Continue** untouched. At Dawn you can try **Countermelody**
without unlocking it in your own game. Export your take to keep it.

**Open replay** accepts flights up to five minutes long and files up to
1,000,000 bytes. If the URL fragment exceeds 16,384 characters, use a file.
For longer flights or larger files, **Replay file** keeps the full take for
[command-line replay](#replay-without-a-display) on Mac or Linux.

Replays record the resulting jumps without running your Swift. If a jump
overrides the inspector’s speed, use the same version of Orbit or a newer
one to play it. Older players reject these takes.

## Save a missed landing as a test

Jump toward Frost and hold right to overshoot it. In **Theater → Export**,
choose **Test first missed landing**, then **Save test**. Orbit searches
the current take from the start. It keeps your camera and playhead still.
The file includes just the inputs through the first miss and the expected
result. Try **Last jump → Play here** and jump again without steering.

From the standalone Orbit folder, check the saved file on Mac or Linux.

```sh
swift run OrbitCLI --check-landing Landing.orbit
swift run OrbitCLI --replay Landing.orbit
```

The check repeats the jump without a display, serializes a snapshot of the
approach and restores it in a second world with a manual clock. Both worlds
must agree at impact. Add `--expect-arrival` to require that a physics change
lets the original inputs reach the destination by the end of the take.
Changing the controls tests a different attempt.

For an existing replay, use
`swift run OrbitCLI --capture-landing Flight.orbit Landing.orbit`.

## Replay without a display

The SwiftUI app and the command-line player share the simulation in
`OrbitLibrary`. Record the guided flight to a new path, then replay it.

```sh
swift run OrbitCLI --record Dawn.orbit
swift run OrbitCLI --replay Dawn.orbit
```

On macOS, use `swift run OrbitCLI --replay Dawn.orbit --movie Dawn.mp4`
to render a short take or `swift run Orbit --benchmark` to measure a
guided flight in the game window.

## Build the apps with Bazel

The Swift package uses [Shaker v0.74.1](https://github.com/AttilaTheFun/shaker/tree/v0.74.1).
For browser builds, Bazel pairs that release with
[Isomer v0.88.1](https://github.com/AttilaTheFun/isomer/tree/v0.88.1)
for SwiftUI and Metal over WebGPU. The root `Package.resolved` locks the
SwiftPM dependencies. The Bazel build uses `MODULE.bazel` and the pins in
`third_party/swift_packages/`. You only need the Orbit checkout.

With Bazelisk and Xcode on a Mac, build the macOS 15 app and the iOS 17
simulator app for iPhone and iPad.

```sh
bazel build -c opt //apple:macos
bazel build -c opt --ios_multi_cpus=sim_arm64 //apple:ios
```

For the browser, build the complete site or serve it locally. The output
directory is `bazel-bin/web/site`. Its homepage links to `app/`, so the
same tree can be served at the root or under a directory such as `/orbit/`.
Use a browser with WebGPU and open the local URL printed by the server.

```sh
bazel build -c opt //web:site
bazel run -c opt //web:serve
bazel test -c opt //:OrbitLibraryTests //web:site_imports_test //web:website_tests
```

On Linux, the browser test uses Chrome for Testing or Chromium. It drives
touch, keyboard and gamepad controls, checks a complete flight and tests
replays exported from the browser app. Put the browser on your path or
pass `--test_env=CHROME` with `CHROME` set to its executable.

```sh
bazel test -c opt //web/tests:browser
```

## Change a jump

Choose **Edit → Swift** in the web game. Try **Air dash** and **Apply**,
then jump in midair. The change comes from
`Sources/OrbitLibrary/Abilities/Gravity.swift`. The browser compiler checks
both the boost and the optional lift function before applying an edit.
A rejected edit leaves the last working jump in play.

**Swift ZIP** exports the app, CLI, tests and license with your edits.
In Shaker on the web, choose **Project Options → Open Swift ZIP…** to
edit a copy of `Orbit-Swift.zip`. Export the updated ZIP to keep your
changes. For a native build, extract the ZIP into a new folder and
[open it in Shaker](#open-the-checkout-in-shaker), open `Package.swift`
in Xcode or use the Swift commands above.

A remix link contains your jump source and inspector settings. Leave
private code out of shared links.

## Credits and license

See [OrbitCredits.txt](OrbitCredits.txt) for the origins and licenses of
the game, artwork, models, sound, music and fonts. Orbit is distributed
under the [Apache License, Version 2.0](LICENSE).
