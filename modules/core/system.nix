# Basics: time zone, locale, journal log cap, and compressed swap.
{ ... }:
{
  time.timeZone = "America/Chicago";
  i18n.defaultLocale = "en_US.UTF-8";
  # A long uptime was free to grow the journal to about 4 GB.
  services.journald.extraConfig = "SystemMaxUse=500M";
  # Compressed RAM swap, so a heavy job hits the disk later. The disk swap in hardware-configuration.nix stays.
  zramSwap.enable = true;
}
