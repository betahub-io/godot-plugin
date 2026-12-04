# Changelog

## 0.1.0 (2026-12-04)

The first release: BetaHub's in-game report form for Godot 4.7, the same form as the Unity and Unreal plugins.

- A full-screen report form over the game: bug or suggestion, description, steps, attachments to tick or leave
  out, a full-screen preview of each, the report's link and an optional email after sending.
- Keyboard, mouse and controllers, with the buttons of the device used last (keyboard, Xbox, PlayStation,
  Switch).
- Screenshot of the moment, the game log, and on Windows the last 60 seconds of play as video (FFmpeg included).
- Reports upload in the background under a progress toast; BetaHub publishes a report whose own publish is lost.
- Six themes and a studio theme derived from an accent, a tint and a mode.
- Project Settings > General > Betahub, the `BetaHub` autoload: `open_report_form()`, custom fields, signals.
