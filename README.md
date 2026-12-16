# Deskbit

Deskbit is a macOS menu bar app for the Divoom MiniToo. It draws a 160 × 128 dashboard with a view of Mount Kinabalu. The Mac preview shows the local date and time and updates every minute. The exported PNG shows the time of export. Neither requires a speaker.

## Mount Kinabalu throughout the day

Choose **Settings → Live view → Dashboard** for data, or **Clock and date** for the full landscape. Both use the Mac’s clock. When the Mac sleeps, Deskbit tries to replace either view with the landscape alone.

| Scene | Sleep | Clock and date | Dashboard |
| --- | --- | --- | --- |
| Sunrise · 06:17 | ![Sunrise sleep](docs/previews/sleep-sunrise.gif) | ![Sunrise clock](docs/previews/clock-sunrise.gif) | ![Sunrise dashboard](docs/previews/dashboard-sunrise.gif) |
| Day · 12:11 | ![Day sleep](docs/previews/sleep-day.gif) | ![Day clock](docs/previews/clock-day.gif) | ![Day dashboard](docs/previews/dashboard-day.gif) |
| Sunset · 18:04 | ![Sunset sleep](docs/previews/sleep-sunset.gif) | ![Sunset clock](docs/previews/clock-sunset.gif) | ![Sunset dashboard](docs/previews/dashboard-sunset.gif) |
| Night · 21:45 | ![Night sleep](docs/previews/sleep-night.gif) | ![Night clock](docs/previews/clock-night.gif) | ![Night dashboard](docs/previews/dashboard-night.gif) |

These examples use sample data and local times in Kota Kinabalu on 16 December. The transition times change with the seasons.

## Build and open the app

Deskbit targets macOS 14 or later. Use the Swift 6 command line tools and Homebrew. Build on a Mac with a compatible LZO library. A Homebrew bottle built for a newer macOS release can raise the minimum OS version. The app includes the LZO library and its license.

Run these commands in the repository root:

```sh
brew install pkgconf lzo
scripts/test.sh
scripts/build.sh
open .build/Deskbit.app
```

To test the Pi extension, run `node --test Tests/Pi/deskbit.test.mjs` with Node.js 24 or later.

Click the MiniToo icon in the menu bar. It shows **D** when idle, **`>_`** while an agent works, and **!** when an agent needs your attention. On first launch, **Live dashboard** is off. To export the current usage and agent data to a new PNG without a device, run:

```sh
.build/Deskbit.app/Contents/MacOS/Deskbit --preview /tmp/deskbit.png
```

## Launch at login

Copy `.build/Deskbit.app` to `~/Applications` and open that copy. In Deskbit Settings, turn on **Launch at Login**. If macOS requests approval, use the Login Items button. Keep the app at that path when you update it. The build folder can disappear during a clean build.

To check the registration without opening the menu, run:

```sh
~/Applications/Deskbit.app/Contents/MacOS/Deskbit --login-item status
```

## Show the dashboard on the MiniToo

Close the Divoom phone app and keep one MiniToo in range. Click the Deskbit menu bar icon and turn on **Live dashboard**. Allow Bluetooth access if prompted. You do not need a clock ID.

The landscape follows the sun in Kota Kinabalu, Sabah, even when you travel. Deskbit calculates the sun’s position offline. Sunrise and sunset colors appear when the sun is between 6° below and 6° above the horizon. The night scene starts at the end of civil twilight. The clock and date still use the Mac’s time zone.

Deskbit updates the clock every minute and watches the agent folder for changes. It groups changes that arrive within 150 ms. It sends updated usage and meetings when new readings change the display. These checks do not increase the frequency of CodexBar or Google Calendar requests.

**Settings → Animate dashboard** controls both live and sleep views. Birds flap their wings, chimney smoke rises at dawn, and village lights and stars twinkle after sunset. The clock colon blinks in both live views. The MiniToo loops two frames locally, at 500 ms per live frame or one second per sleep frame. Turn off animation to send a single frame. Snapshots and PNG exports are still images.

Deskbit compresses each frame with LZO1X and checks that it decodes to the original RGB pixels. This removes the loading hourglass on the tested MiniToo (firmware 2.4.0). Deskbit waits for the MiniToo to accept each live upload. It then sends up to four data packets at a time and checks every acknowledgement. If a batch times out, Deskbit reconnects and retries with fewer packets. The time in the menu measures the transfer, not how long the MiniToo takes to draw the image.

Deskbit sends one update at a time. If data changes during a transfer, Deskbit checks the latest state after the MiniToo acknowledges the last packet. It skips duplicate images.

You can close the menu. Keep Deskbit open for automatic updates. After a successful live connection, Deskbit saves the Bluetooth identifier on this Mac. It reconnects and sends the dashboard when you open the app or log in with **Launch at Login** enabled. If the display is unavailable, Deskbit waits 15 seconds after a failed attempt and retries the same device. It does not switch to another speaker.

