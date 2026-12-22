# Boot loader and kernel.
_: {
  boot.loader = {
    efi.canTouchEfiVariables = true;
    systemd-boot = {
      enable = true;
      # The menu used to keep every generation. 159 of them were still installed.
      # https://github.com/NixOS/nixpkgs/blob/6713828a351efa628b025a1adf7f43cbf8597513/nixos/modules/system/boot/loader/systemd-boot/systemd-boot.nix
      configurationLimit = 10;
    };
  };
}
