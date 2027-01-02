# Clean Notchito

**Put your MacBook's notch to work.** Hover over it and it opens like the iPhone's Dynamic Island, with your music, batteries, a timer and your files close at hand.

**Light on your battery:** it's a native Mac app that, at rest, uses less than 1% of one processor core and about 25 MB of memory. Free, no account needed.

<img src="apercu.png" width="480" alt="The open notch: album art, title, playback buttons, iPhone and AirPods batteries">

## What it does

- 🎵 **Your music:** album art, title and playback buttons, with waves that move to the sound. Works with Apple Music, Spotify and websites like Deezer.
- 🔊 **Volume for each app:** turn down a video without touching your music.
- 🎧 **Your AirPods:** their battery level shows up when you open the case.
- 🔋 **Your batteries:** your iPhone and accessories, with an alert when they run low.
- ⏱️ **A timer:** the time left is shown right next to the notch.
- 🪶 **Barely there:** animations pause when they're out of sight, and the app rests when your screen is off.
- 📁 **A file shelf:** drop a file on the notch and pick it up later, wherever you need it.

## Install

You need a **MacBook with a notch** and **macOS 14.2 or later**, including macOS 27.

1. Open the **Terminal** app (Command + Space, then type "Terminal").
2. Paste this line and press Return:

   ```bash
   zsh -c "$(curl -fsSL https://raw.githubusercontent.com/JuiceMat/clean-notchito/main/installer.sh)"
   ```

3. If macOS asks about the "Encoche" key, enter your Mac password, then click **Always Allow**.

That's it! A small music note appears in the menu bar, and the app will open by itself when your Mac starts.

**To update**, paste the same line again. Your settings are kept.

> The app and its installer are in French for now. On your Mac, the app file is called **Encoche** ("notch" in French), the project's original name.

## Use it

| You want to… | Do this |
| --- | --- |
| Open the notch | Hover over it, or press Control + Command + E |
| Switch pages | Swipe left or right with two fingers |
| Start a timer | Go to the bottom of the sound output page |
| Keep a file handy | Drag it onto the notch: it also stays in its folder |
| Hide the notch or bring it back | Double-click it |
| Change settings or quit | Click the music note in the menu bar |

## FAQ

**Why does macOS ask me for permissions?**
You can refuse them all and the app still works:

| Permission | What it's for | If you refuse |
| --- | --- | --- |
| System audio | Moving the waves to the sound and setting each app's volume | The waves don't follow the sound, and some volumes can't be changed |
| Bluetooth | Announcing your AirPods and devices, and reading your iPhone's battery | No announcements and no iPhone battery |
| Automation | Showing and controlling Apple Music and Spotify | Some buttons and the volume of these apps may not work |
| Accessibility (optional) | Hiding the notch when a menu runs under it, if you turn that option on | The notch may cover a menu |

**Does the app listen to me or send my data?**
No. Nothing is recorded or sent: no account, no analytics. Only one connection is possible: downloading a track's album art from Spotify when macOS doesn't provide it.

**Will it drain my battery?**
It's built not to: it waits for macOS to tell it when something changes instead of checking all the time. See [the measurements](#for-the-curious).

**The waves don't follow the beat. Is that normal?**
On macOS 27, it can happen with Apple Music: the app can't hear some tracks, so the waves move on their own.

**My iPhone's battery doesn't show up?**
It has to be nearby, and its name must contain "iPhone" (on the iPhone: Settings > General > About).

**My timer disappeared?**
It stops if you quit or update the app.

**How do I uninstall it?**
In the music note menu, untick "Ouvrir au démarrage du Mac" (open at startup) and quit the app. Then move Encoche to the Trash.

**Will it work on my MacBook?**
Yes, if it has a notch: MacBook Air with an M2 chip or later, 14-inch and 16-inch MacBook Pro with an M1 Pro or M1 Max chip or later. The app has only been tried on one Mac so far: if something is off, try [version 0.9](../../releases/tag/v0.9) or [report it here](../../issues).

## For the curious

<details>
<summary><b>Battery use, measured</b></summary>

Measured on a MacBook Air M3 running macOS 27, as a share of one processor core (the M3 has eight):

| | The app | macOS Bluetooth service |
| --- | --- | --- |
| Watching for your AirPods case to open | 0.5 to 0.7% | 2.5 to 3.5% |
| Not watching (AirPods in use, or no headphones paired) | 0.04% | about 0.6% |

Measured with the notch closed. Playing music or opening the notch uses more, and results vary from one Mac to another.

</details>

<details>
<summary><b>Read the script or install by hand</b></summary>

The install script is [here](installer.sh). You can also download **Encoche.zip** from the [latest release](../../releases/latest), open it, then run `zsh ~/Downloads/Encoche/installer.sh`.

The installer has been tried in a test environment, not yet on another Mac.

</details>

<details>
<summary><b>The "Encoche" certificate created on your Mac</b></summary>

On first install, your Mac makes its own certificate and signs the app with it. There is nothing for you to make up or copy.

- **What it's for:** macOS recognizes the app from one version to the next and keeps the permissions you gave it. Don't delete it while you use the app, or macOS will ask for everything again.
- **Where it is:** in your keychain, under the name "Encoche". Its key is never sent and can't be exported. There is no certificate in this repository or in the download.
- **What it doesn't do:** it grants no permission on your behalf, and Apple has not reviewed the app. All the code is here: you can read it before installing.
- **After uninstalling:** you can delete it in the Keychain Access app.

</details>

<details>
<summary><b>Security and privacy</b></summary>

- **Sound** is used to move the waves and set the volume, then forgotten right away.
- **What stays on your Mac:** the volumes you chose, shortcuts to the files on the shelf, and your iPhone's Bluetooth identifier.
- **The app is protected** against other programs injecting code, and checks its own files before using them.
- **Only download it from this repository.** A copy found elsewhere may have been modified.

</details>
