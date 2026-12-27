# dns server without ad blocking
# resolves the hostnames in dnsConfig.entries, forwards everything else
{ config, lib, ... }:
let
  dnsCfg = config.my.profiles.dnsConfig;
in
{
  config = lib.mkIf (dnsCfg.enable && dnsCfg.dnsServer == "dnsmasq") {
    services.dnsmasq = {
      enable = true;
      settings = {
        server = dnsCfg.upstreamServers;
        # Only use the servers above, not the ones received via DHCP. The router
        # might forward to this server, which would create a loop.
        no-resolv = true;

        # Listen on interfaces (local and tailsacle) for DNS requests
        bind-interfaces = false;

        address = builtins.map (entry: "/${entry.name}.${dnsCfg.domain}/${dnsCfg.ipAddress}") dnsCfg.entries;

        host-record = lib.optional (dnsCfg.rootRedirect != null) "${dnsCfg.domain},${dnsCfg.ipAddress}";

        # Increase cache size to solve "We detected weir network activity from you address" warning
        cache-size = 2000;
      };
    };
  };
}
