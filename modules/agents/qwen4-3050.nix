# Qwen4 on the RTX 3050: its own PolyStrata page, 256K of context.
# The rest of the setup is shared with the other card: agents/qwen4.nix.
# Guide: docs/guides/qwen4-desktop.md
{ config, lib, ... }:
{
  options.my.agents.qwen4-3050.enable = lib.mkEnableOption "Qwen4 on the RTX 3050";

  config.my.agents.qwen4.servers."3050" = {
    inherit (config.my.agents.qwen4-3050) enable;
    card = "NVIDIA GeForce RTX 3050";
    gpu = 0;
    port = 8090;
    context = 256 * 1024;
    # 30 minutes (Riley's pick, Dec 29 2026), so the voice assistant rarely waits for a load.
    idleUnload = 30 * 60;
  };
}
