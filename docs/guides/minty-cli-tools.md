# Minty command-line tools

**Device:** Minty · **Installed by hand, in `~/.local`** · **Last checked:** 2026-12-06

The coding agents and helpers in your terminal. None run as services, except Claude Code's [remote control](claude-remote-control.md).

| Tool | Version | Path | What it's for |
|---|---|---|---|
| `claude` | 2.1.325 | `~/.local/share/claude/versions/` | Claude Code. Updates itself. |
| `cursor-agent` (also `agent`) | 2026.11.22 | `~/.local/share/cursor-agent/versions/` | Cursor's terminal agent |
| `agy` | 1.5.25 | `~/.local/bin/agy` | Google Antigravity CLI |
| `zed` | 1.20.2 | `~/.local/zed.app` | Zed editor |
| `uv` / `uvx` | 0.13.5 | `~/.local/bin` | Python installs and venvs |
| `llama` | 0.3.0-dev, build 10679 | `~/.local/bin/llama` | llama.cpp CLI |
| `markitdown` | 0.1.11 | cargo (`~/.cargo/bin`) | Turns PDFs and Office files into Markdown |
| `mxb-install` | 1.0.0 | `~/.local/bin` | See [MX Bikes mods](mx-bikes-mods.md) |
| `hermes` | 0.23.4 | `~/.local/bin` | See [Hermes](hermes-agent.md) |
| `strata`, `unsloth` | | `~/.local/bin` | See [Strata Terminal](strata-terminal.md), [Unsloth](unsloth-studio-and-flint.md) |
| `opencode` | 2.4.4 | `~/.opencode/bin` (not on PATH) | See [opencode](opencode.md) |

## Check versions
```sh
for c in claude cursor-agent agy zed uv llama; do printf '%s: ' $c; $c --version 2>&1 | head -1; done
```

## Update
- `claude update`
- `cursor-agent update`
- `uv self update`
- `cargo install markitdown` (reinstalls the newest)
- Zed: **Zed → Check for Updates** in the app.
- `agy` and `llama`: reinstall the way you installed them; how wasn't recorded.

## Point an agent at local models
PolyStrata speaks the OpenAI API at `http://127.0.0.1:8090/v1` with the key in `~/.config/polystrata/api-key`. Any tool with an "OpenAI-compatible" provider setting can use it. Qwen3.6 (`qwen3.6-35b-a3b-ud-q3_k_m`) has a 128K context and also reads pictures sent as an `image_url` part; see [PolyStrata](polystrata.md). Qwen4 is `qwen4-35b-a3b-ista-iq3xxs-q8t` (old name `qwen4-35b-a3b-ud-q3_k_xl` also works). Claude Code on Qwen4 isn't set up.

## Remove one
Delete its folder or binary from the path above.

## Tested
Ran read-only on Minty on Dec 6, 2026: `--version` for claude, cursor-agent, agy, zed, uv, llama. Not run: the loop above as written, updates.
