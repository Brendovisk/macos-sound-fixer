<img src="docs/icon.png" width="96" alt="Sound Fixer icon">

# macos-sound-fixer

A small macOS menu bar app that stops AirPods, or any Bluetooth headset, from taking
over your microphone input.

When a Mac uses the AirPods microphone, Bluetooth switches to call mode and playback
quality drops sharply. macOS often selects that microphone by itself when AirPods
reconnect. Sound Fixer switches the input back to the mic you prefer.

<img src="docs/screenshot.png" width="372" alt="Sound Fixer menu with the current input, preferred mic list, Pause and Quit">

## What it does

- If a Bluetooth mic becomes the default input, it switches to your preferred mic,
  or to the built-in mic when the preferred one is unplugged.
- When the preferred mic is plugged back in, it becomes the input again.
- Any other mic you pick by hand is left alone.

It uses only Apple frameworks, never records audio, and makes no network requests.

## Install

Requires the Xcode Command Line Tools (`xcode-select --install`).

    git clone https://github.com/Brendovisk/macos-sound-fixer.git
    cd macos-sound-fixer
    ./install.sh

This builds the app, copies it to `/Applications/Sound Fixer.app`, and starts it now
and at every login. Developed on macOS 27; other versions are untested.

## Use

Click the mic icon in the menu bar to choose your preferred mic, pause, or quit.

- **Pause** lets you use the AirPods mic on purpose. It resets when the app restarts.
- **Quit** lasts until the next login. To start it sooner, open Sound Fixer from
  Spotlight or Applications.

To list microphones from the terminal (`*` marks the current input):

    "/Applications/Sound Fixer.app/Contents/MacOS/macos-sound-fixer" --status

## Limitation

Apps with their own mic setting, such as Zoom or Discord, can still open the AirPods
mic. Set them to your preferred mic or to the system default.

## Uninstall

    ./uninstall.sh
