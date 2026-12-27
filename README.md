# HyperTray

**Put the things you check often in your Mac’s menu bar.**

See whether your USB gear is connected, whether a server is reachable, or whatever your shell script reports. Each monitor gets its own spot in the menu bar.

[![Build](https://github.com/HyperTray/hypertray/actions/workflows/build.yml/badge.svg)](https://github.com/HyperTray/hypertray/actions/workflows/build.yml)
[![Apple silicon only · macOS 13+](https://img.shields.io/badge/Apple_silicon_only-macOS_13%2B-111827)](https://hypertray.app/)
[![MIT license](https://img.shields.io/badge/license-MIT-2563eb)](LICENSE)

![HyperTray showing six example automations and the monitor picker](docs/images/hypertray.png)

![HyperTray items in the menu bar showing a webcam, the weather, and a focus timer](docs/images/menu-bar.png)

## What it can monitor

| Monitor | What you see |
| --- | --- |
| USB | Whether selected devices are connected |
| Ping | Whether a host responds, plus latency and recent history |
| Website | Whether up to six HTTP or HTTPS URLs are up, plus recent availability |
| Script | Text or an icon from a shell script, on a schedule |

A script can print `{"text":"21 °C","icon":"cloud-sun"}` to show the weather. Text is limited to 10 characters and icons use [Lucide](https://lucide.dev/icons/) names. Scripts run locally with your account’s permissions.

Add a `menu` object to show more when someone clicks the item. For example:

```json
{
  "icon": "list",
  "text": "3 runs",
  "menu": {
    "text": "Recent backup activity",
    "items": [
      { "title": "Backup finished", "detail": "11:42 · Mac mini", "icon": "check" }
    ]
  }
}
```

`menu.text` and `menu.items` are optional. Each row has a `title` and optional `detail`, `icon`, and ISO 8601 `timestamp`. Recent timestamps appear as relative time, and older timestamps appear as a date. The menu displays up to 30 rows in the order supplied. The menu bar still uses the top-level `text` and `icon`.

HyperTray displays the rows from the latest run. To keep a log across runs, save the samples in your script and include them in each response. The [disk history example](examples/disk-history.sh) keeps the last five readings. See [history fields and timestamps](docs/script-menu-actions.md#show-a-history-of-recent-events).

### Script menu actions

Try the [GitHub Actions monitor](docs/script-menu-actions.md#follow-ci-without-keeping-a-browser-tab-open) to compare recent builds, open the last failure or copy a run URL.

To put a button above the history, include its ID and label in the monitor’s output. Buttons also work without history.

```json
{"text":"Demo","menu":{"actions":[{"id":"stamp","title":"Record current time"}]}}
```

In **Custom Script → Menu actions**, enter `stamp`, click **Choose script…**, select a trusted Bash file and save. Alternatively, add this field to that monitor in `automations.json`, using your own absolute path:

```json
"scriptActions": {"stamp": "/Users/you/HyperTrayScripts/stamp.sh"}
```

Only configured IDs appear. A click runs the selected file with Bash. Use files you trust and keep them in a directory you control. The button shows progress, success or a short error. For a custom success message, print `status: Backup complete` on the first line and exit with code 0.

See the [setup guide, output limits and troubleshooting](docs/script-menu-actions.md) or [try six working examples](docs/script-menu-actions.md#try-the-demo).

## Get HyperTray

The prebuilt download requires **an Apple silicon Mac (arm64) and macOS 13 or later**. It won’t run on Intel Macs.

[Download the DMG](https://hypertray.app/), open it, and drag HyperTray to Applications. Launch HyperTray from Applications.

To build from source with Xcode command line tools and Swift 5.9 or later:

```sh
./scripts/build-app.sh
open .build-app/HyperTray.app
```

## Configure it

Create monitors in the app or edit `~/Library/Application Support/HyperTray/automations.json`. HyperTray reloads valid edits automatically. **Copy setup prompt** gives Codex, Claude Code, or another assistant the file path and format so you can set up a monitor from your terminal.

Settings stay on your Mac. HyperTray has no account or analytics. Monitors use the network for the hosts you configure, and update checks use GitHub Releases.

## Credits

Made by [Alik Khilazhev](https://alikhil.dev/). Logo by [Lucy Skyce](https://www.behance.net/lucyskyce). AI tools were used during development.

[Website](https://hypertray.app/) · [MIT license](LICENSE) · [Third-party notices](THIRD-PARTY-NOTICES.md) · [Release guide](PUBLISHING.md)
