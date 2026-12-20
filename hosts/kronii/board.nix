# The scroll session's monitor layout: workspaces 1-9 on the ultrawide, which
# powers off after 10 minutes idle. The connector is the one the ultrawide is
# plugged into (DP-2 as of 2026-12-07; desktop.nix matches it by
# make/model/serial). `scrollmsg -t get_outputs` lists them.
inputs:
{
  lib,
  pkgs,
  ...
}:
let
  ultrawide = "DP-2";
in
{
  home-manager.users.kaitotlex = {
    wayland.windowManager.scroll.extraConfig = ''
      ${lib.concatMapStringsSep "\n" (n: "workspace number ${toString n} output ${ultrawide}") (
        lib.range 1 9
      )}
      exec ${lib.getExe pkgs.swayidle} -w timeout 600 'scrollmsg "output ${ultrawide} power off"' resume 'scrollmsg "output ${ultrawide} power on"'
    '';
  };
}
