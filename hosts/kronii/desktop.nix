# kronii as a desktop, set up like shirakami-fubuki: niri and scroll with the
# functorOS rice, the same keyd remaps, the Steinberg IXO22, Steam. The
# monitors hang off the RTX 5070 (cooling.nix). Both are matched by
# make/model/serial, so their modes follow them across ports: the ASUS
# VG34VQL3A ultrawide takes 3440x1440@165.001 (DP-2 as of 2026-12-07), and
# the Acer XV272U X2 sits portrait on its left at 2560x1440@210.001.
# Login goes through functorOS's greeter, ly, at its defaults (below).
inputs:
{
  pkgs,
  lib,
  ...
}:
{
  functorOS = {
    # functorOS's greeter (ly) at its defaults, themed from stylix; it offers
    # scroll and niri from displayManager.sessionPackages.
    desktop.greeter.enable = true;
    extras.gaming.enable = true;
    # cooling.nix sets the NVIDIA driver up directly (580 branch, open
    # modules), not through functorOS's module.
    system.graphics.nvidia.enable = false;
    desktop.scroll.enable = true;
  };
  programs.steam.enable = true;

  environment.systemPackages = [ pkgs.notion-electron ];

  # Firmware for the IMC Networks bluetooth radio and the rest.
  hardware.enableRedistributableFirmware = true;

  # The IXO22's asynchronous USB feedback can lock far below its 48 kHz rate.
  boot.extraModprobeConfig = ''
    options snd_usb_audio lowlatency=0
  '';
  security.rtkit.enable = true;

  # The same remaps as shirakami, on every keyboard (the Keychron Q1 HE here).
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
        };
      };
    };
  };

  # Keychron Launcher (https://launcher.keychron.com) is a web app that talks to
  # the keyboard over WebHID, which Chromium can only do with a writable hidraw
  # node. extraRules would land in 99-local.rules, after 73-seat-late hands out
  # uaccess, so the file is named to run earlier. Vendor 3434 is Keychron's,
  # covering the Q1 HE and its bootloader during firmware updates.
  services.udev.packages = [
    (pkgs.writeTextFile {
      name = "60-keychron";
      text = ''
        SUBSYSTEM=="hidraw", ATTRS{idVendor}=="3434", TAG+="uaccess"
      '';
      destination = "/etc/udev/rules.d/60-keychron.rules";
    })
  ];

  # Builds and prints run unattended; a brushed power button must not end them.
  services.logind.settings.Login.HandlePowerKey = "ignore";
  systemd.sleep.settings.Sleep = {
    AllowSuspend = "no";
    AllowHibernation = "no";
    AllowHybridSleep = "no";
    AllowSuspendThenHibernate = "no";
  };

  programs.xwayland.enable = true;

  # niri + NVIDIA is known to leak VRAM into a free buffer pool
  # (https://github.com/niri-wm/niri/wiki/Nvidia); cap the reuse ratio.
  environment.etc."nvidia/nvidia-application-profiles-rc.d/50-limit-free-buffer-pool-in-wayland-compositors.json".text =
    builtins.toJSON {
      rules = [
        {
          pattern = {
            feature = "procname";
            matches = "niri";
          };
          profile = "Limit Free Buffer Pool On Wayland Compositors";
        }
      ];
      profiles = [
        {
          name = "Limit Free Buffer Pool On Wayland Compositors";
          settings = [
            {
              key = "GLVidHeapReuseRatio";
              value = 0;
            }
          ];
        }
      ];
    };

  home-manager.users.kaitotlex = {
    # No EasyEffects, as on shirakami.
    functorOS.utils.audio.enable = false;

    programs.dank-material-shell.settings = {
      acMonitorTimeout = lib.mkForce 0;
      acSuspendTimeout = lib.mkForce 0;
      lockBeforeSuspend = lib.mkForce false;
    };

    systemd.user.services.xwayland-satellite = {
      Unit = {
        Description = "Xwayland outside your Wayland";
        BindsTo = [ "graphical-session.target" ];
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
        Requisite = [ "graphical-session.target" ];
        ConditionEnvironment = "XDG_CURRENT_DESKTOP=niri";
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
    systemd.user.sessionVariables.DISPLAY = ":0";

    # The ultrawide is the main screen, matched by make/model/serial so the
    # mode follows it across ports. modules/scroll.nix reads this same table
    # for the scroll session, and both compositors accept "make model serial".
    # 165.001 Hz is the panel's top mode (3440x1440@165001 mHz).
    programs.niri.settings.outputs = {
      "ASUSTek COMPUTER INC VG34VQL3A W2LMDW010828" = {
        mode = {
          width = 3440;
          height = 1440;
          refresh = 165.001;
        };
        position = {
          x = 0;
          y = 0;
        };
        focus-at-startup = true;
      };
      # The Acer XV272U X2 is the portrait screen to the ultrawide's left.
      # Rotated 90° its logical size is 1440x2560, so x = -1440 puts it
      # immediately left of the ultrawide (which stays at 0,0); y = -560
      # centres the 1440-high ultrawide against it. 210.001 Hz is the panel's
      # top DisplayPort mode.
      "Acer Technologies XV272U X2 16350627B3LEG" = {
        mode = {
          width = 2560;
          height = 1440;
          refresh = 210.001;
        };
        transform.rotation = 90;
        position = {
          x = -1440;
          y = -560;
        };
      };
    };
  };
}
