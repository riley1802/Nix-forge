# Phone (Galaxy Z Fold7)

**Device:** Samsung Galaxy Z Fold7 (`rileys-z-fold7` on the tailnet) · **Last checked:** 2026-12-06

Nothing here was checked on the phone itself; it comes from the other devices' view of it and the repos.

## Tailscale
The Tailscale app keeps the phone on your tailnet, which is how it reaches every desktop and Minty address in these guides. On Dec 5 it was active but going through a relay. Turn it on in the app before opening any `*.ts.net` or `100.x` address. Plain-HTTP `ts.net` names fail in Chrome; use the tailnet IP. More: [tailscale](tailscale.md).

## KDE Connect
Paired with the desktop, Minty and the Pi. Use it for clipboard, files, notifications and a remote mouse. If a device shows unreachable, check that both are on the same Wi-Fi or tailnet and KDE Connect is open. More: [kde-connect](kde-connect.md).

## RustDesk
Control the desktop or Minty from the phone. More: [rustdesk](rustdesk.md).

## ntfy
Alerts from the desktop arrive here (deploy failures and others). More: [ntfy](ntfy.md).

## Cassini app
Your assistant app, built from the Cassini repo and talking to the hub on the desktop. Install and signing: [cassini-release-and-signing](cassini-release-and-signing.md). Hub: [cassini-hub](cassini-hub.md).

## Ledger Rush
Your game, built from the ledger-rush repo. Install and signing: [ledger-rush-release-and-signing](ledger-rush-release-and-signing.md). Export your save before reinstalling.

## Claude Code
Drive Minty's and the desktop's Claude Code from the Claude app. More: [claude-remote-control](claude-remote-control.md).

## Tested
Not checked on the phone. KDE Connect pairing was seen from Minty and the Pi on Dec 6, and Tailscale from the desktop on Dec 5.
