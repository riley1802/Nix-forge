# Minty: smaller pieces

**Device:** Minty · **Last checked:** 2026-12-06

## bluetooth-unblock
Hand-made unit `/etc/systemd/system/bluetooth-unblock.service` that runs `rfkill unblock bluetooth` once at boot, so Bluetooth isn't blocked after a restart.
```sh
systemctl status bluetooth-unblock --no-pager
```
```sh
rfkill list bluetooth
```
Check: `Soft blocked: no`. Turn it off: `sudo systemctl disable bluetooth-unblock`.

## openvpn
OpenVPN 2.6.19. `openvpn.service` is enabled but only runs `/bin/true`, and `/etc/openvpn/client` is empty, so **no VPN is set up**. To use one, put a `.conf` file in `/etc/openvpn/client/` and run `sudo systemctl enable --now openvpn-client@<name>`. Remove it: `sudo apt remove openvpn`.

## ~/voice
A git repo with a 748 MB Python environment (`~/voice/.venv`) and no README. What it does wasn't checked. See `git -C ~/voice log --oneline | head` to find out.

## Apps with no service
- **Claude Desktop:** starts at login (`~/.config/autostart`).
- **Steam:** games include MX Bikes, BeamNG, Cities: Skylines II, FS25. Mods: [MX Bikes mods](mx-bikes-mods.md).
- **Jellyfin Desktop** 2.0.0 (flatpak), the client for the desktop's [Jellyfin](jellyfin.md).
- **Spotify:** installed twice (snap and `spotify-client` deb). Remove one: `sudo snap remove spotify`.
- **AppImages:** `~/Applications/FlashStudio.AppImage`; `~/Downloads/VoiceStudio_0.5.1_amd64.AppImage` (not installed).
- **/opt:** CurseForge, Google Chrome, Docker Desktop ([Open WebUI](open-webui.md)).
- **Editors:** VS Code, VSCodium, Cursor, Thonny.

## Big folders
HF cache 148 GB, `~/flint` 69 GB, `~/polystrata` 64 GB, `~/prose-bench` 33 GB, `~/.local/share/strata` 25 GB, MX Bikes mods 18 GB. Check: `du -sh ~/.cache/huggingface ~/flint ~/polystrata ~/prose-bench`.

## Tested
Ran read-only on Minty on Dec 6, 2026:  bluetooth-unblock `status`, `is-enabled`, journal, `rfkill`; openvpn `status`, `is-enabled`. Not run: anything else here.
