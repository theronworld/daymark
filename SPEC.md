# Daymark

Product and technical spec
v0.3 | December 2026

## 1. Overview

Daymark is an open-source macOS menu bar **Desktop Habit, Calendar, Focus & Reminders Tracker** that floats a transparent editorial dashboard directly over your native macOS desktop wallpaper behind windows and desktop icons.

### Goals

* **Visible without clutter:** Your monthly habit matrix, daily sparkline, Enso completion ring, upcoming events, and reminders sit cleanly on your desktop wallpaper.
* **Permanent native wallpapers:** Pick any bundled or user-added wallpaper in Settings; macOS stores and keeps the wallpaper applied even if Daymark quits, with automatic dark/light text contrast detection.
* **Lightweight & private:** Zero idle animations, zero telemetry, 100% offline local storage.
* **Universal:** Runs on Apple Silicon and Intel Macs (macOS 14.0+).

### Non-goals

* Cloud sync, user accounts, telemetry, or iOS/iPadOS apps.

## 2. Features

### 2.1 Transparent Desktop Habit Canvas

* **Responsive full-screen overlay:** Renders transparently above the native macOS desktop wallpaper (`.desktopWindow` level) without replacing macOS Spaces or Mission Control wallpapers.
* **Desktop Icon Space (`Auto` / `Full` / `1 Col` / `2 Cols`):** Checks `~/Desktop` item count cleanly via a filesystem watcher and reserves right-edge margin so Desktop files and folders stay clear.
* **Monthly Tracker:**
  * Borderless header (personalized greeting, month title, formatted date, daily sparkline, Enso completion ring).
  * Week-grouped (`WEEK 1..W5`) monthly dot matrix with weekly percentages, streak flame badges, goals, and progress bars.
  * **Apple Calendar ("Up Next") & Reminders Below Habits:** Optional panels displaying upcoming calendar events and open reminders directly on your desktop.
* **Low overhead:** Event-driven completion bursts with PowerMonitor throttling/pausing during screen sleep, lock, covered desktop windows, Low Power Mode, or Reduce Motion.

### 2.2 Menu Bar Popover

Clicking the Daymark menu bar item opens a `470 × 580` popover split into four tabs (`Habits`, `Up Next`, `Reminders`, `Focus`):

* **Habits:** Progress bar, quick-add habit, one-click completion toggles, and fire streaks.
* **Up Next:** Upcoming and live Apple Calendar schedule for today and tomorrow.
* **Reminders:** Apple Reminders list with completion toggles, quick-add, inline editing, deletion, and custom due date & time selection (today or future dates).
* **Focus:** Pomodoro-style timer (`15m` / `25m` / `45m` / `60m`, breaks, live menu bar countdown, optional linked habit auto-completion).

### 2.3 Settings (`Daymark Settings`)

* **Habits:** Add, edit, reorder, archive/restore, and delete habits with weekly goals.
* **Focus:** Configure Focus, Short Break, and Long Break durations plus sound/auto-complete behavior.
* **Canvas:** Choose or import desktop wallpapers, adjust Light/Dark text style, toggle subtle backdrop & integrations, and access the **Create Your Own Wallpaper with AI** prompt link card.
* **General:** Display name, Launch at Login, Apple Calendar/Reminders permission status, setup guide, and local data folder shortcut.

## 3. Architecture

* `AppController`: Menu bar item + `NSPopover`, Settings window, Onboarding window, Launch at Login defaults, app lifecycle.
* `HabitStore`: Local JSON persistence (`~/Library/Application Support/Daymark/habits.json`) with atomic writes and streak/completion stats.
* `ReminderStore`: Two-way Apple Reminders (`EventKit`) integration supporting completion toggling, creation, editing, deletion, and date/time scheduling.
* `CalendarStore`: Two-way `EventKit` calendar integration for today/tomorrow upcoming events.
* `FocusTimerStore`: Focus/break timer state machine with user defaults persistence and notifications.
* `DesktopWallpaperManager`: Applies permanent macOS desktop wallpapers via `NSWorkspace` and computes image luminance for automatic dark/light overlay ink selection.
* `HabitCanvasManager` / `HabitCanvasWindow`: Hosts a transparent `WKWebView` per screen running `Daymark/Resources/Renderer/` (`index.html`, `renderer.js`).
* `DesktopSafeZone`: Watches `~/Desktop` via `DispatchSource` and reserves desktop icon space.
* `PowerMonitor`: Pauses/throttles animations on sleep/lock, covered desktop, Low Power Mode, and Reduce Motion.
