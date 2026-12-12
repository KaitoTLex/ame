# eduroam over iwd, without NetworkManager (kanade). The profile is written
# into /var/lib/iwd by a oneshot at boot; iwd asks its agent for the password.
{ lib, ... }:
{
  imports = [ ./common.nix ];

  # functorOS otherwise leaves NetworkManager enabled with iwd as its Wi-Fi
  # backend. Disable the frontend so iwctl talks directly to iwd.
  networking.networkmanager.enable = lib.mkForce false;

  # No password in the config: iwd asks its agent for it when joining
  # (`iwctl station <device> connect eduroam`), and never saves it. So the
  # profile is only written when it's missing: a password added to it by hand
  # (EAP-PEAP-Phase2-Password=...) survives, and autoconnect keeps working.
  # Delete /var/lib/iwd/eduroam.8021x to re-provision it from here.
  #
  # This service is deliberately not required by iwd, so a failure to write
  # the profile cannot prevent the wireless daemon from starting.
  systemd.services.iwd-eduroam-profile = {
    description = "Provision the native iwd eduroam profile";
    wantedBy = [ "multi-user.target" ];
    after = [ "iwd.service" ];
    unitConfig.ConditionPathExists = "!/var/lib/iwd/eduroam.8021x";
    serviceConfig.Type = "oneshot";
    script = ''
      set -eu
      umask 077

      install -d -m 0700 /var/lib/iwd
      profile=$(mktemp /var/lib/iwd/.eduroam.8021x.XXXXXX)
      trap 'rm -f "$profile"' EXIT

      printf '%s\n' \
        '[Security]' \
        'EAP-Method=PEAP' \
        'EAP-Identity=ren.lin@sjsu.edu' \
        'EAP-PEAP-CACert=/etc/eduroam/ca.pem' \
        'EAP-PEAP-ServerDomainMask=sjs-0cc-cppm-1.sjsu.edu;sjs-0cc-cppm-2.sjsu.edu;sjs-0mh-cppm-3.sjsu.edu' \
        'EAP-PEAP-Phase2-Method=MSCHAPV2' \
        'EAP-PEAP-Phase2-Identity=ren.lin@sjsu.edu' \
        '[Settings]' \
        'AutoConnect=true' > "$profile"

      mv -f "$profile" /var/lib/iwd/eduroam.8021x
      trap - EXIT
    '';
  };
}
