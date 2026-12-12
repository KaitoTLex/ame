inputs:
{
  pkgs,
  lib,
  ...
}:
{
  imports = [
    ./hardware-configuration.nix
    ../../modules/eduroam/iwd.nix
    ./spotify.nix
    (import ../../modules/asahi-compat inputs)
    inputs.functoros-apple-silicon.nixosModules.default
    ../../modules/deploy-target.nix
    # Trust shirakami's harmonia cache so `ame fetch` can substitute a
    # generation instead of rebuilding it. Matters most here: kanade is
    # aarch64 and gets cross-built under qemu on shirakami.
    ../../modules/ame-cache-client.nix
  ];

  nix.settings = {
    substituters = [ "https://hyprland.cachix.org" ];
    trusted-substituters = [ "https://hyprland.cachix.org" ];
    trusted-public-keys = [ "hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc=" ];
    filter-syscalls = false;
  };

  boot = {
    loader.systemd-boot.enable = true;
    loader.efi.canTouchEfiVariables = false;
    kernelParams = [ "appledrm.show_notch=1" ];
    kernelModules = [
      "ip_tables"
      "iptable_nat"
      "iptable_filter"
      "iptable_mangle"
    ];
    extraModprobeConfig = ''
      options hid_apple iso_layout=0
    '';
  };

  networking.nftables.enable = true;
  networking.firewall.trustedInterfaces = [ "waydroid0" ];

  services.udev.extraRules = ''
    KERNEL=="macsmc-battery", SUBSYSTEM=="power_supply", ATTR{charge_control_end_threshold}="90", ATTR{charge_control_start_threshold}="85"
  '';

  # virtualisation.waydroid.enable = true;

  services = {
    printing.enable = true;
    avahi = {
      enable = true;
      nssmdns4 = true;
      openFirewall = true;
    };
    tailscale.enable = true;
    logind.settings.Login = {
      HandlePowerKey = "ignore";
    };
    libinput.touchpad = {
      disableWhileTyping = lib.mkForce true;
    };
  };

  nixpkgs.overlays = lib.mkAfter [
    # avd-fw was removed from the root nixpkgs set, but the pinned Asahi
    # nixpkgs still provides it and the Apple Silicon module requires it.
    (final: prev: {
      avd-fw =
        (import inputs.functoros-apple-silicon.inputs.nixos-apple-silicon.inputs.nixpkgs {
          system = prev.stdenv.hostPlatform.system;
          config = prev.config;
        }).avd-fw;
    })
    inputs.tmux.overlays.default
    inputs.polycule-nix.overlays.default
    (final: prev: {
      waydroid = prev.waydroid.overrideAttrs (old: {
        postPatch = (old.postPatch or "") + ''
          sed -i 's/iptables_legacy=.*/iptables_legacy=/' data/scripts/waydroid-net.sh
        '';
      });
    })
  ];

  services.keyd = {
    enable = true;
    keyboards.default = {
      ids = [ "*" ];
      settings = {
        main = {
          capslock = "esc";
          leftmeta = "leftcontrol";
          leftalt = "leftmeta";
          leftcontrol = "leftalt";
          rightmeta = "leftalt";
          rightalt = "layer(rightalt)";
          y = "z";
          z = "y";
        };
      };
    };
  };

  # The Apple Silicon panel runs at its native 3024x1964 @ 120 Hz with a
  # 1.333 scale. modules/scroll.nix reads these outputs for the scroll session
  # too, so both compositors get the same mode and scale.
  home-manager.users.kaitotlex.programs.niri.settings.outputs."eDP-1" = {
    mode = {
      width = 3024;
      height = 1964;
      refresh = 120.0;
    };
    scale = 1.333333;
  };

  functorOS.desktop.scroll.enable = true;

  # Apple DCP bug on this platform: powering the panel back on after a DPMS
  # off/on cycle fails with `set_digital_out_mode returned 8000000a`, leaving
  # a black screen. Suspending while the panel is already DPMS-off then also
  # fails to bring the display back (the 8h idle suspend on 2026-11-28 came
  # back to a dead panel and needed a forced shutdown). Suspend/resume with
  # the panel still powered works, so never let DMS power the panel off and
  # let suspend do the power saving instead.
  home-manager.users.kaitotlex.programs.dank-material-shell.settings = {
    acMonitorTimeout = lib.mkForce 0;
    batteryMonitorTimeout = lib.mkForce 0;
    acPostLockMonitorTimeout = lib.mkForce 0;
    batteryPostLockMonitorTimeout = lib.mkForce 0;
    fadeToDpmsEnabled = lib.mkForce false;
  };

  nixpkgs.config.allowUnfree = true;

  programs.asahiCompat = {
    steam.enable = true;
    xilinx = {
      enable = true;
      tools = [ "vivado" ];
      includeShell = true;
    };
  };

  functorOS = {
    apple-silicon = {
      enable = true;
      peripheralFirmwareDirectory = ./firmware;

      battery.limit = {
        start = 85;
        end = 90;
      };
    };

    theming = {
      wallpaper = "${inputs.wallpapers}/vtubers/sui/nordMachi-retina.png";
      polarity = "dark";
      base16Scheme = ../../assets/schemes/nord.yaml;
    };
    system = {
      networking = {
        firewallPresets.vite = true;
        backend = "iwd";
      };
      graphics.nvidia.enable = false;
    };
    extras.gaming.enable = false;
  };

}
