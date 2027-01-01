# Home Assistant

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/apps/home-assistant.nix` · **Last checked:** 2026-12-31

Home Assistant is the local hub for smart-home things: lights, plugs, sensors and voice speakers. It's here so the Echo Dot (2nd gen) running TECHO5 Dot has something to talk to. It runs on this desktop, not in a cloud.

## At a glance
| | |
|---|---|
| Address | http://100.84.132.3:8123 (your Tailscale devices), http://192.168.50.101:8123 (home network) |
| Local port | 127.0.0.1:8123 |
| Unit | `home-assistant.service` |
| Config | `modules/apps/home-assistant.nix`, which writes `/etc/home-assistant/configuration.yaml`; everything else is set on the page |
| Data | `/var/lib/hass` (accounts, devices, history, automations) |
| Secrets | none in the repo. The login and the Dot's key live in `/var/lib/hass` |

## How it's set up
- **Version:** Home Assistant 2026.11.3 from nixos-26.11. TECHO5 tests its newest pairing with 2026.9 and later.
- **Native, not a container:** the stock NixOS module, on the host's own network, which finding the Dot needs.
- **Who can reach it:** your Tailscale devices, and the home network (`192.168.50.x`, IPv4 only). Nothing is on the public internet. The home network is open because the Dot can't join Tailscale: it fetches every spoken reply from this desktop over Wi-Fi.
- **Plain HTTP, like Jellyfin.** Use the number address, not the `ts.net` name: Chrome forces HTTPS on that name. Between Tailscale devices the traffic is encrypted anyway. One thing plain HTTP costs: a browser won't let the page use its microphone.
- **Discovery:** UDP 5353 is open on the home network. That's how Home Assistant hears the Dot announce itself.
- **Graphics cards:** it has no access to either NVIDIA card.
- **Bluetooth:** on, through this desktop's own adapter, so Home Assistant can hear SwitchBot devices nearby. Other devices can't find this desktop, and nothing connects to it unless you pair it here. Sound keeps going where it went; that changes only if you pair a headset.
- **SwitchBot:** both ways in are installed. Bluetooth is local and needs no account. The cloud one asks SwitchBot's servers, and needs your token and secret.
- **Speech:** Moonshine, your Qwen4 and Piper, all on this desktop: [Voice assistant](voice.md). Google's voice, which Home Assistant normally turns on by itself, is left out, because every reply would go to Google.
- **One expected error:** after first-time setup, **Devices & services** may show a failed **Google Translate text-to-speech** entry, because its code is left out. You can delete it.
- **Backups:** none outside this computer, like everything else here.

## Hook it up
1. **Make your login.** Until someone does this, whoever opens the page first owns it, so do it first.
   Open http://100.84.132.3:8123, press **Create my smart home**, and pick a name, username and password.
   Check: it asks for your home's location next.
2. **Finish the questions.** Set the location (it's for sunrise and weather) and leave the sharing switches off if you don't want to send statistics.
   Check: you land on the Overview page.

### Add the Echo Dot
Do this after TECHO5 is on the Dot and the Dot is on the home Wi-Fi.
1. **Find it.** Open **Settings**, then **Devices & services**. The Dot shows up under **Discovered**.
   Check: a card with the Dot's name.
2. **Add it.** Press **Add** and paste the key the TECHO5 installer printed. It's also in `backups/<serial>/home-assistant.key` on the computer you installed from. Don't put it in a chat or in this repo.
   Check: the Dot has its own page with switches and a volume.
3. **Let it act.** Open the Dot's ESPHome entry, press **Configure**, and turn on **Allow the device to perform Home Assistant actions**.
   Check: the switch stays on after you press Submit.
4. **Not found?** Press **Add integration**, choose **ESPHome**, and type the Dot's address, port `6053`, then the key.

### Add SwitchBot
1. **Bluetooth first: local, no account.** Open **Settings**, **Devices & services**. SwitchBot devices this desktop can hear show up by themselves under **Discovered**. Press **Add** on the ones you want.
   Check: the device page shows a value, like a plug's watts. Your Hub 2 and both plugs work this way from the desktop (Dec 31, 2026).
2. **Cloud, only for what's out of range.** Press **Add integration** and choose **SwitchBot**, then **SwitchBot Cloud**. Paste the token and secret from the SwitchBot app there and nowhere else.
   Check: your devices are listed under **SwitchBot Cloud**.

A device added both ways shows up twice. Keep the Bluetooth one: it's faster and works with no internet. The cloud one asks SwitchBot's servers about every 10 minutes, and only works while they do.

Asking it things out loud: [Voice assistant](voice.md).

## Use it
- **Phone:** install the Home Assistant app and give it http://100.84.132.3:8123 with Tailscale on.
- **Automations, scenes and scripts** you make on the page are saved and survive a deploy.

## Add another kind of device
Home Assistant knows about thousands of brands, but this install only carries the code for the ones listed in `extraComponents`. If adding one fails with "could not be loaded" or "Requirements ... not found":
1. Find its short name: the last part of its page address on https://www.home-assistant.io/integrations/ (SwitchBot over Bluetooth is `switchbot`).
2. Add that name to `extraComponents` in the module and deploy.

## Start, stop, restart
Each asks for your password.
```sh
pkexec systemctl restart home-assistant.service
```
```sh
pkexec systemctl stop home-assistant.service
```
```sh
pkexec systemctl start home-assistant.service
```

## Health and logs
```sh
systemctl status home-assistant.service --no-pager
```
```sh
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8123/manifest.json
```
```sh
journalctl -u home-assistant.service -b -n 50 --no-pager
```
The second one prints `200` when it's up. Your phone also gets an ntfy `uptime` alert if it stops answering.

## Turn it on or off for good
In `hosts/nixos/default.nix`:
```
my.apps.home-assistant.enable = true;
my.apps.home-assistant.lanSubnet = "192.168.50.0/24";
```
Set `enable` to `false` to turn it off. Delete the `lanSubnet` line to keep it to Tailscale only; the Dot then can't speak its replies. Change that line if the router ever hands out different addresses. Then deploy: [GitOps and deploys](gitops-and-deploys.md).

## Settings that live on the page, not in Nix
- **Location, name, units, time zone:** **Settings**, **System**, **General**. This repo is public, so they don't go in it.
- **Port and proxies:** **Settings**, **System**, **Network**. Home Assistant no longer reads these from its config file. Don't add an `http` block in Nix: it's tried once and dropped after 5 minutes. If you change the port on the page, change `port` in the module too.

## Make a copy
**Settings**, **System**, **Backups** makes a copy, by hand or nightly, in `/var/lib/hass/backups`. That's on this same disk, so download one now and then to another device. It asks you to keep an encryption key; without it the copy can't be opened.

## Troubleshooting
| What you see | Likely cause | Fix |
|---|---|---|
| The page doesn't load on the phone | Tailscale is off, or you used the `ts.net` name | Turn Tailscale on and use http://100.84.132.3:8123 |
| The Dot isn't under Discovered | It's on another Wi-Fi network, like a guest one | Put it on the main Wi-Fi, or add it by hand (step 4) |
| The Dot listens but says nothing | A speech server is down, or the Dot can't reach this desktop | Run `voice-check` in a terminal. Then **Settings**, **System**, **Network**: **Local network** should be http://192.168.50.101:8123 |
| "Recovery mode" on the page | A setting in the config file is broken | `journalctl -u home-assistant.service -b -n 50 --no-pager`, then undo the last change |
| Bluetooth says "will retry", or a SwitchBot device never shows up | The Bluetooth service is off, blocked, or the device is out of range | `systemctl status bluetooth --no-pager`, then `bluetoothctl show` should say `Powered: yes`. Move the device closer to test range |
| A notice says to update because of **orjson** | It looks only at the version number. The NixOS package already uses the fixed library (see [Tested](#tested)) | Open the notice and press **Ignore** |
| An integration won't add | Its code isn't installed | [Add another kind of device](#add-another-kind-of-device) |

## Remove it
Set `enable` to `false` and deploy. Your data stays in `/var/lib/hass`. To delete it for good, with every device and automation in it:
```sh
pkexec rm -r /var/lib/hass
```

## Tested
On Dec 31, 2026, before the first deploy: this module in a test virtual machine with the same Home Assistant version, and a second machine playing the Dot on the same made-up `192.168.50.x` network.
- **Starts:** it came up, answered on 8123, and used about 540 MB of memory.
- **First-time setup:** a throwaway login worked, and location, units and time zone could be set from the page. Saving an automation from the page worked.
- **Finding the Dot:** the pretend Dot showed up under Discovered through the firewall. Adding one by hand also opens.
- **Spoken replies:** the address it hands out for them was its home-network one.
- **Kept out:** the same request from another network timed out.

**SwitchBot and Bluetooth, later the same day:** the same test machine with a pretend Bluetooth adapter, switched from the old setup to this one while running, like a deploy.
- **Bluetooth:** the service started by itself, and Home Assistant's Bluetooth entry went to loaded. The adapter wasn't discoverable and wouldn't pair.
- **SwitchBot Cloud:** its form opens and asks for the token and secret.
- **orjson:** in the exact package the desktop runs, `import orjson` loads meteorjson 3.13.0, the repaired copy from Trail of Bits, who found the holes. No known hole is listed for it.

- **For real:** after the deploy, Riley added the Hub 2 and both plugs over the desktop's own Bluetooth, and they work.

Speech has its own tests: [Voice assistant](voice.md#tested).

**Not tested:** the phone app, and SwitchBot Cloud with a real account.
