# PromptLibrary

PromptLibrary is a local Flutter application for storing prompts and reusable text on macOS and iPhone. Search your library, copy exact text, and move entries between devices using portable files.

The project is in development. Cross-device portability acceptance in the agreed scope is closed in [issue #1](https://github.com/hawkxdev/prompt-library/issues/1); the [known limitations](docs/known-limitations.md) describe product boundaries and unverified surfaces.

## Who it is for

PromptLibrary is for people who keep recurring instructions, writing templates and other text they need to find and copy quickly. Entries stay in a local library; JSON backups and Markdown exports provide file-based portability.

## Requirements and system behavior

The transfer feature connects user workflows, data rules and acceptance criteria:

- [Data contract](docs/data/library-document-format.md): entries, categories, tags and their relationships, exact-text preservation and validation rules.
- [Transfer workflow](docs/architecture/library-transfer.md): import review, duplicate and conflict handling, verified backups and atomic library replacement.
- [Acceptance criteria](docs/testing/library-portability.md): automated, native and live scenarios, with explicit verification boundaries.

The agreed cross-device portability acceptance round is closed in [issue #1](https://github.com/hawkxdev/prompt-library/issues/1); unverified surfaces remain listed in [known limitations](docs/known-limitations.md).

## Features

- Create and edit entries with categories, tags, favorites and reversible archiving.
- Search and filter the library, then copy an entry without changing its text.
- Open compact keyboard search on macOS with a configurable global shortcut.
- Copy with one tap on iPhone; open details, edit entries or use system sharing.
- Order active prompt lists by most recent copy first and record local usage aggregates and a copy event log without logging prompt bodies.
- Export the whole library as JSON or readable Markdown, restore a JSON backup, import Raycast snippets with a review of each row, and replace the library from a local Markdown prompt folder on macOS.

The [application guide](src/README.md) describes controls, platform behavior and verification limits. iPad is a compatibility target; an optimized iPad interface is not claimed. App Store, TestFlight and notarized distribution are not provided by the current acceptance record.

## Interface preview

The macOS interface combines search, categories, tags and entry details, with a separate transfer screen. The iPhone interface separates the searchable list from entry details. Select a preview to open the full-size capture.

| macOS library | macOS transfer |
|---|---|
| [![macOS library](docs/media/macos-library.jpg)](docs/media/macos-library.jpg) | [![macOS transfer](docs/media/macos-transfer.jpg)](docs/media/macos-transfer.jpg) |

| iPhone library | iPhone details |
|---|---|
| [![iPhone library](docs/media/iphone-library-preview.svg)](docs/media/iphone-library.jpg) | [![iPhone details](docs/media/iphone-detail-preview.svg)](docs/media/iphone-detail.jpg) |

These are real Debug captures from macOS and an iPhone 17 simulator running iOS 26.5, using synthetic entries in an in-memory diagnostic library. They illustrate the interface; they do not certify physical iPhone behavior, live cross-device acceptance or distribution.

## Development setup

Development requires macOS, Xcode and Flutter with the Apple platform components. See the [application guide](src/README.md#prerequisites) for the recorded toolchain versions and the [development guide](docs/development.md) for the command environment. From an existing checkout, run Flutter commands inside `src/` with the environment filter required by [AGENTS.md](AGENTS.md#commands-and-evidence):

```bash
cd src
flutter pub get
flutter run -d macos
```

Normal application runs use a persistent library. Experiments that replace data must use synthetic temporary databases or explicitly authorized, verified backups. See the [transfer contract](docs/data/library-document-format.md) before changing import or restore behavior.

## Verification

Run the Python tooling checks from the repository root:

```bash
python3 -m unittest discover -s tests -v
```

Run formatting, analysis and Flutter tests from `src/`, applying the same environment filter:

```bash
dart format --output=none --set-exit-if-changed lib test integration_test
flutter analyze
flutter test
```

Native tests, builds and live device checks follow the assigned scope. Their commands and limits are described in the [application guide](src/README.md#quality-checks) and [project instructions](AGENTS.md). A passing Dart suite does not establish native dialog behavior or physical device acceptance.

## Repository guide

| Path | Purpose |
|---|---|
| `src/` | Complete Flutter package, tests and Apple targets |
| `tests/` | Python checks for repository utilities |
| `scripts/` | Project utilities |
| `specs/` | Requirements navigation and active work |
| `docs/` | Architecture, data contracts and verification evidence |
| `.agents/skills/project-development/` | Public project development procedure |
| `.agents/skills/library-portability/` | Public transfer contract and verification procedure |

Start with [AGENTS.md](AGENTS.md), the [documentation index](docs/knowledge-index.md) and [requirements navigation](specs/README.md) before making changes. Public project skills use these repository sources; private operational context is not a contribution prerequisite. Write all project artifacts in English. Internal planning, review, research and accounting archives are excluded from the shared documentation.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for bug reports, focused changes and local checks. Use synthetic examples in issues and attachments; real libraries remain private.

## Data and platform limits

The library is stored locally. Exported JSON and Markdown are unencrypted and contain library text; protect them accordingly. Transfer documents are limited to 32 MiB. Cloud synchronization and integration with third-party storage providers are not implemented; native file flows determine available destinations. macOS VoiceOver during transfer, live macOS Markdown folder import on real data, physical iPad, iOS 15 and distribution remain unverified. See [known limitations](docs/known-limitations.md) and the [verification contract](docs/testing/library-portability.md).

## License

PromptLibrary is licensed under the [MIT License](LICENSE). Third-party dependencies and components retain their own licenses and copyright notices.
