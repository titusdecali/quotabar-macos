# QuotaBar

QuotaBar is a macOS menu bar app for checking how much of your Codex, Google Antigravity, and Claude subscription limits you have left. Each service has its own icon with the reported 5-hour and weekly percentages. Click an icon for reset times and model-group details.

The app checks on launch and once a minute thereafter. It omits windows that the service does not report. If a refresh fails, a dot marks the last reading. For Antigravity, the menu bar shows the lowest remaining percentage per window across model groups. The popover lists the groups individually.

## Build and open

You need macOS 14 or later and Xcode with Swift 6.2 or later. Clone or download this repository, then run these commands from its directory.

```sh
./build.sh
open .build/QuotaBar.app
```

QuotaBar runs in the menu bar. The Codex item uses the ChatGPT icon if the ChatGPT app is installed. The build also uses the Antigravity and Claude icons when it finds those apps in Applications. Each provider has a built-in symbol for CLI-only setups.

## Connect your services

QuotaBar uses each provider's signed-in CLI session. Set up whichever services you want to track.

| Service | Setup |
| --- | --- |
| Codex | Install ChatGPT for macOS and sign in, or install the Codex CLI and run `codex login`. [Codex app server](https://learn.chatgpt.com/docs/app-server) |
| Antigravity | Install the CLI with `brew install --cask antigravity-cli`, then run `agy login`. [Antigravity usage command](https://antigravity.google/docs/cli/commands/usage/) |
| Claude | Install Claude Code 2.1.235 or later, then run `claude auth login` with a Claude subscription. [Claude Code setup](https://code.claude.com/docs/en/quickstart) |

To check the provider connections from Terminal, run `.build/QuotaBar.app/Contents/MacOS/QuotaBar --check`. Run `swift test` to exercise the parsers with fictional quota data.

## Privacy

Provider CLIs handle authentication. QuotaBar reads their limit reports in memory and keeps the current figures there while it runs. It has no analytics backend.
