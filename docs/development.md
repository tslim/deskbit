# Deskbit developer guide

[Install Deskbit](../README.md#installation) before you use the command-line examples. Run build and test commands from the repository root.

## Build and test

```sh
brew install pkgconf lzo zstd
scripts/test.sh -Xswiftc -strict-concurrency=complete
node --test Tests/Pi/deskbit.test.mjs
Tests/Superego/test.sh
scripts/build.sh
codesign --verify --deep --strict .build/Deskbit.app
```

Use Node.js 24 or later for the Pi tests. The Superego tests run the app’s extension checker and scripted test daemon in a disposable home. They require `/Applications/Superego.app` (tested with 0.22.0). The Swift test script loads the testing macros for the command line tools. The Swift scripts require LZO and libzstd 1.4.0 or newer. The build script bundles both libraries and their licenses, updates the library paths, and signs the app locally.

To test a build without installing it, quit the installed copy first. Then run `open .build/Deskbit.app`. Both copies use the same preferences. If live updates are on, the test build can reconnect to your saved MiniToo. Use the installed copy for **Launch at Login** because a clean build can remove `.build`.

## Verify the widget

The [widget build script](../scripts/build-widget.sh) compiles the WidgetKit extension with the macOS SDK, copies its artwork, and signs it before the app. The extension must start through `_NSExtensionMain`. A binary that starts directly in Swift can register with PlugInKit but fail when WidgetKit requests its gallery entries.

After you install and open Deskbit, check the registration:

```sh
pluginkit -mAvvv -i com.tslim.deskbit.widget
```

Check that the path points to the installed app. In **Edit Widgets**, add all three sizes. Switch between **Dashboard** and **Clock and date**. The small clock stays visible. The medium and large widgets hide their data rows in **Clock and date**. Allow time for macOS to refresh the widgets.

All three sizes use [Deskbit Pixel](../Widget/Fonts/DeskbitPixel.ttf), a font made from the dashboard’s 5 × 7 glyphs. Check that the date and clock align at the top. All widget sizes crop the [same panorama](../Sources/Deskbit/Art/Kundasang-day.png) with the same pixel scale on both axes. Check the daytime scene with and without data rows. The sun must stay round as the landscape expands.

The menu bar app publishes a snapshot when the display data or background choice changes. It renews unchanged data rows every ten minutes. After 15 minutes, the widgets drop stale rows but keep the selected background. The small widget uses only the landscape and time-of-day settings. The extension has a read-only sandbox exception for that file, not the agent directory. It runs no external commands. The widget calculates meeting countdowns from the snapshot, even when no usage rows are visible. On macOS 15 and later, the system advances the clock. On macOS 14, the clock uses one-minute timeline entries.

## Command-line reference

Set the executable path once per shell session:

```sh
app="$HOME/Applications/Deskbit.app/Contents/MacOS/Deskbit"
```

For a local build, use `app=.build/Deskbit.app/Contents/MacOS/Deskbit` instead.

### Export a dashboard

```sh
out="$(mktemp -d)/deskbit.png"
"$app" --preview "$out"
open "$out"
```

This writes a still 160 × 128 PNG with the current time and available dashboard data. It does not require a MiniToo or overwrite an existing file. Check for meeting titles before you share the image.

### Check the login item

```sh
"$app" --login-item status
```

Replace `status` with `enable` or `disable` to change the registration. macOS can require approval in **Login Items**.

### Manage the Superego extension

```sh
"$app" --install-superego-extension
```

Deskbit installs the [daemon extension](../Sources/Deskbit/Superego/daemon.ts) at `~/.superego/user-extensions/deskbit/daemon.ts`. If `SUPEREGO_HOME` is set for Deskbit, it replaces `~/.superego`. Superego loads a new extension on the next turn. To load it immediately, run `superego extension reload`. Check `superego extensions` for load errors.

**Conflict** means the installer cannot safely use the destination. Compare any existing `user-extensions/deskbit` folder with the bundled extension. Deskbit won't replace it or install through a symlink. To stop reporting, disable Deskbit in Superego’s **Settings → Extensions & MCP**. To uninstall, remove only the copy you installed and reload extensions.

The daemon reports turn starts, blocks, completions and archives. It also checks local thread status every three seconds to catch read replies and resumed work. Reports share the daemon’s process ID, so Deskbit can remove them if the daemon exits. On restart the extension reconciles its own reports with the current threads.

### Manage the Pi extension

```sh
"$app" --install-pi-extension
```

The installer copies the bundled extension to `~/.pi/agent/extensions/deskbit.ts`. Run `/reload` in each open Pi session after installation.

If Deskbit shows **Existing file**, check `~/.pi/agent/extensions/` for `deskbit.ts`, `deskbit.js`, or `deskbit`. The installer leaves existing files, directories, and symbolic links in place. Compare your copy with the [bundled extension](../Sources/Deskbit/Pi/deskbit.ts) before you replace anything. To uninstall the bundled extension, remove only the copy you installed and reload Pi.

### Report agent status

Give each concurrent session a unique name. Each new report replaces the previous state for that name. For example, an agent can start a task, ask for approval, resume, then finish:

```sh
"$app" --agent project-a running
"$app" --agent project-a blocked
"$app" --agent project-a running
"$app" --agent project-a clear
```

| State | When to send it |
| --- | --- |
| `running` | The agent starts or resumes work. |
| `blocked` | The agent needs input to proceed, such as permission or an answer. |
| `waiting` | A reply is ready for review. |
| `failed` | The task failed. The user can dismiss the failure in Deskbit. |
| `clear` | The task finished successfully, the user interrupted it, or the session closed. |

Names must contain 1–80 ASCII letters, digits, dots, underscores, or hyphens. Start with a letter or digit. Do not include sensitive text. Older clients can still send `ready` as an alias for `clear`.

Reports are local files in `~/Library/Application Support/Deskbit/Agents/`. Deskbit groups changes that arrive within 150 ms. It also checks the folder at startup and about once a minute. Reports without a verified process expire after 24 hours.

<details>
<summary>Pi process tracking and unread replies</summary>

Pi includes the project folder name and a random suffix in each session ID. It also reports its process ID. Deskbit checks process ownership and start time to detect reused IDs. It watches for process exits, including crashes. Verified sessions can stay active for more than 24 hours.

Pi reports **Waiting** while a dialog is open. In the terminal, returning focus to the pane, typing, clicking, or scrolling clears an ordinary unread reply. Focus detection depends on the terminal. A reply that ends in a question mark stays **Waiting** until the next prompt. Background runs do not create unread alerts.

A new task replaces a failure. Interrupting a run, closing the session, or reloading Pi clears its entry.

</details>

### Check usage data

To check the same data Deskbit requests, run:

```sh
codexbar usage --source oauth --no-credits --provider both --json --no-color
codexbar usage --source auto --no-credits --provider cursor --json --no-color
```

Look for a Codex or Claude `primary` or `secondary` window with `windowMinutes` equal to `10080` and `usedPercent` between 0 and 100. Cursor uses its monthly `primary` window. Deskbit uses `resetsAt` from that same window. It rejects errors, estimates, readings older than 15 minutes, and windows that have already reset. A missing reset time leaves the countdown blank. If a later refresh fails, Deskbit keeps the last good reading until that 15-minute window ends.

Deskbit looks for `codexbar` and `gog` in `/opt/homebrew/bin`, `/usr/local/bin`, then the app’s `PATH`. The menu bar app can have a different `PATH` from your shell.

## Source map

| Area | Entry points |
| --- | --- |
| Menu bar, settings and commands | [DeskbitApp.swift](../Sources/Deskbit/DeskbitApp.swift), [Panel.swift](../Sources/Deskbit/Panel.swift) |
| Refresh schedule and data sources | [Monitor.swift](../Sources/Deskbit/Monitor.swift), [Sources.swift](../Sources/Deskbit/Sources.swift), [Readings.swift](../Sources/Deskbit/Readings.swift) |
| Sessions and process exits | [Agents.swift](../Sources/Deskbit/Agents.swift), [AgentWatcher.swift](../Sources/Deskbit/AgentWatcher.swift) |
| Dashboard and landscape | [Dashboard.swift](../Sources/Deskbit/Dashboard.swift), [Kinabalu.swift](../Sources/Deskbit/Kinabalu.swift), [Ambient.swift](../Sources/Deskbit/Ambient.swift) |
| Desktop widget | [WidgetPublisher.swift](../Sources/Deskbit/WidgetPublisher.swift), [WidgetSnapshot.swift](../Sources/Deskbit/WidgetSnapshot.swift), [DeskbitWidget.swift](../Widget/DeskbitWidget.swift), [DeskbitView.swift](../Widget/DeskbitView.swift) |
| Sleep and wake | [SystemPower.swift](../Sources/Deskbit/SystemPower.swift) |
| Connection and image updates | [MiniToo.swift](../Sources/Deskbit/MiniToo.swift), [LiveDashboard.swift](../Sources/Deskbit/LiveDashboard.swift) |
| Compression and packets | [Lossless.swift](../Sources/Deskbit/Lossless.swift), [LZO verification](../Sources/CLZO/verified.h), [Zstd.swift](../Sources/Deskbit/Zstd.swift), [Zstd verification](../Sources/CZstd/verified.h), [Packets.swift](../Sources/Deskbit/Packets.swift), [PacketWindow.swift](../Sources/Deskbit/PacketWindow.swift) |

## Rendering and Bluetooth transfers

Each location uses one composition for all displays. The four times of day each have a primary frame and an alternate frame. The MiniToo uses the bottom center 160 × 128 pixels of each 290 × 148 panorama at native resolution. Data rows overlay the foreground through a translucent scrim. The widgets use the primary frame, scaled uniformly and cropped from the top center, with data rows on the same translucent scrim. Check both landscapes in **Settings → Display**. Switching the landscape must preserve the time of day and vice versa.

With **Time of day** set to **Automatic**, Deskbit calculates solar elevation for Kota Kinabalu. Sunrise and sunset colors appear between 6° below and 6° above the horizon. Night starts at the end of civil twilight. The clock and meeting times use the Mac’s time zone instead.

Deskbit renders each frame once as 160 × 128 RGB888 (61,440 bytes). It decompresses and compares the bytes before sending either format:

- **Animation:** `25 02 <delay ms BE16> 08 0a <compressed size BE32>` followed by one Zstd stream over both frames (primary then alternate, 122,880 bytes total). There are no per-frame headers or references to earlier uploads. Deskbit uses level 17 and a maximum window of 128 KiB. The geometry is 8 × 10 cells, not pixels.
- **Still or fallback:** `23 <frame count> <delay ms BE16> 08 0a`, then `00 <compressed size BE32>` and an independent LZO1X stream for each frame. Stills keep the 150 ms delay field. If Zstd encoding or verification fails, Deskbit uses both original frames and their animation delay for this upload.

Both formats use the same `0x8B` announcement and 256-byte chunks. Deskbit waits for the announcement acknowledgement, then sends up to four chunks per batch and checks each acknowledgement. If a multi-chunk batch times out, the next batch limit is half the failed batch size, rounded down. Only one upload runs at a time.

If the connection drops or an acknowledgement times out during a Zstd upload, Deskbit switches to LZO for the rest of that live session. It does not resend immediately. Live updates use the usual 15-second reconnect delay and render the latest state. Wake still reconnects immediately. A sleep deadline, cancellation or disconnect outside an upload does not trigger fallback. Turning live updates off and on or restarting Deskbit starts a new session.

**Protocol evidence:** See the [BLE upload notes](https://github.com/neon9809/hermes-minitoo/blob/2dbf6b43dbfe211f678af05e23af1fdfd73e1f42/references/protocol.md#L69), [LZO frame layout](https://github.com/sirnugget11/divoom-minitoo-dotnet/blob/9e604abc9a3bc59946112d372c27c192a4d7bc1e/docs/live-streaming-without-spinner-or-checkerboard.md#L121-L147), [Zstd hardware report](https://github.com/alvinunreal/divoom-minitoo-osx/pull/13) and [Zstd header and window notes](https://github.com/psiberfunk/minitoo-toolbox-macos/blob/5b5246b27b00597e376a31fe92748b434b538e09/PROTOCOL.md#L278-L311). The latter project uses RFCOMM. In one separate Deskbit BLE trial all commands were acknowledged in 1.169 seconds, and the user confirmed correct blinking without an hourglass. An acknowledgement alone does not confirm rendering, and this single trial does not establish performance across repeated uploads or firmware versions.

For live uploads, the first change to visible agent counts opens a fixed 750 ms window. Further changes don’t extend it. Clock, scene and manual changes can include the latest counts without waiting for that window. A one-second rest starts at the final acknowledgement, not the start of the upload. The waits overlap. Deskbit rechecks current data before rendering instead of queuing frames, and skips duplicates. The first frame after connection or wake and the sleep landscape bypass both waits.

With animation on, the MiniToo loops two frames at 500 ms per frame for live views and one second per frame during sleep. With animation off, Deskbit sends one frame. Before system sleep, Deskbit allows up to three seconds to transfer the landscape. If Bluetooth stops first, the previous image can remain visible.
