# Script history and menu actions

A Custom Script monitor can show up to eight buttons above its history. Each click runs a separate local Bash file. The monitor still runs on its usual schedule. Existing monitors work without any changes.

<img src="images/script-actions.png" width="336" alt="GitHub Actions runs for uv with buttons to open a failure and copy a run link">

## Show a history of recent events

Since HyperTray 1.1.0, a scheduled script can include a summary in `menu.text` and an ordered list in `menu.items`. Either can appear alone. The menu bar still shows the top-level `text` and `icon`. History works without any buttons.

<img src="images/script-history.png" width="336" alt="Three GitHub Actions runs with branch names, statuses and start times">

```json
{
  "menu": {
    "items": [
      {
        "detail": "main",
        "icon": "clock",
        "timestamp": "2026-12-19T20:07:01Z",
        "title": "#57802 · Running"
      },
      {
        "detail": "charlie/pep440-max-order",
        "icon": "circle-check",
        "timestamp": "2026-12-19T20:01:44Z",
        "title": "#57801 · Passed"
      },
      {
        "detail": "charlie/wsl1-cache-hardlinks",
        "icon": "circle-check",
        "timestamp": "2026-12-19T20:00:50Z",
        "title": "#57800 · Passed"
      }
    ],
    "text": "Latest workflow runs"
  },
  "text": "Running"
}
```

Each run replaces the previous list. Return up to 30 rows in the order you want them shown. HyperTray skips blank titles. It does not collect, sort or append events for you. The summary is limited to 600 characters and five visible lines.

| Item field | Meaning |
| --- | --- |
| `title` | Required string, up to 100 characters. |
| `detail` | Optional second line, up to 240 characters. |
| `icon` | Optional Lucide name in kebab-case. |
| `timestamp` | Optional ISO 8601 date and time with zone. Fractional seconds are accepted. Times less than seven days away appear relative to when the menu opened. Older entries show a calendar date. Invalid timestamps leave the time label blank. |

