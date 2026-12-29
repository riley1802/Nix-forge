# Qwen4 on the GTX 1660 SUPER: its own PolyStrata page, 128K of context.
# The rest of the setup is shared with the other card: agents/qwen4.nix.
# Guide: docs/guides/qwen4-desktop.md
{ config, lib, ... }:
{
  options.my.agents.qwen4-1660.enable = lib.mkEnableOption "Qwen4 on the GTX 1660 SUPER";

  config.my.agents.qwen4.servers."1660" = {
    inherit (config.my.agents.qwen4-1660) enable;
    card = "NVIDIA GeForce GTX 1660 SUPER";
    gpu = 1;
    port = 8091;
    context = 128 * 1024;
    idleUnload = 2 * 60; # like Minty's Qwen4
    # Reads prompts about 2.6 times faster on this card, which has no tensor cores.
    extraArgs = [ "--prompt-int8" ];
  };
}
