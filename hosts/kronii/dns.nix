# Ad, tracker, malware and adult-site blocking for the tailnet: any device
# whose DNS server is kronii's tailnet address gets it. For every tailnet
# device at once, make that address the only global nameserver in the
# Tailscale admin console, with "Override DNS servers" on. Not on the LAN.
#
# unbound faces clients and crab-hole filters behind it. crab-hole only
# answers plain DNS over UDP, but clients retry truncated answers over TCP
# (and some always use it), so unbound takes both, caches, and asks crab-hole.
{ pkgs, ... }:
let
  crabHole = {
    address = "127.0.0.1";
    port = 5300;
  };
  unfiltered = [
    "safebooru.donmai.us"
    "cdn.donmai.us"
    "safebooru.org"
  ];
  # Tailscale MagicDNS. network.nix passes --accept-dns=false so MagicDNS never
  # overrides the filter, but that also means `ssh user@nanashi` cannot resolve:
  # every name goes to crab-hole, which only knows public DNS. tailscaled still
  # answers tailnet names on its local proxy; forward just the tailnet suffix
  # there and make it a search domain, so both `nanashi` and
  # `nanashi.tail7070c8.ts.net` resolve while everything else stays filtered.
  magicDns = {
    suffix = "tail7070c8.ts.net";
    proxy = "100.100.100.100";
  };
  # The router's DHCP server publishes every client as <name>.localdomain.
  # LAN-only machines (cambridge) are not on the tailnet and do not advertise
  # mDNS, so that is the only name they have. Forward just that suffix to the
  # router and use it as a second search suffix: bare LAN names resolve
  # automatically, while public names still go to crab-hole.
  lanDns = {
    suffix = "localdomain";
    resolver = "192.168.1.1";
  };
in
{
  services.unbound = {
    enable = true;
    # resolved below already sends kronii's own lookups to 127.0.0.1.
    resolveLocalQueries = false;
    # crab-hole doesn't pass DNSSEC records through, so validating would fail
    # every signed zone. Cloudflare validates upstream.
    enableRootTrustAnchor = false;
    settings = {
      server = {
        interface = [
          "127.0.0.1"
          # kronii's tailnet addresses. ip-freebind binds them even before
          # tailscaled has brought tailscale0 up.
          "100.79.234.116"
          "fd7a:115c:a1e0::842e:ea75"
        ];
        ip-freebind = true;
        access-control = [
          "127.0.0.0/8 allow"
          "100.64.0.0/10 allow"
          "fd7a:115c:a1e0::/48 allow"
        ];
        do-not-query-localhost = false;
        # Blocked names come back NXDOMAIN; don't keep serving a stale block
        # for long after a blocklist update drops it.
        cache-max-negative-ttl = 300;
      };
      forward-zone = [
        {
          name = ".";
          forward-addr = "${crabHole.address}@${toString crabHole.port}";
        }
        {
          name = magicDns.suffix;
          forward-addr = magicDns.proxy;
        }
        {
          name = lanDns.suffix;
          forward-addr = lanDns.resolver;
        }
      ]
      ++ map (name: {
        inherit name;
        forward-addr = [
          "1.1.1.2@853#security.cloudflare-dns.com"
          "1.0.0.2@853#security.cloudflare-dns.com"
        ];
        forward-tls-upstream = true;
      }) unfiltered;
    };
  };

  services.crab-hole = {
    enable = true;
    # nixpkgs 2026-11-07 (flake.lock of 2026-11-16) breaks crab-hole's cargo check: jemalloc-sys's
    # build script panics on a JEMALLOC_OVERRIDE path that does not exist in the check
    # sandbox. The package itself builds; only the tests are skipped. Drop this once
    # `nix build nixpkgs#crab-hole` passes again.
    package = pkgs.crab-hole.overrideAttrs (_: {
      doCheck = false;
    });
    settings = {
      blocklist = {
        include_subdomains = true;
        lists = [
          # StevenBlack unified (ads + malware) plus porn.
          "https://raw.githubusercontent.com/StevenBlack/hosts/master/alternates/porn/hosts"
          # HaGeZi Multi Pro: ads, tracking, telemetry, phishing. Bare domains;
          # include_subdomains makes them wildcards.
          "https://raw.githubusercontent.com/hagezi/dns-blocklists/main/wildcard/pro-onlydomains.txt"
          "https://blocklistproject.github.io/Lists/porn.txt"
        ];
      };
      # Only unbound talks to it.
      downstream = [
        {
          protocol = "udp";
          listen = crabHole.address;
          inherit (crabHole) port;
        }
      ];
      # Cloudflare for Families (malware + adult) over DoT, as a second layer.
      upstream.name_servers = [
        {
          socket_addr = "1.1.1.3:853";
          protocol = "tls";
          tls_dns_name = "family.cloudflare-dns.com";
          trust_nx_responses = false;
        }
        {
          socket_addr = "1.0.0.3:853";
          protocol = "tls";
          tls_dns_name = "family.cloudflare-dns.com";
          trust_nx_responses = false;
        }
      ];
    };
  };

  # Send kronii's own public lookups through the filter too: no DHCP-learned
  # or fallback resolvers. The one scoped exception is the router's
  # `localdomain` zone forwarded above, which only names LAN devices.
  services.resolved.settings.Resolve = {
    DNS = [ "127.0.0.1" ];
    # The bare suffixes are search domains. Tailnet first, so `nanashi` stays
    # on the tailnet; the router's suffix catches DHCP-named LAN machines like
    # `cambridge`. unbound forwards each suffix to the right resolver.
    Domains = [
      "~."
      magicDns.suffix
      lanDns.suffix
    ];
    FallbackDNS = [ ];
  };
}
