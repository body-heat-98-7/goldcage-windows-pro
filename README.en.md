# GoldCage Windows Pro Pack

[中文说明](README.md) · [Technical case study (PDF, 3 pages)](docs/GoldCage-Windows-Pro-EN-v2.pdf)

I built this unofficial Windows 11 extension for [jidouqie/goldcage](https://github.com/jidouqie/goldcage) to make a containerized Claude Code desktop easier to use on my laptop. I wanted to close the window without interrupting a task, return from the system tray, and read text clearly at 150% display scaling.

## Desktop controls

| Action | What happens |
| --- | --- |
| [Launch](windows/launch-claude.ps1) | The launcher checks prerequisites, starts Docker if needed, and opens the desktop with the tray helper. |
| [Close and restore](windows/tray-claude.ps1) | Closing the window hides it while the containers keep running. The tray icon brings the desktop back. |
| [Stop](windows/stop-claude.ps1) | A separate shortcut stops both containers and exits the tray helper. |

The [shortcut script](windows/create-shortcuts.ps1) creates the launch and stop shortcuts. Keeping those actions separate lets me decide when to release resources.

## Getting sharper text on a high-DPI display

On my **2560 × 1600, 240 Hz** laptop, Windows used 150% scaling while the streamed desktop assumed a 2× pixel ratio. Text looked soft. Matching the pixel ratio to 1.5× and setting XFCE to 144 DPI made text sharper on this display.

The [Docker Compose override](docker/compose.windows-hidpi.override.yaml) sets a **240 fps streaming target and cap** in Selkies. The panel refresh rate is 240 Hz. I did not benchmark sustained frame delivery.

## Project scope and credits

The upstream GoldCage project provides the desktop image and two-container architecture. My contributions here focus on Windows integration, display configuration, and troubleshooting documentation. This repository also includes optional network and host integration tools. Review the scripts and local settings before using them on another machine.

The [English case study](docs/GoldCage-Windows-Pro-EN-v2.pdf) covers the architecture on page 1, desktop controls on page 2, and display tuning and network diagnostics on page 3.
