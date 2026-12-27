<div align="center">
<img src="docs/icon.png" width="104" alt="">

# Moppy

**The Mac app that quits what you forgot.**

[See it move](https://serializer.github.io/moppy/) · [Install](#install) · [Use it from an agent](#use-it-from-a-coding-agent)

<img src="docs/shots/cleanup.webp" width="408" alt="Moppy's panel. Idle Gradle is stopped, a mop sweeps across, the dots line up behind it and the score rises from 71 to 92.">
</div>

An app you opened on Monday. Tabs from last week. A dev server, a simulator or a build tool nobody is using. Moppy sits in your menu bar, checks every five minutes, and tells you when something needs you.

| | |
|---|---|
| <img src="docs/shots/overview.webp" alt="Overview, with an hour of memory, CPU, GPU and network use"><br>**An hour at a glance.** Memory, CPU, GPU and network, with the busiest app for each. | <img src="docs/shots/agents.webp" alt="Agents, with the processes each session started"><br>**Who started what.** Each agent session, and what it left behind. |
| <img src="docs/shots/automations.webp" alt="Automations, written as sentences"><br>**Automations.** Cleanups that repeat, written as sentences. | <img src="docs/shots/features.webp" alt="Features, each with a switch and a time limit"><br>**Your limits.** Change how long things can sit, or turn them off. |

## How it decides

A Mac can't tell whether another program has failed. So Moppy looks for evidence that holds for any tool: its parent has quit, it's doing nothing, it keeps crashing, or its program is gone. When that isn't enough to be sure, Moppy asks you.

## Score

The menu bar shows a score out of 100 for how strained your Mac is. Swap, heat and leftovers that are still running lower it. So do macOS's memory warnings, CPU and GPU use, but only as five-minute averages, so a quick build doesn't. Things that only take up disk space don't count.

The dots show the same thing. They line up when your Mac is calm, and drift apart as the score drops. The mop in the menu bar shows it too: its eyes are open when things are good, half closed when they're fair, and worried when your Mac is strained.

Open the panel for live memory, CPU, GPU and network use, with the busiest app for each where macOS reports it.

When memory is tight, the panel lists what's using the most, what has just grown, and a button to quit an app, restart Chrome or shut down a simulator. Click **Memory** to see the list at any time. The sizes include memory that macOS has compressed or swapped, so they can add up to more than your Mac has.

## What it does

The times and sizes below are the ones Moppy starts with. You can change most of them in Settings, under **Features**.

On its own:

- Stops Gradle and Kotlin daemons after 30 idle minutes, if no build is running.
- Stops leftovers you've told it to always stop.
- Runs automations you've set to act without asking.

Moppy waits to see that things really stop, and tells you if they don't. For an hour you can undo stopping a server, simulator or container, or removing a worktree or login item.

It also shows which coding agent started each server or leftover. Claude Code and Codex mark what they start. For other agents, Moppy has to be open while the agent is running.

With one click:

- Stop leftovers from any tool: background processes that are idle, over 12 hours old, and whose parent has quit. If the agent session that started one has ended, 30 minutes is enough. macOS, launchd services, open apps and terminal sessions such as tmux are left out.
- Stop a dev server that has been up for over 6 hours, is idle, and has nothing connected to it. The panel also lists every dev server with its project and ports.
- Stop a Docker container with no real activity for 3 hours. Its data is kept. Moppy also offers to quit Docker Desktop or OrbStack after 3 hours with no containers.
- Stop a coding agent, such as Claude Code or Codex, that has done nothing for 2 hours.
- Stop idle helpers from Bazel, .NET, Rails Spring, Ollama, Jupyter and other tools it knows.
- Move old git worktrees to the Trash. You choose which ones. They must be unused for a week, with everything committed. Moppy can search your whole home folder for git projects, or one folder you choose.
- Close Chrome tabs you haven't opened for 3 days. This is off until you turn it on in Settings, and Moppy never stores page addresses.
- Quit an app that's still open but hasn't been in front for 2 days, if it uses over 300 MB.
- Shut down a simulator that has been on for over 6 hours, or for 1 hour if it has no window and nothing is connected to it.
- Stop anything running without a window: simulators with the Simulator app closed, Android emulators, headless browsers and other programs started as headless. The panel lists them all, with their memory and who started them. It lists virtual machines too, but can't stop those.
- Delete a simulator created after Moppy was set up.
- Restart Chrome when it uses more than 8 GB.
- Remove login items whose program no longer exists.
- Review caches when they pass 10 GB.

It also tells you when:

- A tool runs more copies than it needs, such as Gradle on several versions of Java, or Bazel in many workspaces.
- Chrome's Memory Saver is off.
- More than 6 GB of memory has been swapped to disk.
- An app has crashed 3 times in a week.
- A process has kept a CPU core busy for 10 minutes and no build is running.
- A process's memory has climbed for 3 hours without coming back down.
- Uploads have averaged over 1 MB/s for the last few minutes.

The first time you open Moppy, it helps you choose what to look for and what it can access. You can change all of it in Settings, where you can also see what Moppy has cleaned up.

By default, the panel opens over your other windows only when the score is under 60, or when an agent or automation needs your OK. For anything else, the menu bar icon gets a dot. In Settings, under **General**, you can change this to always or never. A click anywhere else closes the panel, unless you turn that off there.

The panel starts small, with your score and how many things need a look. Click it to see everything. To have it open in full, change **Panel size when it opens** under **General**.

To turn off the automatic part, use the **Clean up automatically** switch in the panel. Automations then ask first too.

Moppy makes one network request a day, to check for updates to Mole: it asks Homebrew's public catalogue for the latest version. It needs no privacy permissions, except for the two features you turn on yourself: Chrome tabs and worktrees.

## Automations

An automation repeats a cleanup for you. In Settings, under **Automations**, choose when it runs:

- every day at a time you pick
- once something has been idle for a number of hours
- when the agent session that started something ends
- when the score drops below 60

Then choose what it covers: dev servers, leftovers, build tools, simulators, containers or worktrees. New automations ask first until you choose otherwise. They leave alone anything that's busy, connected to something, or part of a running build. They never touch coding agents, browser tabs, apps or files outside worktrees.

You can also pause a dev server from the panel, for a few hours or until you resume it. Paused things are remembered only while Moppy is open, because restarting a server needs its environment, which can hold secrets, and Moppy doesn't write that to disk.

The first time Moppy restarts a server in your Documents, Desktop or Downloads folder, macOS asks whether Moppy can use that folder. The server waits until you allow it.

## Storage

The Storage page in Settings clears caches and logs, removes old installers, build output and apps, and shows what's using space. You see everything first and choose what goes.

- Installers, build output and apps move to the Trash.
- Caches are deleted for good. Items you untick are kept, now and next time.
- Build output is listed only if git ignores it and the project hasn't been used for two weeks.

Clearing caches and browsing your disk use [Mole](https://github.com/tw93/Mole), a separate open-source program under GPL-3.0. Homebrew installs it along with Moppy, or on Intel and macOS 14, when you first open one of those pages. Moppy runs Mole without including or changing its code, and isn't connected with the Mole project.

## Use it from a coding agent

Moppy includes an MCP server, so an agent can check your Mac before it starts more work. Connect Claude Code or Codex in Settings, under **Agents**, or run:

```sh
claude mcp add moppy --scope user -- ~/Applications/Moppy.app/Contents/MacOS/Moppy --mcp
```

It has these tools:

- `moppy_status` returns the score, live use, whether there's room for more subagents, and what could be cleaned up.
- `moppy_cleanup` cleans up one of those items after you approve it.
- `moppy_pause` and `moppy_resume` stop a server, simulator or container for now and start it again later.
- `moppy_automation` lists, creates and removes automations. An agent can make one that ends with its task, and can remove only its own.
- `moppy_preview_rule` and `moppy_add_rule` test a rule and add it after you approve.
- `moppy_check_request` checks for your answer, when the request went to Moppy's panel.

You can approve in the agent's own chat, so this also works when you're away from your Mac. If the agent can't ask you there, the request appears in Moppy's panel.

Moppy relies on the agent to report your chat approval honestly. To require a click in the panel instead, turn off **Approve in chat** in Settings.

Agents can clean up only items Moppy has found, not any process they name, and never themselves. Tab titles aren't shared with them.

## Install

You need macOS 14 or later. [Mole](https://github.com/tw93/Mole), which clears caches and browses your disk, is installed for you.

```sh
brew install serializer/tap/moppy
moppy
```

Homebrew downloads it ready to run. `moppy` opens the app. To build it yourself instead, you need Xcode:

```sh
git clone https://github.com/serializer/moppy
cd moppy
./build.sh
open ~/Applications/Moppy.app
```

To start it with your Mac, turn on **Open at login** in Settings, under **General**.

## Rules

Moppy knows how some tools behave, and you can teach it more. In Settings, under **Rules**, add a rule by hand or import one. You can also ask a connected agent, for example: "Create a Moppy rule for our build server."

To share your rules, export them as a `.moppyrules` file:

```json
{
  "moppy_rules": 1,
  "rules": [
    {
      "name": "Asset watcher",
      "kind": "helper",
      "note": "Rebuilds images as you edit. Starts again with the dev server.",
      "program": "node",
      "contains": ["asset-watcher"],
      "source": "https://example.com/docs"
    }
  ]
}
```

A rule needs `program`, `contains`, or both, and everything given has to match. `source` is optional.

Shared rules are limited on purpose. Moppy shows what a rule matches before you add it, and asks every time before it stops something because of one. Rules that are too broad are refused. They never apply to macOS, apps, background services, terminals or coding agents.

The built-in rules are in [`rules.json`](Sources/MoppyCore/Resources/rules.json). To suggest one, link to documentation that supports it.

## Develop

```sh
swift test
dist/Moppy.app/Contents/MacOS/Moppy --report          # print findings as if everything were idle, change nothing
dist/Moppy.app/Contents/MacOS/Moppy --render out      # draw the panel in each state, with made-up data
```

To release a version, change `VERSION` in `build.sh`, commit it, and push a matching tag:

```sh
git tag v0.2.0 && git push origin main v0.2.0
```

GitHub then runs the tests, builds the app, publishes the release, checks that it installs with Homebrew and updates the tap.

## License

Moppy is available under the [MIT License](LICENSE). The website's fonts are under the [SIL Open Font License](docs/fonts/LICENSES.txt).