Turn off **Live dashboard** to forget the display and stop automatic startup. To change displays, turn live mode off and then on with only the new MiniToo in range. Turn live mode off before using the phone app or other display controls. **Send snapshot** sends one image without the clock or date. **Find MiniToo** checks the connection without changing the screen. To switch back to a clock face, use the speaker controls or the Divoom app.

### Sleep and wake

With **Live dashboard** on, Deskbit gives the connected MiniToo up to three seconds to receive the landscape before system sleep. The scene reflects the time the Mac went to sleep. It does not change from day to night while the Mac sleeps. On wake, Deskbit reconnects to the same MiniToo, checks the data sources, and restores the selected live view.

If Bluetooth stops before the transfer finishes, the previous image can remain visible, including any meeting title. Sleep mode is not a privacy control. A disconnected MiniToo also keeps its last image.

### Optional timed preview

Open **Settings → Native clock and timed preview**. Only use **Set clock** if you know the ID of the face you want. The example ID `848` selects a specific face, not your previous face. Check the MiniToo screen before selecting **This is the clock I want**.

Click **Preview for 10 seconds**. Keep Deskbit open and the Mac awake. After the transfer, Deskbit waits 10 seconds and requests the confirmed clock. If the request fails, the dashboard can stay visible.

## Connect data sources

- **Usage:** Install [CodexBar](https://github.com/steipete/CodexBar) and sign in to the providers you use. Deskbit requests OAuth usage and daily costs every minute. It shows only recent weekly readings. The bars show the percentage used, not the percentage left. The dollar amounts are today's local API cost estimates in USD, not subscription charges. Missing costs stay blank.
- **Calendar:** In Settings, enter the email of a Google account that has Calendar access in `gog`. Select **Save calendar**. Deskbit checks that calendar every five minutes without changing your system default. Manual refresh checks both CodexBar and Calendar. Leave **Calendar ID** blank or use `primary` for the account's own calendar. For a shared calendar, enter its ID instead. Clear **Google account** and save to turn off Calendar. If you previously entered only a calendar email, confirm the suggested account before the first request. The menu shows the next timed meeting in the next seven days. The dashboard shows the meeting title and start time. Long titles end with an ellipsis. If several meetings start at the same time, the dashboard shows the count and the menu lists the titles. The title can remain visible on the speaker after disconnection. Deskbit skips declined, cancelled, and all-day events.
- **Agents:** A local command reports one state per session. A new state replaces the previous one. Only waiting and failed sessions need attention. Report `clear` when a task finishes or the session closes. Older clients can still send `ready` to clear a task. Records without a verified Pi process expire after 24 hours. For Pi, use the installer below.

### Pi coding agent

Open **Settings → Install Pi extension**. Deskbit copies the bundled extension to `~/.pi/agent/extensions/deskbit.ts`. It does not replace an existing extension. Start a new Pi session or run `/reload` in each open session.

Each Pi session reports its project folder name, a random suffix, its state, its process ID, and a timestamp. Deskbit watches the process for exit, including crashes. It rechecks records at startup and once a minute. If macOS has reused an ID, Deskbit checks the process start time against the report before keeping it. Live sessions can wait longer than 24 hours.

No prompts or replies are stored. Blocking dialogs show **Waiting** until you respond.

In the Pi terminal, a new reply also shows **Waiting**. Pi has no read receipts. Deskbit treats a return to the pane (if the terminal reports focus), typing, clicking, or scrolling as a read. If a reply ends in a question mark, it stays **Waiting** until you send another prompt. Background runs do not create unread alerts. Deskbit does not save keystrokes or message content.

If a task fails, click **Dismiss** to clear its status or start another task. Interrupting a run, closing the session, or reloading Pi clears the entry.

For a command-line install, run `~/Applications/Deskbit.app/Contents/MacOS/Deskbit --install-pi-extension`. To uninstall, remove the installed `deskbit.ts` and reload Pi.

### Other agents

```sh
app=.build/Deskbit.app/Contents/MacOS/Deskbit
"$app" --agent project-a running
"$app" --agent project-a waiting
"$app" --agent project-a clear
```

Use a unique session name with letters, digits, dots, underscores, or hyphens. The first character must be a letter or digit. Deskbit stores these reports under `~/Library/Application Support/Deskbit/Agents/`.

## References

- [MiniToo Bluetooth Low Energy packets and JPEG transfers](https://github.com/neon9809/hermes-minitoo/blob/main/references/protocol.md)
- [Lossless MiniToo frames](https://github.com/sirnugget11/divoom-minitoo-dotnet/blob/main/docs/live-streaming-without-spinner-or-checkerboard.md)
- [MiniToo live animation format](https://github.com/bugzmanov/divoom-minitoo/blob/main/FINDINGS.md#8i-live-status-animation-via-spp_app_new_gif_cmd2020-0x8b--works)
- [Native clock selector for Bluetooth Classic](https://github.com/d03n3rfr1tz3/hass-divoom/blob/main/tests/goldens/MiniToo/show_clock_id.txt)
- [Codex and Claude icons from LobeHub](https://github.com/lobehub/lobe-icons)
