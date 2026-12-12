<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Daymark/Resources/Brand/Logo-Ivory.png" />
    <source media="(prefers-color-scheme: light)" srcset="Daymark/Resources/Brand/Logo-Obsidian.png" />
    <img alt="Daymark" src="Daymark/Resources/Brand/Logo-Obsidian.png" width="220" />
  </picture>
</p>

<p align="center">
  <strong>Your wallpaper. Now with a purpose.</strong><br/>
  An open-source, 100% offline macOS menu bar habit tracker that floats a minimalist dashboard transparently over your real desktop wallpaper — paired with Apple Calendar, Apple Reminders, and a built-in Focus timer.
</p>

<p align="center">
  <a href="https://github.com/theronworld/daymark/releases/latest"><strong>Download Latest (.dmg)</strong></a> ·
  <a href="https://superprofile.bio/vp/daymarkprompt">Get the AI Wallpaper Prompt</a> ·
  <a href="#building-from-source">Build from Source</a> ·
  <a href="LICENSE">MIT License</a>
</p>

<p align="center">
  <img src="Daymark/Resources/marketing%20images/1.png" alt="Daymark desktop habit tracker showcase" width="640" />
</p>

## Highlights

<table>
  <tr>
    <td width="33%" align="center">
      <img src="Daymark/Resources/marketing%20images/2.png" alt="Make space for what matters" width="100%" />
    </td>
    <td width="33%" align="center">
      <img src="Daymark/Resources/marketing%20images/3.png" alt="Every little step adds up" width="100%" />
    </td>
    <td width="33%" align="center">
      <img src="Daymark/Resources/marketing%20images/4.png" alt="Always there. Never in the way." width="100%" />
    </td>
  </tr>
</table>

## Features

- **Transparent Desktop Habit Canvas:** Displays your monthly habit dot matrix, daily completion sparkline, Enso completion ring, streaks, upcoming Apple Calendar events, and Apple Reminders directly on your desktop behind your windows while keeping Desktop icons clear (`Auto` / `Full` / `1 Col` / `2 Cols`).
- **Permanent Desktop Wallpapers:** Switch between bundled wallpapers (`Daymark/Resources/Wallpapers/`) or add your own images. Selected wallpapers are applied natively to macOS and persist even after quitting Daymark, with automatic Light/Dark text contrast detection.
- **Menu Bar Popover (`Habits`, `Reminders`, `Up Next`, `Focus`):**
  - **Habits:** One-click daily check-ins, progress summary, and fire streaks.
  - **Reminders:** View, complete, quick-add, edit, and delete Apple Reminders with custom due dates and times (today or future dates).
  - **Up Next:** Live today & tomorrow Apple Calendar schedule.
  - **Focus Timer:** Pomodoro-style Focus/Break timer (`15m` / `25m` / `45m` / `60m`) with live menu bar countdown and optional auto-completion of a linked habit.
- **100% Private & Local:** Zero telemetry, zero user accounts, zero cloud sync. Habits and settings stay on your Mac.

## Custom AI Wallpaper Prompt

<p align="center">
  <img src="Daymark/Resources/marketing%20images/5.png" alt="Your imagination. Your wallpaper." width="580" />
</p>

Want to turn any reference photo, artwork, car, or scene into a Daymark-ready wallpaper with the upper 70–80% kept clean and open for readability?

- Daymark's macOS app source code is completely free and open source under the [MIT License](LICENSE).
- The curated **Daymark AI Wallpaper Prompt** (designed for ChatGPT, Gemini, and reference-image generators) is available here: **[Get the Daymark AI Wallpaper Prompt](https://superprofile.bio/vp/daymarkprompt)**.

## Requirements

- macOS 14.0 (Sonoma) or newer (Apple Silicon and Intel Universal binary).
- Xcode 16+ (or Xcode 26 for macOS 26 Tahoe Liquid Glass SDK builds) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

## Building From Source

1. Install XcodeGen:
   ```bash
   brew install xcodegen
   ```
2. Generate the Xcode project and run unit tests:
   ```bash
   xcodegen generate
   xcodebuild -project Daymark.xcodeproj -scheme Daymark -destination "platform=macOS" test
   ```
3. Build a Universal Release `.dmg` locally:
   ```bash
   ./Scripts/build-dmg.sh
   ```
   The `.dmg` is written to `dist/Daymark-<version>.dmg` with an interactive `OPEN ME FIRST.html` setup guide.

### Cloud Builds (macOS 26 SDK / Liquid Glass)

Pushing to `main` or triggering [release-dmg.yml](.github/workflows/release-dmg.yml) builds the Universal Release `.dmg` on GitHub's `macos-26` runner and uploads it as the `Daymark-DMG` artifact (or attaches it to a GitHub Release on `v*` tags).

## License

Released under the [MIT License](LICENSE).
