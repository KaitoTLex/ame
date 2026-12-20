# Multi-device btrfs pool ("nixos", data=single, metadata/system=raid1) across
# all three 1 TB NVMe drives (Crucial T710, Samsung 9100 PRO, Inland QN450),
# with subvolumes @, @home, @nix, @log.
# hardware-configuration.nix mounts them by subvol=; these options add to that.
{ lib, ... }:
{
  fileSystems = lib.genAttrs
    [
      "/"
      "/home"
      "/nix"
      "/var/log"
    ]
    (_: {
      options = [
        "compress=zstd"
        "noatime"
      ];
    });

  services.btrfs.autoScrub = {
    enable = true;
    fileSystems = [
      "/" # one scrub covers every subvolume and member device
    ];
  };

  # Override modules/server.nix; kronii has 128 GiB RAM and doesn't need zram.
  zramSwap.enable = lib.mkForce false;
}
