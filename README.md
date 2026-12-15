<p align="center">
  <img src="App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png" alt="Terpy app icon" width="140">
</p>

<h1 align="center">Terpy</h1>

<p align="center">
  A native SwiftUI iPhone app that controls <em>your own</em> Puffco over Bluetooth.<br>
  Precise heat profiles, temperature ramps, lighting, session stats, and a few games.
</p>

<p align="center">
  <a href="https://github.com/cemincey/terpy/actions/workflows/ci.yml"><img src="https://github.com/cemincey/terpy/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/Swift-6-orange" alt="Swift 6">
  <img src="https://img.shields.io/badge/iOS-26%2B-blue" alt="iOS 26+">
  <img src="https://img.shields.io/badge/dependencies-none-brightgreen" alt="No third-party dependencies">
</p>

---

## What it does

Terpy is a personal, sideloaded app. It talks to a Puffco directly over Bluetooth LE: no account, no server, no analytics. Everything stays on the phone.

| Tab | What you get |
| --- | --- |
| **Dab** | A live dial for temperature and time, hold-to-start, boost, and ±5 °F / ±10 s nudges while a cycle runs. A live activity and widgets keep the cycle visible with the phone locked. |
| **Profiles** | Edit all four device slots in place. Build custom temperature ramps with a curve editor and share them. Control the lantern lighting, with moods and per-phase looks. |
| **Stats** | Every cycle is recorded: temperature curve, draws, battery used, score. A coach names the one thing costing you the most, you can compare two profiles, and you can race your own best cycle as a ghost. |
| **Play** | 1v1 faceoffs against bots, and a small in-app arcade that runs on in-app currency only. No real money, ever. |

Also: cleaning and parts reminders, a warm Q-tip assist, a chamber check that grades a cycle, backup and restore, and **nine themes** built on one token engine (Glassware, Soft Clay, Tagged, Sage, Grandaddy Purp, Alchemy, Signal, Foundry, Vellum). The dither and engraving art is procedural or public domain; there is no AI-generated imagery.

## Safety first

The device is yours and the heater is real, so the rules are written into code and tests, not just docs:

- **Terpy never starts heat on its own.** Every cycle begins with a deliberate tap-and-hold, or the button on the device. Not at launch, not in the background, not from a widget.
- **Every temperature and time is clamped** to the connected device's limits and your own never-exceed cap before it is written.
- **Factory reset, heater tuning and firmware update paths are blocked.** Raw frames are validated, and the advanced console is locked behind a typed confirmation on every launch.
- **Writes are verified.** Each value is read back after it is set, and slot edits are backed up first with a rollback offer.

The full list lives in [`docs/spec/01-core.md`](docs/spec/01-core.md) §12 and is exercised by the test suite.

## How it is built

```
App/                     SwiftUI app: screens, stores, theme engine, CoreBluetooth transport
Extensions/              Widgets, Live Activities, Control Center control, App Intents
Packages/TerpyKit/       The core: protocol codecs, session state machine, safety policy,
                         profiles, ramps, lighting, stats, economy. Foundation-only.
UITests/                 Screenshot harness
scripts/                 Design-contract gates (spacing, haptics, contrast) and tooling
```

- **TerpyKit is the testable core.** It has no UIKit and no CoreBluetooth, and reaches hardware only through a `PuffcoTransport` protocol, so the whole device layer runs against a mock on Windows, Linux and macOS.
- **Swift 6 strict concurrency.** `DeviceSession` is an actor and stores are `@MainActor`.
- **The Xcode project is generated** by [XcodeGen](https://github.com/yonaskolb/XcodeGen) from [`project.yml`](project.yml). There is no checked-in `.xcodeproj`.
- **Windows-first development.** All macOS work happens in GitHub Actions.

## Build and test

Run the core test suite on any platform with a Swift 6 toolchain:

```sh
cd Packages/TerpyKit
swift test
```

The app itself builds in CI (`Unsigned IPA` workflow, macOS runner). To run it on an iPhone you need your own device key and a free Apple ID; see [`docs/SIDELOAD.md`](docs/SIDELOAD.md). The device key is read from a git-ignored `Config/Secrets.xcconfig` (template: [`Config/Secrets.example.xcconfig`](Config/Secrets.example.xcconfig)) and is never committed. Because this repository is public, CI uploads the IPA only as an encrypted artifact.

## Documentation

Start at [`docs/README.md`](docs/README.md). The short version:

- [`CHANGELOG.md`](CHANGELOG.md): what changed in each release
- [`docs/spec/`](docs/spec): the product and engineering specification
- [`docs/PROTOCOL_NOTES.md`](docs/PROTOCOL_NOTES.md) and [`docs/research/`](docs/research): how the Puffco BLE protocol behaves, and how other apps use it
- [`docs/THEMES.md`](docs/THEMES.md): the theme engine and every palette, with contrast records
- [`docs/DECISIONS.md`](docs/DECISIONS.md): the log of design and engineering decisions

## Status

Terpy is at **v3.1.0**. It runs on the author's own Puffco Proxy; other models are detected and badged *Untested*. Anything not yet confirmed on real hardware is marked `[UNCONFIRMED]` in the docs rather than assumed.

## Disclaimer

Terpy is an independent personal project. It is **not affiliated with, endorsed by, or supported by Puffco**. "Puffco" and "Proxy" are trademarks of their owners and are used here only to describe compatibility. You use it at your own risk, on a device you own. For adults of legal age only.

## License

[MIT](LICENSE). The bundled bot photos are credited in `App/Resources/Faceoff/Photos/BotPhotoCredits.json` and keep their own licenses.