For a persistent log, open **Community Plugins** in HyperTray 1.3 or later and install [Disk history](https://hypertray.app/plugins/#history). To customize the script yourself, copy [disk-history.sh](../examples/disk-history.sh) into a private writable folder, choose it as the monitor and set a 30-second interval. Each run adds a free-space reading at the top and keeps the latest five in `disk-history.tsv` beside the script. Reopen the menu after the next check to see a second reading. Delete that file to reset the history. Use a JSON encoder for arbitrary log messages or filenames.

## Follow CI without keeping a browser tab open

The screenshots show real runs of the [uv CI workflow](https://github.com/astral-sh/uv/actions). The latest state appears in your menu bar. Click it to compare branches and see when each run started.

For a ready-made monitor with both buttons, sign in with `gh auth login`, open **Community Plugins** and select [GitHub Actions](https://hypertray.app/plugins/#ci). Enter the repository and workflow filename, review the files and choose **Install & Run**. To customize the scripts, use the manual setup below.

1. Install GitHub CLI, sign in with `gh auth login` and copy the [three Bash files](../examples/github-actions/) to a folder you control.
2. Select `status.sh` as the monitor. Set a 60-second interval and name it `astral-sh/uv · CI`. The monitor reads the three latest runs from GitHub with `gh run list`. It needs no local history file.
3. Bind `failed` to `failed.sh` and `copy` to `copy.sh` under **Menu actions** or use the configuration fragment below. Replace the folder with your own absolute path.

```json
{
  "scriptPath": "/Users/you/HyperTrayScripts/ci/status.sh",
  "scriptActions": {
    "failed": "/Users/you/HyperTrayScripts/ci/failed.sh",
    "copy": "/Users/you/HyperTrayScripts/ci/copy.sh"
  }
}
```

**Open latest failed run** opens the most recent failure in your browser, even if it is older than the three visible rows. **Copy latest run link** puts the newest run URL on your clipboard, regardless of status. Both query GitHub again when clicked. Neither changes the repository.

For your own project, run `gh workflow list -R OWNER/REPO` and change `repo` and `workflow` in all three files. The scripts look for `gh` in the standard Homebrew directories and on PATH.

## Add a button

Save the following files together in a folder you control, such as `~/HyperTrayScripts`. The first file runs on a timer. The second runs only when clicked.

**status.sh**

```bash
#!/bin/bash
cat <<'JSON'
{
  "text": "Mac",
  "menu": {
    "text": "Local storage",
    "actions": [{"id": "disk", "title": "Check free space"}],
    "items": [{"title": "Startup disk", "detail": "/"}]
  }
}
JSON
```

**disk.sh**

```bash
#!/bin/bash
set -eo pipefail
free=$(/bin/df -h / | /usr/bin/awk 'NR == 2 { print $4 }')
if [[ -z "$free" ]]; then
    echo "No disk information available" >&2
    exit 1
fi
printf 'status: %s available on /\n' "$free"
```

1. Create a **Custom Script** monitor and choose `status.sh` as its script path.
2. In **Menu actions**, enter `disk`, click **Choose script…**, and select `disk.sh`. Save.
3. Click **Mac** in the menu bar, then **Check free space**. A green check and the available space should appear on the button.

For file-based setup, add the following field to the existing monitor object in `automations.json`. Replace the example path with an absolute path on your Mac. Keep the rest of the object and its ID intact.

```json
"scriptActions": {
  "disk": "/Users/you/HyperTrayScripts/disk.sh"
}
```

## What HyperTray accepts

| Source | Rules |
| --- | --- |
| Scheduled monitor | Print one JSON object up to 1 MiB within five seconds. Supply at least `text` or `icon`. |
| `menu.actions` | Optional array, independent of `menu.text` and `menu.items`. HyperTray takes the first eight valid distinct IDs in order, then hides unbound IDs. Malformed buttons are skipped. |
| `id` | Case-sensitive, 1–64 ASCII letters, digits, hyphens or underscores. The first valid occurrence wins. Use a stable ID for the same operation. |
| `title` | Required nonempty label, trimmed and limited to 60 characters. Long labels fit on one line with an ellipsis. |
| `scriptActions` | Per-monitor dictionary in the saved configuration. Each ID maps to one trusted file. Paths, arguments and commands in monitor output cannot override it. |

HyperTray starts `/bin/bash --` with that file as a single argument and no interactive input. The file need not be executable. Use absolute paths inside scripts or resolve sibling files relative to `$0`. The working directory and environment can differ from Terminal.

Both scripts run with your account’s permissions. The binding trusts a path, including later edits to that file. Before starting an action, HyperTray checks for a regular file and rejects a symlink at the final path component. This check does not pin the file contents or prevent replacement before Bash opens it. Keep the file and its parent directories under your control. Only bind actions you are comfortable running from this monitor. Anyone who controls its output can change labels and choose among its configured IDs.

## Results and limits

| Action outcome | What appears |
| --- | --- |
| Running | An hourglass and **Running…**. Repeat clicks on that ID are ignored. Other IDs can run concurrently. |
| Exit 0 | A green check and **Success**. To supply a message, begin the first stdout line with the exact prefix `status:` and a nonempty message. |
| Nonzero exit | The exit code and a short stderr excerpt, even if stdout says `status: OK`. |
| Timeout | **Command timed out.** HyperTray kills the process group after five seconds. Avoid starting background jobs that outlive the script. |
| File missing or invalid | A local file error. Check the binding and read permissions. |

HyperTray drains stdout and stderr together. It retains the first 1 KiB of action stdout and the last 2 KiB of stderr in memory. Extra action output does not turn a successful exit into a failure. The success message is capped at 80 characters. Errors use up to 100 characters, keeping both ends of a long diagnostic. Hover over the row to read the bounded message if it does not fit. Keep secrets out of status lines and stderr.

Use plain text. HyperTray removes ANSI color sequences, replaces control and bidirectional formatting characters with spaces, and limits unusually long Unicode character sequences. Invalid UTF-8 bytes can appear as replacement characters.

Reopening the menu preserves results by monitor and action ID, even if the order changes. A retry replaces the old result. A completed result is cleared when its ID disappears. Removing a button from the output prevents new clicks but allows an existing run to finish. Changing the monitor configuration, pausing it or deleting it cancels its actions. On normal quit HyperTray cancels outstanding actions and waits for their workers to stop. History comes from the next scheduled monitor output. A button cannot inject new menu rows through stdout.

## Troubleshooting

- **No button.** Run `/bin/bash -- "$HOME/HyperTrayScripts/status.sh"` in Terminal. Check the JSON, the exact ID and its saved binding. Reopen the menu after the next check.
- **Success without a message.** Print `status:` before any other output. A blank status or an ordinary log line produces the default success label.
- **Invalid output.** The scheduled script must print JSON. Send its diagnostics to stderr. Action scripts can print plain text.
- **The report opens but the menu closes.** Opening another app can dismiss a macOS menu. Reopen it to see the result.

## Try the demo

Copy the [example scripts](../examples/menu-actions/) into a dedicated writable folder. Create a **Custom Script** monitor for `status.sh`, set a 30-second interval and bind any of these IDs to the matching files under **Menu actions**. Save and click **Demo** in the menu bar.

| ID | File | What to expect |
| --- | --- | --- |
| `report` | `report.sh` | Writes `report.html` beside the script and opens it in your default HTML viewer. |
| `disk` | `disk.sh` | Shows free disk space on the button. |
| `toggle` | `toggle.sh` | Creates or removes the local `demo-mode` flag. Open the report again to see the new state. |
| `stamp` | `stamp.sh` | After a second, updates `last-run`. Reopen the menu after the next check to see the timestamp. |
| `timeout` | `timeout.sh` | Sleeps for eight seconds. HyperTray stops it after five. |
| `fail` | `fail.sh` | Shows exit 7 and “Demo error”. |
