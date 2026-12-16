# Deskbit

Deskbit is a macOS menu bar app for the Divoom MiniToo. It draws a 160 × 128 dashboard with the Kinabalu sunset. The Mac preview shows the local date and time and updates every minute. The exported PNG shows the time of export. Neither requires a speaker.

## Build and open the app

Use macOS 14 or later and the Swift 6 command line tools. Run these commands in the repository root:

```sh
scripts/test.sh
scripts/build.sh
open .build/Deskbit.app
```

Click the monitor icon in the menu bar. It shows **D** when idle, **`>_`** while an agent works, and **!** when an agent needs your attention. On first launch, **Live dashboard** is off. To export the current usage and agent data to a new PNG without a device, run:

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

Deskbit updates the clock every minute and watches the agent folder for changes. It groups changes that arrive within 150 ms. It sends updated usage and meetings when new readings change the display. These checks do not increase the frequency of CodexBar or Google Calendar requests.

Deskbit sends one image at a time. If data changes during a transfer, Deskbit checks the latest state after the MiniToo acknowledges the last packet. It skips duplicate images. The Live status shows the last acknowledgement time and transfer duration, not the time it takes the speaker to draw the image.

You can close the menu. The Mac must stay awake and Deskbit must stay open. The MiniToo displays the last image if updates stop. After a successful live connection, Deskbit saves the Bluetooth identifier on this Mac. It reconnects and sends the dashboard when you open the app or log in with **Launch at Login** enabled. If the display is unavailable, Deskbit waits 15 seconds after a failed attempt and retries the same device. It does not switch to another speaker.

Turn off **Live dashboard** to forget the display and stop automatic startup. To change displays, turn live mode off and then on with only the new MiniToo in range. Turn live mode off before using the phone app or other display controls. **Send snapshot** sends one image without the clock or date. **Find MiniToo** checks the connection without changing the screen. To switch back to a clock face, use the speaker controls or the Divoom app.

### Optional timed preview

Open **Settings → Native clock and timed preview**. Only use **Set clock** if you know the ID of the face you want. The example ID `848` selects a specific face, not your previous face. Check the MiniToo screen before selecting **This is the clock I want**.

Click **Preview for 10 seconds**. Keep Deskbit open and the Mac awake. After the transfer, Deskbit waits 10 seconds and requests the confirmed clock. If the request fails, the dashboard can stay visible.

## Connect data sources

- **Usage:** Install [CodexBar](https://github.com/steipete/CodexBar) and sign in to the providers you use. Deskbit requests OAuth usage every five minutes. It shows only recent weekly readings. The bars show the percentage used, not the percentage left. The dollar amounts are today's local API cost estimates in USD, not subscription charges. Missing costs stay blank.
- **Calendar:** In Settings, enter the email of a Google account that has Calendar access in `gog`. Select **Save calendar**. Deskbit uses that account for read-only requests without changing your system default. Leave **Calendar ID** blank or use `primary` for the account's own calendar. For a shared calendar, enter its ID instead. Clear **Google account** and save to turn off Calendar. If you previously entered only a calendar email, confirm the suggested account before the first request. The menu shows the next timed meeting in the next seven days. The dashboard shows the meeting title and start time. Long titles end with an ellipsis. If several meetings start at the same time, the dashboard shows the count and the menu lists the titles. The title can remain visible on the speaker after disconnection. Deskbit skips declined, cancelled, and all-day events.
- **Agents:** A local command reports one state per session. A new state replaces the previous one. Waiting, ready, and failed sessions count as needing attention. Report `clear` when a session closes. Deskbit ignores records after 24 hours. For Pi, use the installer below.

### Pi coding agent

Open **Settings → Install Pi extension**. Deskbit copies the bundled extension to `~/.pi/agent/extensions/deskbit.ts`. It does not replace an existing extension. Start a new Pi session or run `/reload` in each open session.

Each session reports its project folder name, a random suffix, its state, and a timestamp. No prompts or replies are stored. Blocking extension dialogs during a run show **Waiting**. Deskbit shows **Ready** or **Failed** only after retries and follow-ups finish. Dismiss a result in Deskbit or start another task. Interrupting a run, closing the session, or reloading Pi clears the entry.

For a command-line install, run `~/Applications/Deskbit.app/Contents/MacOS/Deskbit --install-pi-extension`. To uninstall, remove the installed `deskbit.ts` and reload Pi.

### Other agents

```sh
app=.build/Deskbit.app/Contents/MacOS/Deskbit
"$app" --agent project-a running
"$app" --agent project-a waiting
"$app" --agent project-a ready
"$app" --agent project-a clear
```

Use a unique session name with letters, digits, dots, underscores, or hyphens. The first character must be a letter or digit. Deskbit stores these reports under `~/Library/Application Support/Deskbit/Agents/`.

## References

- [MiniToo Bluetooth Low Energy packets and JPEG transfers](https://github.com/neon9809/hermes-minitoo/blob/main/references/protocol.md)
- [Native clock selector for Bluetooth Classic](https://github.com/d03n3rfr1tz3/hass-divoom/blob/main/tests/goldens/MiniToo/show_clock_id.txt)
- [Codex and Claude icons from LobeHub](https://github.com/lobehub/lobe-icons)
