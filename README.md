# Tidy

A small macOS menu bar app that cleans up after development tools. It checks every five minutes, and shows a floating panel when something needs you.

## What it does

On its own:

- Stops Gradle and Kotlin daemons after 30 idle minutes, if no build is running.
- Stops Firebase Crashlytics symbol uploads that have been stuck for over a day.

With one click:

- Shut down a simulator that has been on for over 6 hours.
- Delete a simulator created after Tidy was set up.
- Restart Chrome when it uses more than 8 GB.
- Open [Mole](https://github.com/tw93/Mole) in Terminal when build caches pass 10 GB. It shows a preview and asks before deleting.

It also tells you when more than 6 GB of memory has been swapped to disk.

To turn off the automatic part, clear **Clean up automatically** in the panel. The limits are in `Sources/TidyCore/Rules.swift`.

Tidy makes no network requests and needs no privacy permissions.

## Install

You need macOS 14 or later and Xcode. Mole is optional: `brew install mole`.

```sh
./build.sh
open ~/Applications/Tidy.app
```

To start it with your Mac, choose **Open at login** in the panel's **⋯** menu.

## Develop

```sh
swift test
dist/Tidy.app/Contents/MacOS/Tidy --report          # print findings, change nothing
dist/Tidy.app/Contents/MacOS/Tidy --render out.png  # draw the panel, with one sample simulator
```
