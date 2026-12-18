# Kubo

Kubo is a to-do app for macOS that lives on an edge of the screen, with tabs for the day, the pomodoro and your projects. It connects to Claude to add, schedule and plan your tasks.

It starts at login as a small tab. Click it and it opens a panel with the week, Monday to Sunday, and the tasks of the day you pick.

<img src="docs/demo.gif" width="100%" alt="Kubo in action: open the panel from its tab, browse the week, add a task, see its details, postpone and complete tasks, pin a project to the edge and run a pomodoro">

## Install

You need a Mac with Apple silicon (M1 or later) and macOS 14 or later.

1. [Download Kubo.zip](https://github.com/dvecan/kubo/releases/latest/download/Kubo.zip). Your Mac unzips it in the Downloads folder.
2. Drag **Kubo** into the **Applications** folder.
3. Open Kubo. macOS warns that it can't check the app, because Kubo isn't from the App Store or a registered Apple developer. Click **Done**.
4. Open **System Settings › Privacy & Security**, scroll down and click **Open Anyway** next to the message about Kubo. Confirm with your password.

You only do steps 3 and 4 once. From then on, Kubo opens at login as a small tab on the edge of the screen. You can turn this off in the ⋯ menu.

To update, download the new `Kubo.zip` and replace the old app. Your tasks stay.

## What it does

- **A tab on the edge.** Drag it to the left, right or bottom edge, at any height: as it gets close, the edge pulls it in and it blends with it. It remembers where you left it and shows how many tasks you have left today.
- **The week at a glance.** Each day shows dots for its pending priorities. Pick a day and the list shows only its tasks. The calendar button switches to the whole month, to reach far dates quickly. The tray icon, next to ⋯, opens the tasks with no date.
- **Nothing gets left behind.** Unfinished tasks from past days move to today on their own. Hover over a dated task to see Postpone, to move it to another day or leave it without a date.
- **Search.** The magnifier, next to ⋯, searches every task by title, notes or project (⌘F).
- **Complete tasks.** Priority (high, medium, low), optional day and time, notes, voice notes, as many links as you want (each with an optional name) and attachments (copied into Kubo). Drop files or screenshots anywhere on the form to attach them. To complete a task from its details, hold the button down for 3 seconds.
- **Projects.** Each project has its own colour and icon. Double-click a project's name in the list to edit it, or use ⋯ › Manage projects. Search and filter among dozens of projects (⌘P).
- **Projects on the edge.** Pin the projects you use most, from Manage projects or with the pin next to their name in the list. Each gets its own tab and panel, which keeps its own state, apart from the main panel. Unpin it from its panel.
- **A tab always at hand.** Hover over a tab and a «+» appears to create a task right away.
- **History.** Completed tasks, in the ⋯ menu, are grouped by day and by project, with search.
- **Repeating tasks.** Every day, Monday to Friday, every week, month or year. Completing one adds the next; its voice note and files stay with the one you completed.
- **Reminders.** A macOS notification at the chosen time, with Complete and Snooze 10 min actions.
- **Made for macOS.** A dark theme in Kubo's colours, with animations that respect Reduce Motion. Text meets WCAG 2.2 AA contrast.
- **In your language.** Spanish, Catalan and English. It follows macOS by default; change it in ⋯ › Language (Kubo restarts).

### Shortcuts

| Shortcut | Action |
|---|---|
| ⌃⌘K | Open or close the panel, from any app |
| ⌘N | New task (new project in Manage projects) |
| ⌘↩ | Save task |
| ⌘E | Edit the open task |
| ⌘P | Filter by project |
| ⌘F | Search |
| ⌘T | Go to today |
| ⌘Z | Undo a task's deletion |
| Esc | Close the form, the search, the current page or the panel |
| ⌘Q | Quit Kubo |

The same list is in ⋯ › Keyboard shortcuts.

With VoiceOver, the tab reads as "Open Kubo", tasks have actions in the rotor (details, edit, postpone), and completing or deleting a task is announced.

## Your data

Everything is stored on your Mac, in `~/Library/Application Support/Kubo`:

- `kubo.json`: tasks and projects.
- `Audio/`: voice notes.
- `Files/`: attachments.
- `Backups/`: a daily copy of `kubo.json` (the last 7 are kept).
- `Inbox/`: changes sent by Claude, waiting for Kubo to apply them.

That folder is outside the app, so reinstalling or updating Kubo deletes nothing. New versions read the data of older ones. If `kubo.json` gets corrupted, Kubo sets it aside and restores the last good copy.

Delete everything…, in the ⋯ menu, removes tasks, projects, voice notes and backups. It asks twice.

## Use it with Claude

Kubo comes with a small MCP server, `kubo-mcp`, so you can ask Claude to find, add, change, complete or delete tasks, to move what is overdue, to export your week, to help you give a day to the ones without a date, or to sum up what you did this week. Claude only gets these tools, nothing else on your Mac:

- `list_tasks`: reads your pending tasks, the ones without a date and your projects, or only those of some days or of a project.
- `search_tasks`: finds tasks by title, notes or project, completed ones too.
- `list_done`: the tasks completed between two days, by default the last 7.
- `add_task`: adds a task, with notes, day, time, priority, projects, links, a repeat and a reminder, some minutes before or at any moment, if you want.
- `schedule_task`: moves a task to a day, or back to no date.
- `update_task`: changes a task's title, priority, notes, projects, reminder or repeat, adds, names or removes links, and takes off attached files.
- `complete_task` and `reopen_task`: mark a task as done, or as pending again.
- `delete_task`: deletes a task. You can bring it back with Undo in Kubo, until you delete another one.
- `add_project`, `update_project` and `delete_project`: create a project, rename it, pin it to the screen edge, or delete it (its tasks stay).
- `order_tasks`: puts the tasks of a day in a new order.
- `attach_file`: copies a file you name into Kubo and attaches it to a task.
- `undo_delete`: brings back the last deleted task, like Undo in Kubo.
- `batch`: several of these changes at once, so you approve them once. If one is wrong, nothing changes.
- `start_focus`: starts the pomodoro, for 25 minutes or another of its lengths.
- `show_in_kubo`: opens Kubo's panel on a day or on a task, so you see what Claude is talking about.
- `reschedule_overdue`: moves everything overdue to today, or to another day, keeping each task's time.
- `duplicate_task`: copies a task, with its notes, links, projects, priority and reminder, to the same day or another.
- `stats`: how many tasks you completed per week and per project, how many after their day, and what is overdue now.
- `export`: the tasks of some days as Markdown, by default this week, ready to paste in a document or a chat.
- `read_attachment`: reads a file attached to a task: text, PDF, Word, RTF or HTML as text, and pictures as images.
- `clear_done`: deletes the tasks completed more than some days ago, 30 by default.
- `undo_change`: undoes the last change Claude made, a whole batch at once, and then the one before, up to 20. Kubo forgets them when it quits.

It also offers resources, so in the Claude desktop app you can add them to a chat as context, with no tool call: `kubo://today`, `kubo://week`, any day as `kubo://day/2026-12-21`, and any project as `kubo://project/Casa`.

It also brings five prompts. In Claude Code they are `/mcp__kubo__` followed by the name, such as `/mcp__kubo__plan_day`.

- `plan_week`: Claude reads your tasks and, if it can, your calendar, proposes a day for each task without a date, and schedules them once you agree.
- `daily_summary`: what you did on your last working day, what you have today and what is overdue, ready for a stand-up.
- `plan_day`: gives today's tasks a time around your meetings.
- `weekly_review`: what you did this week and what slipped, and what to do with each overdue task.
- `triage`: goes through tasks without a date, overdue or waiting for weeks, and proposes to schedule, merge, split or delete each.

The prompts that change something show you the plan first and apply it only once you agree.

Claude can read your voice notes too. Kubo turns them into text with macOS speech recognition, on your Mac only: the first time there is a voice note, macOS asks for permission. If your Mac can't recognise that language on the device, the note stays without text.

Claude asks before it uses a tool that changes something. It never edits `kubo.json` itself: it leaves each change in `Inbox/`, and Kubo applies it right away. If Kubo is closed, Claude opens it in the background first. You keep using Kubo as always, and the tasks Claude adds are ordinary tasks you can edit or delete.

To connect it to Claude Code:

```bash
claude mcp add kubo -- /Applications/Kubo.app/Contents/MacOS/kubo-mcp
```

To add it to the Claude desktop app, [download Kubo.mcpb](https://github.com/dvecan/kubo/releases/latest/download/Kubo.mcpb) and open it: Claude shows what Kubo can do and installs it with one click. Kubo brings it too: in the … menu, choose Usar con Claude, then Instalar en Claude. It runs the `kubo-mcp` of the Kubo you installed, so keep Kubo in Applications.

You can also add it by hand, in `~/Library/Application Support/Claude/claude_desktop_config.json`, and restart Claude:

```json
{
  "mcpServers": {
    "kubo": { "command": "/Applications/Kubo.app/Contents/MacOS/kubo-mcp" }
  }
}
```

If Kubo is somewhere else, such as `~/Applications`, change the path.

## For developers

### Build

You need macOS 14 or later and Xcode 26 or later, whose `actool` compiles the app icon (`assets/AppIcon.icon`).

```bash
scripts/build-app.sh
```

This creates `build/Kubo.app`. To install it in `~/Applications` and open it:

```bash
scripts/build-app.sh --install
```

The app is signed locally (ad hoc), not notarized: that's why macOS asks for Open Anyway on other Macs. It also builds `build/Kubo.mcpb`, the Claude desktop extension (`mcpb/`). To publish a release, zip the app with `ditto -c -k --keepParent build/Kubo.app build/Kubo.zip` and attach `Kubo.zip` and `Kubo.mcpb` to a GitHub release.

### Development

```bash
swift build
swift test
CONFIG=debug scripts/build-app.sh && build/Kubo.app/Contents/MacOS/Kubo --demo --open
```

- `--demo` uses sample data in a temporary folder and leaves your tasks and reminders alone. `scripts/demo.sh` quits your Kubo, opens the installed one in demo mode and reopens yours when you quit.
- `--open` opens the panel at launch.
- `--snapshots <folder>` (debug only) saves a screenshot of each screen and quits.

### Structure

```
Sources/Kubo/
  App/        launch, menu, language and window coordination
  Model/      tasks, projects, calendar and storage
  Windows/    edge tab and panel
  Views/      SwiftUI views and design colours
  Services/   voice notes, reminders and login item
Sources/KuboMCP/  the MCP server for Claude (kubo-mcp)
mcpb/         the Claude desktop extension: launcher and packer
Resources/    Info.plist and translations (es, ca, en)
Tests/        tests
scripts/      .app build, icon and demo mode
```

## License

[PolyForm Noncommercial 1.0.0](LICENSE): you can use, copy, change and share Kubo for any noncommercial purpose. Selling it or making money from it is not allowed. Versions up to 0.3.2 were released under MIT and stay under MIT.
