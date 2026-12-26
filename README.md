# Tidy

A small macOS menu bar app that cleans up after development tools. It checks every five minutes, and shows a floating panel when something needs you.

## Score

The menu bar shows a score out of 100 for how strained your Mac is. Swap, memory pressure, heat and leftovers lower it. So do CPU and GPU use, but only as five-minute averages, so a quick build doesn't.

Open the panel for live memory, CPU, GPU and network use, with the busiest app for each where macOS reports it.

## What it does

On its own:

- Stops Gradle and Kotlin daemons after 30 idle minutes, if no build is running.
- Stops Firebase Crashlytics symbol uploads that have been stuck for over a day.

With one click:

- Stop leftovers from any tool: background processes that are idle, over 12 hours old, and whose parent has quit. macOS, launchd services, open apps and terminal sessions such as tmux are left out.
- Quit an app that's still open but hasn't been in front for 2 days, if it uses over 300 MB.
- Shut down a simulator that has been on for over 6 hours.
- Delete a simulator created after Tidy was set up.
- Restart Chrome when it uses more than 8 GB.
- Open [Mole](https://github.com/tw93/Mole) in Terminal when build caches pass 10 GB. It shows a preview and asks before deleting. If Mole is missing, it offers to install it with Homebrew.

It also tells you when:

- More than 6 GB of memory has been swapped to disk.
- A process has kept a CPU core busy for 10 minutes and no build is running.
- Uploads have averaged over 1 MB/s for the last few minutes.

To turn off the automatic part, clear **Clean up automatically** in the panel. The limits are in `Sources/TidyCore/Rules.swift`.

Tidy makes no network requests and needs no privacy permissions.

## Install

You need macOS 14 or later and Xcode. Mole is separate and optional.

```sh
./build.sh
open ~/Applications/Tidy.app
```

To start it with your Mac, choose **Open at login** in the panel's **⋯** menu.

## Develop

```sh
swift test
dist/Tidy.app/Contents/MacOS/Tidy --report          # print findings as if everything were idle, change nothing
dist/Tidy.app/Contents/MacOS/Tidy --render out.png  # draw the panel, with one sample simulator
```
