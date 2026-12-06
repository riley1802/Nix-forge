# Unsloth Studio and the old Flint servers

**Device:** Minty · **Installed by hand** · **Last checked:** 2026-12-06

Before PolyStrata, Flint ran in Unsloth Studio (port 8888) or its own llama-server (port 8080). Both are off and disabled since Dec 5; [PolyStrata](polystrata.md) replaced them. Files are kept.

## At a glance
| | Unsloth Studio | flint (llama-server) |
|---|---|---|
| Unit | `unsloth-flint.service` (user) → `~/flint/bin/start-unsloth.sh` | `flint.service` (user) → `~/flint-llamacpp/start-flint.sh` |
| Port | 8888 | 8080 |
| Settings | `~/flint/env.sh`, `~/flint/tuned.env` | key file `~/.config/flint/llama-key` |
| State | disabled, inactive | disabled, inactive |
| Other | deb `unsloth` 0.1.801-beta, CLI `unsloth` 2026.12.3, data `~/.unsloth/studio` (8 GB), config `~/.config/ai.unsloth.studio`, menu entries "Unsloth Studio" and "Unsloth Studio Flint" | |

## Use one again
Stop PolyStrata first, since they'd fight over the GPU:
```sh
systemctl --user stop polystrata && systemctl --user start unsloth-flint
```
Swap back: `systemctl --user stop unsloth-flint && systemctl --user start polystrata`. Same pattern for `flint`.

Anything still pointing at 8080 or 8888 is broken while these are off. [Hermes](hermes-agent.md) points at 8888.

## Health and logs
```sh
systemctl --user status unsloth-flint flint --no-pager
```
```sh
journalctl --user -u unsloth-flint -n 20 --no-pager
```

## Remove them
```sh
systemctl --user disable unsloth-flint flint
```
Then delete the two unit files and `~/flint-llamacpp`. `sudo apt remove unsloth` and delete `~/.unsloth` (8 GB). `~/flint` (69 GB) holds `bench-qwen4` test files and reports; check before deleting.

## Tested
Ran read-only on Minty on Dec 6, 2026: `status`, `is-enabled`, journal for both, `ss :8080` and `:8888` (nothing listening), `unsloth --version`. Not run: start/stop/swap.
