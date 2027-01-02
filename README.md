# QuotaBar

QuotaBar is a macOS menu bar app for checking how much of your Codex, Google Antigravity, Claude, and Grok subscription limits you have left. Each service has its own icon with the reported 5-hour and weekly percentages. Click an icon for reset countdowns and model-group details.

Click **Set monthly renewal day** in a service’s popover and choose the day from your bill. **Est. renewal** shows the next date, including today. Shorter months use their last day. Click the date to change it or choose **No monthly renewal** to clear it. This estimate is stored per service on this Mac. It does not read billing information or follow account changes automatically.

The app checks on launch and at most once a minute thereafter. It omits windows that the service does not report. If a refresh fails, a dot marks the last reading. For Antigravity, the menu bar shows the lowest remaining percentage per window across model groups. The popover lists the groups individually. Codex shows the account’s reported limits and lists separate model limits when Codex reports them.

## Build and open

You need macOS 14 or later and Xcode with Swift 6.2 or later. Clone or download this repository, then run these commands from its directory.

```sh
./build.sh
open .build/QuotaBar.app
```

QuotaBar runs in the menu bar. The Codex item uses the ChatGPT icon if the ChatGPT app is installed. The build also uses the Antigravity, Claude, and Grok Build icons when it finds those apps in Applications. Each provider has a built-in symbol for CLI-only setups.

To keep QuotaBar in Finder’s Applications folder, move the built app there. Double-click QuotaBar in Applications to reopen it, or run `open /Applications/QuotaBar.app`.

## Choose services

Click any usage meter, then click the gear to open Settings. Turn any service off to hide its icon and pause its usage checks. Your choices survive a restart. If you turn every service off, the QuotaBar settings icon remains available in the menu bar.

## Connect your services

QuotaBar uses each provider's signed-in CLI session. Set up whichever services you want to track.

| Service | Setup |
| --- | --- |
| Codex | Install ChatGPT for macOS and sign in, or install the Codex CLI and run `codex login`. [Codex app server](https://learn.chatgpt.com/docs/app-server) |
| Antigravity | Install the CLI with `brew install --cask antigravity-cli`, then run `agy login`. [Antigravity usage command](https://antigravity.google/docs/cli/commands/usage/) |
| Claude | Use Claude Desktop’s Code tab or Claude Code 2.1.235 or later. QuotaBar also finds the copy bundled with Claude Desktop. Desktop sign-in may leave the CLI signed out. Run `claude auth login` with your subscription account, using the full path to the bundled executable if needed. [Claude Code setup](https://code.claude.com/docs/en/quickstart) |
| Grok | Install the Grok Build CLI with `brew install --cask grok-build` and run `grok login`. QuotaBar reads the shared weekly allowance through `grok usage --json` when the CLI reports it. [Grok Build CLI setup](https://docs.grok.com/build/overview) |

To check the provider connections from Terminal, run `.build/QuotaBar.app/Contents/MacOS/QuotaBar --check`. Run `swift test` to exercise the parsers with fictional quota data.

## Privacy

Provider CLIs handle authentication. QuotaBar reads their limit reports in memory and keeps the current figures there while it runs. It has no analytics backend.
