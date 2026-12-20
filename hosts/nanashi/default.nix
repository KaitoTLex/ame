inputs:
{
  pkgs,
  lib,
  config,
  modulesPath,
  ...
}:
let
  # Read by the nix-xilinx wrappers via ~/.config/xilinx/nix.sh (see below).
  xilinxInstallDir = "/home/kaitotlex/xilinx";
  xilinxVersion = "2026.1";
in
{
  imports = [
    "${modulesPath}/installer/scan/not-detected.nix"
    ../../modules/eduroam
    ../../modules/deploy-target.nix
    # Trust shirakami's harmonia cache so `ame fetch` can substitute a
    # generation instead of rebuilding it.
    ../../modules/ame-cache-client.nix
  ];

  # Lenovo laptop, Intel CPU + iGPU. The NVMe moved over from the ASUS TUF A14
  # (FA401EA, Strix Halo) in 2026-12; the AMD/ASUS version is ec19da6. Diff this
  # against `nixos-generate-config --show-hardware-config` run on the Lenovo.
  # No hardware-configuration.nix: that config lives here.
  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
  hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;

  boot = {
    initrd.availableKernelModules = [
      "nvme"
      # Lenovo ships Intel VMD ("Intel RST"/"VMD controller") on. With it on,
      # the NVMe sits behind VMD and the initrd can't find cryptroot without it.
      "vmd"
      "ahci"
      "xhci_pci"
      "thunderbolt"
      "usb_storage"
      "uas"
      "usbhid"
      "sd_mod"
      "rtsx_pci_sdmmc"
    ];
    initrd.kernelModules = [ ];
    kernelModules = [ "kvm-intel" ];
    # Latest mainline from nixpkgs (7.3.5 at the time of writing). The old
    # nixpkgs-linux71 pin existed for an xHCI/IXO22 audio-crackling regression
    # on 7.2; revisit if that reappears on this hardware. The TTM swapout
    # workaround is gone too: upstream's fix is in 7.3.5.
    kernelPackages = pkgs.linuxPackages_latest;
    # No cpufreq params: intel_pstate is active by default and
    # power-profiles-daemon drives EPP.

    # With no country set, every disconnect drops cfg80211 back to the world
    # regdom, which turns 6 GHz off mid-roam, and wpa_supplicant's roam to the
    # AP's 6 GHz radio then always fails.
    extraModprobeConfig = ''
      options cfg80211 ieee80211_regdom=US
    '';
    loader = {
      systemd-boot.enable = true;
      efi.canTouchEfiVariables = true;
      timeout = 3;
    };
  };

  # VA-API for the Intel iGPU (iHD driver, Broadwell and newer).
  hardware.graphics.extraPackages = [ pkgs.intel-media-driver ];

  # eDP overclock TEST HARNESS (temporary). i915 only reads the panel EDID at
  # driver init, so the EDID override goes on the kernel command line
  # (drm.edid_firmware). p14s-test.bin keeps the stock 1920x1200@60 preferred,
  # so boot, fbcon and the compositor default are unchanged; the candidates
  # (64-73 Hz, all within the 2 x HBR link at 8 bpc) become alternate fixed
  # modes to switch to at runtime. Built by edid/mkedid.py; see its header.
  hardware.display = {
    edid.packages = [
      (pkgs.runCommand "edid-p14s" { } ''
        install -Dm444 ${./edid/p14s-test.bin} $out/lib/firmware/edid/p14s-test.bin
      '')
    ];
    outputs."eDP-1".edid = "p14s-test.bin";
  };

  # LUKS -> btrfs (home/nix subvolumes), addressed by GPT partlabel. Install:
  #   parted /dev/nvme0n1 -- mklabel gpt
  #   parted /dev/nvme0n1 -- mkpart ESP fat32 1MiB 1GiB set 1 esp on
  #   parted /dev/nvme0n1 -- mkpart cryptroot 1GiB 100%
  #   mkfs.fat -F32 -n BOOT /dev/disk/by-partlabel/ESP
  #   cryptsetup luksFormat /dev/disk/by-partlabel/cryptroot
  #   cryptsetup open /dev/disk/by-partlabel/cryptroot cryptroot
  #   mkfs.btrfs -L nixos /dev/mapper/cryptroot
  #   mount /dev/mapper/cryptroot /mnt
  #   btrfs subvolume create /mnt/home && btrfs subvolume create /mnt/nix
  #   mount -o subvol=home /dev/mapper/cryptroot /mnt/home
  #   mount -o subvol=nix  /dev/mapper/cryptroot /mnt/nix
  #   mount --mkdir /dev/disk/by-partlabel/ESP /mnt/boot
  #   nixos-install --flake .#nanashi
  boot.initrd.luks.devices.cryptroot.device = "/dev/disk/by-partlabel/cryptroot";
  fileSystems = {
    # noatime: relatime still wakes the NVMe once a day per file read.
    "/" = {
      device = "/dev/mapper/cryptroot";
      fsType = "btrfs";
      options = [ "noatime" ];
    };
    "/home" = {
      device = "/dev/mapper/cryptroot";
      fsType = "btrfs";
      options = [
        "subvol=home"
        "noatime"
      ];
    };
    "/nix" = {
      device = "/dev/mapper/cryptroot";
      fsType = "btrfs";
      options = [
        "subvol=nix"
        "noatime"
      ];
    };
    "/boot" = {
      device = "/dev/disk/by-partlabel/ESP";
      fsType = "vfat";
      options = [
        "fmask=0077"
        "dmask=0077"
      ];
    };
  };

  # General-purpose swap. Kept after dropping hibernation (it's still useful
  # under memory pressure); nothing suspends to it anymore.
  swapDevices = [
    {
      device = "/swapfile";
      size = 32768; # MiB
    }
  ];

  # Suspend to RAM only. No suspend-then-hibernate: hibernation powers the
  # machine off, so resume has to unlock LUKS again and re-reads the whole
  # image from the NVMe. With plain suspend the session stays in RAM, DMS's
  # lock screen is what you come back to, and the disk is never written.
  services.logind.settings.Login = {
    HandleLidSwitch = "suspend";
    HandleLidSwitchExternalPower = "suspend";
    HandleLidSwitchDocked = "ignore";
  };

  systemd.sleep.settings.Sleep = {
    # s2idle: works everywhere; most current Intel laptops have no S3 anyway.
    SuspendState = "freeze";
  };

  # Lenovo publishes BIOS/EC/dock firmware to LVFS.
  services.fwupd.enable = true;

  # Goodix 27c6:6594 (libfprint's goodixmoc driver). Keep password fallback
  # and opt in only interactive PAM services instead of enablePam's default
  # of adding fprintd to every PAM service, including background ones.
  services.fprintd = {
    enable = true;
    enablePam = false;
  };
  security.pam.services = {
    # ly has no auth stack of its own: it substacks `login`. NixOS puts
    # pam_fprintd ahead of pam_unix, so after you submitted a password ly
    # still sat on the reader until a finger or the fprintd timeout. Check
    # the password first instead: a typed password logs straight in, and an
    # empty (or wrong) one falls through to the fingerprint reader. Same for
    # TTY logins, which use this stack directly.
    login = {
      fprintAuth = true;
      rules.auth.fprintd.order = config.security.pam.services.login.rules.auth.unix.order + 10;
    };
    swaylock.fprintAuth = true;
    polkit-1.fprintAuth = true;
    systemd-run0.fprintAuth = true;
  };

  # TPPS/2 Synaptics TrackPoint defaults to 128; lower pressure sensitivity
  # rather than changing the desktop's pointer acceleration.
  services.udev.extraRules = lib.mkAfter ''
    ACTION=="add|change", SUBSYSTEM=="input", ATTR{name}=="TPPS/2 Synaptics TrackPoint", ATTR{device/sensitivity}="75"
  '';
  # Apply it during `nixos-rebuild test` too, without waiting for a replug or
  # reboot. The udev rule above handles subsequent boots.
  system.activationScripts.trackpointSensitivity = ''
    if [ -w /sys/devices/platform/i8042/serio1/sensitivity ]; then
      echo 96 > /sys/devices/platform/i8042/serio1/sensitivity
    fi
  '';

  # scroll as the default session, niri next to it. Same DMS, same keymap, zero
  # gaps. modules/scroll.nix.

  functorOS.desktop.scroll.enable = true;

  services.tailscale.enable = true;
  networking.nftables.enable = true;
  networking.firewall = {
    enable = true;
    trustedInterfaces = [ config.services.tailscale.interfaceName ];
    allowedUDPPorts = [
      config.services.tailscale.port
      2021 # Bambu printers' SSDP announcements (LAN discovery)
    ];
  };
  systemd.services.tailscaled.serviceConfig.Environment = [
    "TS_DEBUG_FIREWALL_MODE=nftables"
  ];
  systemd.network.wait-online.enable = false;
  boot.initrd.systemd.network.wait-online.enable = false;
  security.rtkit.enable = true;

  services.keyd = {
    enable = true;
    keyboards.default = {
      ids = [ "*" ];
      settings = {
        main = {
          capslock = "esc";
          leftalt = "leftcontrol";
          leftcontrol = "leftalt";
          y = "z";
          z = "y";
          esc = "`";
          # The dedicated Home/End/Insert keys drive the media player on this
          # laptop: previous, play/pause, next.
          home = "previoussong";
          end = "playpause";
          insert = "nextsong";
          # ASUS/Armoury key. keyd may not grab the WMI hotkey device, so niri
          # also binds XF86Launch1 below; either way it's play/pause.
          prog1 = "playpause";
        };
      };
    };
  };

  programs.xwayland.enable = true;

  # Vivado (imperative install): run AMD's installer inside `xilinx-shell`
  # with Destination = xilinxInstallDir, then `fix-desktop-entries`.
  nixpkgs.overlays = lib.mkAfter [
    (import ../../modules/xilinx-overlay.nix inputs)
  ];
  environment.systemPackages = with pkgs; [
    xilinx-shell
    vivado
    vlm
    xsct
    fix-desktop-entries
  ];
  # JTAG cable access for hw_server: the rules Vivado's install_drivers would
  # copy to /etc/udev/rules.d (data/xicom/cable_drivers/lin64/install_script).
  # The FTDI rule detaches ftdi_sio so hw_server can claim the chip.
  services.udev.packages = lib.singleton (
    pkgs.writeTextDir "lib/udev/rules.d/52-xilinx-cables.rules" ''
      # 52-xilinx-digilent-usb.rules
      ATTRS{idVendor}=="1443", MODE:="666"
      ACTION=="add", ATTRS{idVendor}=="0403", ATTRS{manufacturer}=="Digilent", MODE:="666"
      # 52-xilinx-ftdi-usb.rules
      ATTRS{idVendor}=="0403", ATTRS{bInterfaceNumber}=="00", PROGRAM="/bin/sh -c 'echo -n $id:1.0 > /sys/bus/usb/drivers/ftdi_sio/unbind; echo -n $id:1.1 > /sys/bus/usb/drivers/ftdi_sio/unbind'"
      ACTION=="add", ATTRS{idVendor}=="0403", MODE:="666"
      # 52-xilinx-pcusb.rules
      ATTR{idVendor}=="03fd", ATTR{idProduct}=="0008", MODE="666"
      ATTR{idVendor}=="03fd", ATTR{idProduct}=="0007", MODE="666"
      ATTR{idVendor}=="03fd", ATTR{idProduct}=="0009", MODE="666"
      ATTR{idVendor}=="03fd", ATTR{idProduct}=="000d", MODE="666"
      ATTR{idVendor}=="03fd", ATTR{idProduct}=="000f", MODE="666"
      ATTR{idVendor}=="03fd", ATTR{idProduct}=="0013", MODE="666"
      ATTR{idVendor}=="03fd", ATTR{idProduct}=="0015", MODE="666"
    ''
  );

  # Upstream's Flathub build: nixpkgs' bambu-studio lags upstream releases.
  services.flatpak.packages = [ "com.bambulab.BambuStudio" ];
  # Exits 255 at startup on native Wayland; run it through xwayland-satellite.
  services.flatpak.overrides."com.bambulab.BambuStudio" = {
    Context.sockets = [ "x11" ];
    Environment.GDK_BACKEND = "x11";
  };

  programs.steam.enable = true;
  nixpkgs.config.allowUnfree = true;

  functorOS = {
    theming = {
      wallpaper = "${inputs.wallpapers}/vtubers/ame/christmasame.jpg";
      polarity = "dark";
      base16Scheme = ../../assets/schemes/shigure-ui.yaml;
    };
    system = {
      networking = {
        firewallPresets.vite = true;
      };
    };
    extras.gaming = {
      enable = true;
    };
  };

  home-manager.users.kaitotlex = {
    # For Vivado, which is X11-only.
    systemd.user.services.xwayland-satellite = {
      Unit = {
        Description = "Xwayland outside your Wayland";
        BindsTo = [ "graphical-session.target" ];
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
        Requisite = [ "graphical-session.target" ];
      };
      Service = {
        Type = "notify";
        NotifyAccess = "all";
        ExecStart = "${pkgs.xwayland-satellite}/bin/xwayland-satellite";
        StandardOutput = "journal";
      };
      Install = {
        WantedBy = [ "graphical-session.target" ];
      };
    };
    # kaoshung's TabbyAPI has no auth and listens on its loopback :8000 (also
    # on the tailnet at kaoshung:8000). Keep OpenCode's endpoint on loopback by
    # piping it through SSH on 127.0.0.1:8090, like shirakami-fubuki does.
    systemd.user.services.kaoshung-llm-tunnel = {
      Unit = {
        Description = "SSH tunnel to kaoshung's TabbyAPI on 127.0.0.1:8090";
        After = [ "network-online.target" ];
        Wants = [ "network-online.target" ];
      };
      Service = {
        ExecStart = "${pkgs.openssh}/bin/ssh -N -T -o BatchMode=yes -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -o ServerAliveCountMax=3 -o ConnectTimeout=10 -L 127.0.0.1:8090:127.0.0.1:8000 kaitotlex@kaoshung";
        Restart = "always";
        RestartSec = 5;
      };
      Install = {
        WantedBy = [ "default.target" ];
      };
    };
    systemd.user.sessionVariables.DISPLAY = ":0";

    home.file.".config/xilinx/nix.sh".text = ''
      export INSTALL_DIR=${xilinxInstallDir}
      export VERSION=${xilinxVersion}
    '';

    # DMS, not logind, owns idle sleep. On battery, match the lid: plain
    # suspend (0), never hibernate or suspend-then-hibernate.
    programs.dank-material-shell.settings.batterySuspendBehavior = lib.mkForce 0;
    # Use DMS's lock-screen fingerprint path (its bundled pam_fprintd
    # service); the password stack stays password-only.
    programs.dank-material-shell.settings.enableFprint = true;

    programs.niri.settings = {
      # eDP-1 (Lenovo panel): niri picks the preferred 1920x1200@60 mode; scale
      # 0.75 gives a 2560x1600 logical desktop. The ASUS was 2560x1600@165,
      # scale 1.25.
      outputs."eDP-1" = {
        scale = 0.75;
      };

      # ASUS VG34VQL3A ultrawide, matched by make/model/serial so it follows the
      # monitor across connectors. Its HDMI inputs are 2.0 and stop at 100 Hz;
      # 165+ (it does 180) needs DisplayPort, i.e. a USB-C -> DP cable.
      # A dms/outputs.kdl block for the same connector shadows this one
      # (niri takes the first matching output block).
      outputs."ASUSTek COMPUTER INC VG34VQL3A W2LMDW010828" = {
        # No refresh: niri picks the highest the link offers.
        mode = {
          width = 3440;
          height = 1440;
        };
        position = {
          x = 0;
          y = 0;
        };
        # Open windows at a third, so three tile the screen exactly (niri's
        # proportions already account for gaps). The global presets
        # (1/3, 1/2, 2/3) still apply for switch-preset-column-width.
        layout.default-column-width.proportion = 1.0 / 3.0;
      };

      input.touchpad = {
        tap = lib.mkForce true; # functorOS defaults to false
        tap-button-map = "left-right-middle";
        click-method = "clickfinger";
        dwt = true;
      };

      binds = {
        # ASUS/Armoury key (KEY_PROG1) -> play/pause, also on the lock screen.
        "XF86Launch1" = {
          allow-when-locked = true;
          action.spawn-sh = "${lib.getExe pkgs.playerctl} --player=%any,firefox play-pause";
        };
        # Home (keyd: previoussong) -> previous. functorOS only binds
        # XF86AudioRewind, which is KEY_REWIND, not KEY_PREVIOUSSONG.
        "XF86AudioPrev" = {
          allow-when-locked = true;
          action.spawn-sh = "${lib.getExe pkgs.playerctl} --player=%any,firefox previous";
        };
      };
    };
  };
}
