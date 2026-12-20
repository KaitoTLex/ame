# koyori print-farm hub, shown as "Takanashi Kiara". This service was moved to the
# dedicated changhua appliance on 2026-12-01; the hub, go2rtc, the V100 detector and
# the console TUI now run there (see ~/Source/Playground/changhua). The file is kept
# as the record of the farm's settings, but hub.enable is off: rebuilding kronii must
# not start a second hub that polls the same printers. The old data in /var/lib/koyori
# is exported by changhua/scripts/export-koyori-data.sh before the appliance starts.
#
# Access was by Tailscale identity: admins below, other tailnet users and the LAN could
# only look. The changhua appliance keeps the same model.
#
# The options come from koyori's own NixOS module (nix/module.nix in its checkout),
# which unpublished.nix imports; this file only configures it.
{
  config,
  lib,
  pkgs,
  ...
}:
{
  services.koyori = {
    # MOVED. Re-enable only if changhua is permanently retired.
    hub.enable = false;
    hub.openFirewall = true;
    # HTTPS on the tailnet name too, with a certificate from tailscale (renewed by
    # itself): browsers only offer notifications to HTTPS pages. Open
    # https://kronii.tail7070c8.ts.net from a device on the tailnet to turn them on.
    hub.https = {
      enable = true;
      domain = "kronii.tail7070c8.ts.net";
    };
    # WebRTC for live camera view from browsers on the LAN.
    go2rtc.openFirewall = true;
    # Both built-in slicing backends are part of the system generation: Prusa's
    # profiles/G-code and native Bambu/X2D profiles/sliced 3MFs from OrcaSlicer.
    slicer = {
      enable = true;
      package = pkgs.prusa-slicer;
      bambuPackage = pkgs.orca-slicer;
    };
    # farm-detector: runs the failure model for the hub, on localhost only, on the Tesla
    # V100 (GPU 0 in nvidia-smi; the RTX 3050 is GPU 1, for koyori-train). It loads every
    # model at start and keeps it warm, and restarts itself if the GPU stops answering.
    # The V100 is Volta (compute capability 7.0): koyori builds onnxruntime for it against
    # CUDA 12 and cuDNN 9.10.2, the last releases that support it (with 9.11.1 every model
    # failed on its first convolution, so detection was off). Models are added in the
    # web UI (Settings, Detector) or with farmctl model add.
    detector.enable = true;
    detector.gpu = 0;
    detector.cudaCapabilities = [ "7.0" ];
    # Score every camera all the time, not only while its printer prints (koyori's
    # [detector] idle): idle frames are logged and sampled, never judged, so a bare
    # bed can't pause anything. Six cameras every 5 s is nothing for the V100.
    settings.detector.idle = true;
    settings.auth = {
      # Tailscale logins. Everyone else on the tailnet can look; the LAN is read-only.
      admins = [ "ren@alpa.ca" ];
    };
    # The printer room. Scan it explicitly, not only whatever subnet the hub's own
    # interface happens to be on, so printers are found again after a service restart
    # (and after a DHCP lease moves one). The first scan waits for the pollers to mark
    # an unreachable printer Offline, then follows it by serial.
    settings.discovery = {
      enabled = true;
      interval = 300.0;
      subnets = [ "192.168.1.0/24" ];
    };
    # The farm's slicing defaults, over every Prusa preset and translated for Bambu:
    # the web UI starts from them, and anything changed there still wins.
    settings.slicer.defaults = {
      fill_density = "20%";
      fill_pattern = "gyroid";
      support_material = "1";
      support_material_auto = "1";
      support_material_buildplate_only = "1";
      support_material_style = "organic";
    };
    settings.hub = {
      site_name = "Takanashi Kiara";
      listen_host = "0.0.0.0";
      listen_port = 80;
      # A printer's own PrusaLink service sometimes restarts (or its Wi-Fi drops) for a
      # few seconds while it keeps printing. Do not flip it to OFFLINE on the first
      # missed poll: five failures at the backoff below is about a minute of trouble.
      # The hub then keeps polling and returns to the printer's state by itself.
      offline_after = 5;
      request_timeout = 8.0;
      # Every name and address the site is opened by; others get 403.
      allowed_hosts = [
        "kronii"
        "kronii.local"
        "kronii.tail7070c8.ts.net"
        "192.168.1.112"
        "100.79.234.116"
        "localhost"
        "127.0.0.1"
      ];
    };
  };

  # farm-detector builds its ONNX sessions once, when it starts. On 2026-11-15 it
  # started a second before the nvidia modules loaded, CUDA found no device, and it
  # ran the model on the CPU until restarted. nvidia-persistenced initialises the
  # cards; start after it.
  systemd.services.farm-detector = lib.mkIf config.services.koyori.hub.enable {
    after = [ "nvidia-persistenced.service" ];
    wants = [ "nvidia-persistenced.service" ];
  };

  # At boot koyori-cert runs right after tailscaled starts, but `tailscale cert` fails
  # ("no netmap available") until tailscale has connected, about 10 s later. Wait for
  # that, though not forever: the hub starts after this, and it serves the LAN too.
  systemd.services.koyori-cert.preStart = lib.mkIf (
    config.services.koyori.hub.enable && config.services.koyori.hub.https.enable
  ) "tailscale wait --timeout=1m";
}
