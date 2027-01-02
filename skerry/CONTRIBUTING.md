# Contributing to Skerry

Bug reports, fixes and clearer wording are all welcome. For a new feature or source, open an [issue](https://github.com/ariorostami/reddit-sign-in-popup-blocker/issues) first.

## Rules

1. **Never copy GPL or AGPL code.** Skerry is MIT-licensed. NewPipe, NewPipeExtractor, PipePipe, SponsorBlock's extension and most similar projects are not compatible with that. Don't paste, translate or closely follow their code, text, artwork or test files, and don't ask an AI tool to do it for you. Facts such as an API's addresses or a file format's fields are fine: write them up in your own words and make your own test data.
2. **Keep the rules in [docs/DESIGN.md](docs/DESIGN.md).** Above all: no YouTube stream addresses, no download without a recorded permission, no new outside service without consent, and no remote switches.
3. **No dependencies, analytics or tracking.** A change in what Skerry contacts or stores also changes [docs/PRIVACY.md](docs/PRIVACY.md).
4. **No dead ends.** Every control works, and every screen has its loading, empty, error and offline states. It also works with VoiceOver, at the largest text sizes and on iPad.

## Before you open a pull request

- `swift test --package-path Core` passes, and new core code has tests. CI runs it on Linux and builds and tests the app in simulators.
- If you touched a source, run the live tests too: `SKERRY_LIVE=1 swift test --package-path Core --filter SkerryLiveTests`. They need a network, and a service that is down isn't your fault.
- There are no compiler warnings.
- For a visible change, add screenshots in light and dark. Launch arguments such as `-SkerryDemo -SkerryScreen history -SkerryAppearance dark` open a screen with invented content.
- Write for users in short, specific sentences, in sentence case.

## Reporting a bug

Say what you did, what you expected and what happened, with the iOS version, the device, and a link to the item if there is one. Issues are public, so leave out API keys and your backup file.

By contributing you agree that your work is published under the [MIT licence](LICENSE).
