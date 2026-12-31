# <img src="docs/previews/deskbit.png" width="36" alt=""> Deskbit

**A programmable desktop dashboard for the Divoom MiniToo.**

See how much of your weekly AI quota you’ve used, which coding sessions need attention, and when your next meeting starts. Deskbit runs in the macOS menu bar and draws the dashboard over an animated view of Kundasang or Tanjung Aru in Sabah.

<img src="docs/previews/compatibility.png" width="449" alt="macOS 14+ target · Swift 6 tools · Tested on MiniToo firmware 2.4.0">

| Dashboard | Clock and date | Mac asleep |
| :---: | :---: | :---: |
| ![Daytime dashboard with sample usage, agents and meeting](docs/previews/dashboard-day.gif) | ![Tanjung Aru clock at sunset](docs/previews/tanjung-aru-clock-sunset.gif) | ![Night landscape with village lights](docs/previews/sleep-night.gif) |

[Install Deskbit](#installation) · [Connect a MiniToo](#quick-start) · [Add a widget](#add-a-desktop-widget) · [Read the dashboard](#dashboard-guide) · [Set up integrations](#integrations) · [Troubleshooting](#troubleshooting)

## Features

- Track weekly Codex and Claude usage and the time until each limit resets.
- Monitor multiple coding sessions. The menu bar shows how many need your attention.
- See when your next meeting starts and how much time is left in your current meeting.
- Add a clock or dashboard to your Mac desktop or Notification Center. No speaker is necessary.
- Play music on the MiniToo while Deskbit updates its 160 × 128 display.
- Preview the dashboard on your Mac or [export a PNG](docs/development.md#export-a-dashboard) without a MiniToo.

## Display modes

Choose **Settings → Display → Display mode**. **Dashboard** adds rows as data becomes available. **Clock and date** hides all data rows and gives the landscape more room.

When your Mac sleeps, Deskbit tries to show the landscape alone. This happens automatically in either mode. The MiniToo loops that scene until the Mac wakes. Deskbit then reconnects, checks for fresh data, and restores your selected view.

**The last image can stay visible if Bluetooth disconnects before sleep.** If a meeting title is sensitive, switch to **Clock and date** and check the MiniToo before you leave.

### Two landscapes, four times of day

In **Settings → Display → Landscape**, choose **Kundasang** for the pastures below Mount Kinabalu or **Tanjung Aru** for the beach. Kundasang is the default. Switching landscapes does not change your time-of-day setting.

The MiniToo and widgets use the same artwork. Data rows sit on a translucent scrim so the landscape stays visible underneath.

Under **Time of day**, choose **Automatic** to follow the sun in Kota Kinabalu. Deskbit calculates the times offline. The sunrise and sunset scenes each last about 50 minutes. The exact times change throughout the year.

Choose **Sunrise**, **Day**, **Sunset**, or **Night** to keep one scene on the menu preview, MiniToo, sleep display, and widgets. Deskbit remembers your choice. The clock always follows your Mac’s time zone.

<details>
<summary>Compare both landscapes at sunrise, day, sunset and night</summary>

**Kundasang**

| Scene | Dashboard | Clock and date | Sleep |
| --- | --- | --- | --- |
| Sunrise · 06:17 | ![Sunrise dashboard](docs/previews/dashboard-sunrise.gif) | ![Sunrise clock](docs/previews/clock-sunrise.gif) | ![Sunrise sleep](docs/previews/sleep-sunrise.gif) |
| Day · 12:11 | ![Day dashboard](docs/previews/dashboard-day.gif) | ![Day clock](docs/previews/clock-day.gif) | ![Day sleep](docs/previews/sleep-day.gif) |
| Sunset · 18:04 | ![Sunset dashboard](docs/previews/dashboard-sunset.gif) | ![Sunset clock](docs/previews/clock-sunset.gif) | ![Sunset sleep](docs/previews/sleep-sunset.gif) |
| Night · 21:45 | ![Night dashboard](docs/previews/dashboard-night.gif) | ![Night clock](docs/previews/clock-night.gif) | ![Night sleep](docs/previews/sleep-night.gif) |

**Tanjung Aru**

| Scene | Dashboard | Clock and date | Sleep |
| --- | --- | --- | --- |
| Sunrise · 06:17 | ![Tanjung Aru Sunrise dashboard](docs/previews/tanjung-aru-dashboard-sunrise.gif) | ![Tanjung Aru Sunrise clock](docs/previews/tanjung-aru-clock-sunrise.gif) | ![Tanjung Aru Sunrise sleep](docs/previews/tanjung-aru-sleep-sunrise.gif) |
| Day · 12:11 | ![Tanjung Aru Day dashboard](docs/previews/tanjung-aru-dashboard-day.gif) | ![Tanjung Aru Day clock](docs/previews/tanjung-aru-clock-day.gif) | ![Tanjung Aru Day sleep](docs/previews/tanjung-aru-sleep-day.gif) |
| Sunset · 18:04 | ![Tanjung Aru Sunset dashboard](docs/previews/tanjung-aru-dashboard-sunset.gif) | ![Tanjung Aru Sunset clock](docs/previews/tanjung-aru-clock-sunset.gif) | ![Tanjung Aru Sunset sleep](docs/previews/tanjung-aru-sleep-sunset.gif) |
| Night · 21:45 | ![Tanjung Aru Night dashboard](docs/previews/tanjung-aru-dashboard-night.gif) | ![Tanjung Aru Night clock](docs/previews/tanjung-aru-clock-night.gif) | ![Tanjung Aru Night sleep](docs/previews/tanjung-aru-sleep-night.gif) |

The previews use sample data and local times in Kota Kinabalu on 16 December. The transition times change throughout the year.

</details>

## Requirements

- A Mac with Swift 6 command line tools and [Homebrew](https://brew.sh/). Deskbit targets macOS 14 or later. The Homebrew LZO and Zstd libraries must also support your macOS version. Some builds require macOS 15 or later.
- A Divoom MiniToo and Bluetooth access for live updates. Neither is necessary for the Mac preview.
- Optional: the CodexBar CLI for usage, `gog` for Google Calendar, and Pi, Superego or another coding agent for session status. The clock and landscape work without them.

## Installation

If you are updating Deskbit, quit it first. Move the old app out of `~/Applications` before copying the new build so macOS does not merge old artwork into the signed app. Your settings are stored separately.

From the repository root, run:

```sh
brew install pkgconf lzo zstd
scripts/build.sh
mkdir -p "$HOME/Applications"
ditto .build/Deskbit.app "$HOME/Applications/Deskbit.app"
open "$HOME/Applications/Deskbit.app"
```

Click the MiniToo icon in the menu bar to see the preview. Live updates are off on first launch.

To start Deskbit automatically, open **Settings → General** and turn on **Launch at Login**. If macOS asks for approval, click **Allow Deskbit in Login Items…**. Keep the app at the same path when you update it.

## Quick start

1. Close the Divoom phone app. Keep only the MiniToo you want to use in range.
2. Click the Deskbit menu bar icon, then the gear. In **Display**, turn on **Live updates**. Allow Bluetooth access if prompted.
3. Click the back arrow. Check for a green checkmark and confirm that the MiniToo shows the preview.

You can now close the menu. Keep Deskbit running. It remembers this MiniToo and reconnects when you open Deskbit, wake your Mac, or restore Bluetooth.

To check the connection without changing the screen, use **Find MiniToo** while live updates are off. To forget the display, turn off **Live updates**. Use the speaker controls or the Divoom app to restore a native clock face.

## Add a desktop widget

| Small | Medium | Large |
| :---: | :---: | :---: |
| <img src="docs/previews/widget-small.png" width="164" alt="Kundasang clock and date"> | <img src="docs/previews/widget-medium.png" width="344" alt="Clock beside sample agent counts, weekly quotas and a meeting"> | <img src="docs/previews/widget-large.png" width="344" alt="Kundasang panorama above labeled sessions, weekly usage bars, reset countdowns and the next meeting"> |

1. Open the installed copy of Deskbit.
2. Right-click the desktop and choose **Edit Widgets**. To use Notification Center instead, click the date in the menu bar, then **Edit Widgets**.
3. Search for **Deskbit**. Drag a widget into place and click **Done**.

All three sizes use the MiniToo dashboard’s pixel clock and date. The 24-hour time and the date use your Mac’s time zone.

- **Small** shows the clock and date over your selected landscape.
- **Medium** puts weekly usage, reset countdowns, agent counts, and the current or next meeting beside the clock, over the same landscape.
- **Large** shows a full-width panorama with labeled agent counts, longer usage bars, and the current or next meeting overlaid at the bottom. Deskbit crops the artwork to fit without stretching it.

Choose **Dashboard** in **Settings → Display → Display mode** to show data on the medium and large widgets. **Clock and date** hides the rows on both. **Live updates** controls the MiniToo only.

Keep Deskbit running for fresh data. macOS schedules widget updates, so the widget can lag behind the menu bar. After 15 minutes without a new snapshot, the widget requests a clock-only view. The widget keeps your background setting but does not loop the MiniToo animations.

## Dashboard guide

![12:11 on 16 December: two agents working, 39% of the weekly Codex quota used, reset in 3 days and 6 hours, and Design review at 14:00](docs/previews/dashboard-guide.png)

- **Usage:** Blue is Codex. Orange is Claude. White is Cursor. Each eight-segment bar shows the percentage **used**, not the amount left. The countdown belongs to that same limit (weekly for Codex and Claude, monthly for Cursor). If the provider gives no reset time, only the bar and percentage appear.
- **Agent activity:** The terminal icon means **Working**. A `?` means **Blocked**: the agent needs your input. A speech bubble means **Waiting**, for example when a reply is unread. A red triangle means **Failed**. Check the session, then click **Dismiss** in Deskbit to clear the failure.
- **Calendar:** The row shows the start time in 24-hour format. At 15 minutes before the meeting, it switches to a countdown. During the meeting, the time left appears in green.

![A 14:00 meeting shown at 13:00 as 14:00, at 13:45 as in 15m, and at 14:00 as 30m left](docs/previews/meeting.png)

The menu bar icon shows `D` when idle and `>_` with the session count while agents work. If sessions need attention, the number switches to the total blocked, waiting or failed. The icon shows `?` for blocked sessions and `!` for failures or waiting replies. Failures take priority over blocked sessions.

### Battery and connection status

The battery icon at the top right of the Mac preview shows the MiniToo’s charge. It is green above 50%, orange from 20% to 50%, and red below 20%. A lightning bolt means macOS reports that the speaker is charging.

After a reconnect, the MiniToo can disappear from the macOS power report. Deskbit then checks the connected Bluetooth device for a percentage. This reading does not include charging status. Deskbit hides the icon if the reading is missing or ambiguous.

**Check the status below the preview to confirm a display update.** The battery can still appear over the audio connection when the display is offline. A green checkmark next to **Last sent** means the MiniToo acknowledged the update. The stopwatch shows the transfer time, not the time it took to draw the image.

Hover over **Refresh data** to see the last data check time. Click it to check usage, Calendar, and the battery again.

## Settings

Click the gear to open Settings. Use the back arrow to return to the preview.

| General | Display | Calendar |
| :---: | :---: | :---: |
| ![General: Launch at Login, Pi and Superego extensions and Quit Deskbit](docs/previews/settings-general.png) | ![Display: Live updates, Display mode, Landscape, Time of day and Animate dashboard](docs/previews/settings-display.png) | ![Calendar: sample Google account and primary calendar ID](docs/previews/settings-calendar.png) |

**Animate dashboard** controls both live views and the sleep landscape. Turn it off for a still image.

## Integrations

### Codex, Claude and Cursor

Install the [CodexBar CLI](https://github.com/steipete/CodexBar) and sign in to the providers you use. Deskbit reads weekly Codex and Claude usage and monthly Cursor billing-cycle usage automatically. The CodexBar menu bar app does not need to stay open. It hides unavailable or expired readings until CodexBar returns a valid quota. A failed refresh keeps the last good reading for up to 15 minutes. For Cursor, CodexBar reads your cursor.com browser session (Safari first): log in at cursor.com in Safari and grant CodexBar Full Disk Access if it asks.

### Google Calendar

1. Authorize a Google account for Calendar access in [gog](https://gogcli.sh/).
2. Open **Settings → Calendar** and enter that email address. If Deskbit suggests an account, confirm it before the first request.
3. Leave **Calendar ID** blank or use `primary` for your own calendar. For a shared calendar, paste its ID. Click **Save calendar**.

Deskbit shows meetings in progress first. Otherwise, it shows the next meeting today in your Mac’s time zone. After the last meeting ends, the row disappears. Deskbit skips cancelled, declined, and all-day events.

If two meetings start together or overlap, the row shows `2 events`. During the overlap, the countdown runs until the first meeting ends. Without a confirmed end time, a meeting disappears when it starts. To stop calendar checks, clear **Google account** and save.

### Superego

In **Settings → General**, click **Install** next to **Superego extension**. Send your next message in Superego to load it, or run `superego extension reload` if you use the Superego CLI. No profile edits are needed. You can use Pi and Superego together.

- **Blocked** (`?`): Superego needs an answer, permission or sign-in. A board with outstanding requests can also show as blocked.
- **Waiting** (speech bubble): a reply is unread. Open the thread in Superego to clear it.
- **Failed** (red triangle): **Dismiss** in Deskbit hides the alert for the current Superego daemon session. Open the failed thread in Superego to clear the alert across restarts.

Deskbit counts active local threads, including running lanes. Lanes that report results to their parent don't produce separate completion alerts. Snoozed threads still count as working while they run, but Deskbit hides their alerts until they wake. Allow a few seconds for the MiniToo to catch up, especially if a transfer is already in progress.

### Pi and other coding agents

In **Settings → General**, click **Install** next to **Pi extension**. Start a new Pi session or run `/reload` in each open session. Deskbit does not overwrite an existing extension.

**Waiting** can mean a dialog needs an answer, a reply is unread, or Pi asked a question. Pi has no read receipts. Deskbit uses terminal activity to estimate when you’ve read a reply. A reply that ends in a question mark stays **Waiting** until you send another prompt.

Other agents can [report session status from the command line](docs/development.md#report-agent-status).

## How it works

```text
CodexBar ─────────────┐
Google Calendar (gog) ├──→ Deskbit → 160 × 128 frames → Zstd or LZO → Bluetooth LE → MiniToo
Local agent reports ──┘
```

| What changes | When |
| --- | --- |
| Clock, date and reset countdowns | Each minute |
| Weekly usage | Every minute |
| Google Calendar | Every five minutes |
| Agent status | When a report changes or a tracked Pi process or Superego daemon exits |
| Landscape | At dawn, daylight, sunset and night in Kota Kinabalu when **Time of day** is **Automatic** |
| Animation | The MiniToo loops two frames locally. No continuous Bluetooth stream is necessary. |

Deskbit compresses both animation frames together with Zstd. If it can’t encode or verify the result, it sends the same two frames using LZO. If a Zstd upload loses its connection or an acknowledgement times out, Deskbit uses LZO after reconnecting for the rest of that live session. Still images always use LZO.

Deskbit skips duplicate images. For the MiniToo, it groups agent count changes for 750 ms from the first change and waits at least one second after each acknowledged live transfer before starting another. These waits overlap. The Mac preview and menu bar don’t wait for Bluetooth.

A change to the battery level only updates the Mac preview header. It does not trigger a Bluetooth transfer.

## Privacy

Deskbit stores the display identifier and calendar settings on your Mac. It uses the accounts you authorized in CodexBar and `gog` without changing your default Google account.

Pi and Superego reports contain a session ID, status, process ID and timestamp. Pi uses a project-based ID. Superego uses hashed machine and thread IDs, without thread titles. Neither report contains prompts, replies or keystrokes. The MiniToo shows session counts, not project names.

Deskbit writes a local widget snapshot to `~/Library/Application Support/Deskbit/Widget/snapshot.json`. It includes your landscape and time-of-day settings, usage, session counts, and one calendar row with its display title, start time, and end time if available. It does not include account details, project names, or agent messages. The medium and large widgets can show the meeting title on your desktop. Choose **Clock and date** to clear the data rows from the snapshot.

Anyone who can see the MiniToo can read the current image. Disconnecting the speaker or quitting Deskbit does not erase it.

## Troubleshooting

| Problem | What to check |
| --- | --- |
| MiniToo not found | Close the phone app. Check **System Settings → Privacy & Security → Bluetooth → Deskbit**. Allow up to 20 seconds for discovery. |
| Music works or the battery appears, but the display does not update | Close the Divoom phone app. Leave **Live updates** on. Deskbit retries the saved display 15 seconds after a failed attempt. Look for **Last sent** below the preview. |
| Bluetooth permission prompt after an update | A local rebuild can change the app’s signature. Click **Allow** or enable Deskbit in **System Settings → Privacy & Security → Bluetooth**. |
| You want to switch displays | Turn **Live updates** off. Keep only the new MiniToo in range, then turn it on again. |
| Usage is missing | Select **Dashboard**. Check that [CodexBar returns weekly data](docs/development.md#check-usage-data), then refresh. Cursor usage uses the CodexBar CLI and does not require the CodexBar app to stay open. |
| Meetings are missing | Check that a meeting is in progress or starts later today. Then check the account’s Calendar permission in `gog` and the calendar ID. |
| Superego status is missing | Check **General → Superego extension**, then check that Deskbit is enabled in Superego’s **Settings → Extensions & MCP** after the next turn. For **Conflict**, [check the installed extension](docs/development.md#manage-the-superego-extension). |
| Pi status is missing | Check **General → Pi extension** and run `/reload`. If you see **Existing file**, [check the installed extension](docs/development.md#manage-the-pi-extension). |

## Development

See the [developer guide](docs/development.md) for tests, command-line examples, source files, and Bluetooth transfer details.

## Credits and references

- [Mount Kinabalu from Kundasang](https://commons.wikimedia.org/wiki/File:Kinabalu_Sabah_Borneo_Kampong_Kundasang_panorama_2.jpg), a reference for the pixel art
- [Zstd](https://facebook.github.io/zstd/) and [LZO](https://www.oberhumer.com/opensource/lzo/) for lossless compression. The app includes both libraries and their licenses.
- [MiniToo Bluetooth Low Energy packets and JPEG transfers](https://github.com/neon9809/hermes-minitoo/blob/main/references/protocol.md)
- [MiniToo Zstd animation format](https://github.com/psiberfunk/minitoo-toolbox-macos/blob/5b5246b27b00597e376a31fe92748b434b538e09/PROTOCOL.md#L278-L311)
- [Lossless MiniToo frames](https://github.com/sirnugget11/divoom-minitoo-dotnet/blob/main/docs/live-streaming-without-spinner-or-checkerboard.md)
- [MiniToo live animation format](https://github.com/bugzmanov/divoom-minitoo/blob/main/FINDINGS.md#8i-live-status-animation-via-spp_app_new_gif_cmd2020-0x8b--works)
- [Codex and Claude icons from LobeHub](https://github.com/lobehub/lobe-icons)
