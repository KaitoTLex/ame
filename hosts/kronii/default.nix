# kronii: Threadripper 9970X FPGA build server, and since 2026-11 a desktop
# too. The ASUS VG34VQL3A ultrawide (and the VG249 1080p, when plugged in)
# hang off an RTX 5070 (cooling.nix sets up its driver). Two GT 710s also sit
# in the box; they are Kepler, which no driver here supports, so they stay
# dark. Formerly ServOS, then headless. The print-farm hub moved to the
# changhua appliance on 2026-12-01 (koyori.nix keeps its settings, switched
# off). The Arc Pro B60 and the Tesla V100 are gone, and with them the local
# LLM (llm.nix, bifrost.nix; removed 2026-12-03).
#
# Built from this checkout: `nh os switch .` in ~/.config/ame (alias nixr).
# airi and koyori aren't published, so their checkouts only
# exist on kronii; flake.nix takes them as local inputs that only this host
# evaluates (see unpublished.nix). That is why kronii isn't in shirakami's
# `ame` host list: nothing else can resolve those inputs.
#
#   boot.nix         kernel and Secure Boot (lanzaboote)
#   storage.nix      btrfs mount options and scrubbing
#   network.nix      bonded LAN link, tailscale exit node, firewall
#   dns.nix          ad-blocking DNS for the tailnet (unbound + crab-hole)
#   ssh.nix          who can log in, as kaitotlex and as root
#   cooling.nix      NVIDIA driver (RTX 5070) and chassis fans (fantui.py)
#   desktop.nix      niri and scroll, monitors, keyd, audio, gaming, apps
#   board.nix        scroll: workspaces and idle power-off on the ultrawide
#   unpublished.nix  the two local inputs' modules, configured by
#     airi.nix         services.airi: Vivado and the bench harness
#     koyori.nix       services.koyori: the print-farm hub (off; on changhua)
inputs:
{
  pkgs,
  lib,
  config,
  ...
}:
{
  imports = [
    ./hardware-configuration.nix
    ../../modules/server.nix
    inputs.lanzaboote.nixosModules.lanzaboote
    ./boot.nix
    ./storage.nix
    ./network.nix
    ./dns.nix
    ./ssh.nix
    ./cooling.nix
    (import ./desktop.nix inputs)
    (import ./board.nix inputs)
    (import ./unpublished.nix inputs)
  ];

  # Installed on 26.05; modules/common.nix's 26.11 is for newer installs.
  system.stateVersion = lib.mkForce "26.05";

  functorOS.flakeLocation = lib.mkForce "/home/kaitotlex/.config/ame";

  # An ultrawide wallpaper (1935x812) from the wallpapers input, with the
  # Suisei scheme.
  functorOS.theming = {
    wallpaper = "${inputs.wallpapers}/ultrawide/ui-jan.png";
    polarity = "dark";
    base16Scheme = ../../assets/schemes/suisei.yaml;
  };

  # Synthesis/implementation runs want every core clocked up, and airi-bench
  # results assume it. With amd-pstate active this also pins EPP to
  # performance. power-profiles-daemon would fight the governor.
  powerManagement.cpuFreqGovernor = "performance";
  services.power-profiles-daemon.enable = lib.mkForce false;

  # ECC and PCIe error logging.
  hardware.rasdaemon.enable = true;

  # sudo is run0 on functorOS hosts, and its polkit prompt for a local session
  # times out while nh waits: `nh os switch` then dies with
  # "Failed to start transient service unit: Connection timed out". This is a
  # single-user desktop; skip the prompt so switches (and the ame deploys it
  # runs) don't depend on clicking a dialog. Equivalent to passwordless sudo.
  security.run0.wheelNeedsPassword = false;

  environment.systemPackages = with pkgs; [
    # ssh from kitty (TERM=xterm-kitty) needs its terminfo here, for root too.
    kitty.terminfo
    sbctl
    numactl
    hwloc
    lm_sensors
    dmidecode
    edac-utils
    config.boot.kernelPackages.cpupower
    pre-commit
    # FPGA/HDL work; Vivado itself comes from airi.
    verilator
    gnumake
    cmake
    claude-code
  ];
}
