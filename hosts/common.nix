inputs:
{
  pkgs,
  lib,
  config,
  ...
}:
let
  vix = inputs.nixvim.packages.${pkgs.stdenv.targetPlatform.system}.default;
  kaitoPkgs = import ../pkgs/default.nix {
    inherit pkgs;
    system = pkgs.stdenv.targetPlatform.system;
  };
in
{
  imports = [
    ../modules/hardware
    ../modules/functorOSmods
    # functorOS.desktop.scroll: swap niri for scroll, keep DMS and the keymap.
    (import ../modules/scroll.nix { inherit inputs; }).nixos
    ../modules/unifi-endpoint
  ];

  # time.timeZone = "America/Los_Angeles";
  time.timeZone = "America/New_York";
  # time.timeZone = "Asia/Taipei";
  # time.timeZone = "Asia/Tokyo";
  system.stateVersion = "27.05";
  nixpkgs.config.allowUnfree = true;
  # gtk2 is marked broken ahead of its removal (nixpkgs#410814), but Vivado
  # still loads it from nix-xilinx's xilinx-shell FHS env. Warn, don't refuse.
  nixpkgs.config.problems.handlers."gtk+".broken = "warn";
  # Kernel-module aggregator: tolerate modules without signing certs. See the file.
  # polars fix must land after functorOS's own overlay, hence mkAfter.
  nixpkgs.overlays = lib.mkAfter [
    (import ../modules/kmod-aggregator-fix.nix)
    (import ../modules/polars-libgit2-fix.nix)
    (import ../modules/crab-hole-jemalloc-fix.nix)
    inputs.boxflat-fh6.overlays.default
  ];

  # kaitoPkgs is mostly desktop apps; headless hosts pick their own tools.
  # zellij is just installed, not enabled as a service.
  environment.systemPackages = [
    vix
    pkgs.zellij
  ]
  ++ lib.optionals config.functorOS.desktop.enable kaitoPkgs;

  users.users.kaitotlex.extraGroups = [ "dialout" ];

  programs.command-not-found.enable = lib.mkForce false;

  # functorOS sets home-manager.backupFileExtension = "backup", but apps that
  # replace their own linked config (Vesktop/Vencord rewrite settings.json)
  # leave a real file in the way again after every switch. The first
  # activation moves it to *.backup; the next refuses to clobber that backup
  # and home-manager-<user>.service fails outright. Keep the newest copy.
  home-manager.overwriteBackup = true;

  # PipeWire's X11 bell module segfaults when its display goes away, so every
  # Xwayland exit took all the audio down with it. Nothing here needs the bell.
  services.pipewire.extraConfig.pipewire."99-no-x11-bell"."context.properties"."module.x11.bell" =
    false;

  functorOS = {
    flakeLocation = "/home/kaitotlex/.config/ame";
    config.allowUnfree = true;
    defaultEditor = vix;
    formFactor = "laptop";
    # niri stays installed next to scroll (functorOS.desktop.scroll, per host),
    # and DMS keeps its niri integration; hosts that log into scroll anyway.
    desktop.niri.enable = lib.mkDefault true;
    desktop.localization.chinese = {
      input.enable = true;
      script = "traditional";
    };
    system = {
      audio.prod.enable = false;
      networking.cloudflareNameservers.enable = true;
    };
  };
}
