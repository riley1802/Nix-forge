# ntfy inside the whats-running VM test, set up like the desktop's: the apps
# user may only publish to "uptime", the phone user may only read it. Its own
# file, so the page can trace ntfy-sh to the file that turns it on.
# Test-only sign-ins; nothing real.
{ lib, ... }:
let
  token = "tk_" + lib.concatStrings (lib.replicate 14 "a1") + "b";
  appsHash = "$2a$10$5LhYMmU5RRqmMYPfn2/bLuF4Xv5Rf2u3v7kc.0p502B1TQjHrNrfG"; # vm-apps-word
  phoneHash = "$2a$10$9fZeheDQGzOf4iT2X7Sh3.Wz8Whr5IPx7NdCdHcYJb7JgJUWfgDoa"; # vm-phone-word
in
{
  services.ntfy-sh = {
    enable = true;
    settings = {
      base-url = "http://machine";
      listen-http = "127.0.0.1:2586";
      auth-default-access = "deny-all";
      auth-users = [
        "apps:${appsHash}:user"
        "phone:${phoneHash}:user"
      ];
      auth-access = [
        "apps:uptime:write-only"
        "phone:uptime:read-only"
      ];
      auth-tokens = [ "apps:${token}" ];
      # The test polls as the phone every second; ntfy would rate-limit that.
      visitor-request-limit-exempt-hosts = "127.0.0.1";
    };
  };
  # As on the desktop (services/ntfy). It also makes the page expect ntfy to run.
  systemd.services.ntfy-sh.serviceConfig.Restart = "on-failure";
  # The same shape as the desktop's ntfy-passwords secret.
  environment.etc."ntfy-test-token" = {
    text = "phone_password = vm-phone-word\napps_token = ${token}\n";
    mode = "0400";
  };
}
