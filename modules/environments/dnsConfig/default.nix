# hosting of the local services
# Services register themselves in `entries`. These are used by
# - caddy, to forward the hostnames to the services
# - the dns server, to resolve the hostnames in the local network
{ config, lib, ... }:
let
  cfg = config.my.profiles.dnsConfig;

  # port -> entries, for all ports used by more than one entry
  duplicatePorts = lib.filterAttrs (_: entries: lib.length entries > 1) (
    lib.groupBy (entry: toString entry.port) cfg.entries
  );
in
{
  imports = [
    ./adguard-home.nix
    ./caddy.nix
    ./dnsmasq.nix
  ];

  options.my.profiles.dnsConfig = with lib; {
    enable = mkEnableOption "Hosting of the local services (DNS server + reverse proxy)";

    ipAddress = mkOption {
      type = types.strMatching "^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$";
      default = null;
      example = "192.168.0.50";
      description = "The IP Address to route resolve hostnames to.";
    };

    domain = mkOption {
      type = types.str;
      example = "example.com";
      description = "the domain the services should be hosted on.";
    };

    dnsServer = mkOption {
      type = types.enum [ "dnsmasq" "adguard-home" ];
      default = "dnsmasq";
      description = "DNS server to resolve the hostnames of the entries with. adguard-home also blocks ads.";
    };

    upstreamServers = mkOption {
      type = types.listOf types.str;
      default = [
        "8.8.8.8"
        "8.8.4.4"
      ];
      description = "DNS servers to forward all other requests to, as IP addresses.";
    };

    rootRedirect = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "dashboard";
      description = "Subdomain to redirect to when accessing domain. If null, no redirection is setup.";
    };

    entries = mkOption {
      type = types.listOf (types.submodule {
        options = {
          name = mkOption {
            type = types.str;
            example = "paperless";
            description = "Hostname (e.g. paperless)";
          };

          port = mkOption {
            type = types.port;
            example = 8080;
            description = "Target port for the service";
          };

          extraConfig = mkOption {
            type = lib.types.lines;
            description = "Extra proxy settings for this service";
            default = "";
          };
        };
      });
      default = [];
      example = [
        { name = "paperless"; port = 8080; }
      ];
      description = "List of DNS entries mapping hostnames to ports";
    };
  };

  config = lib.mkMerge [
    # --- assertions ---
    {
      assertions = [
        {
          assertion = !cfg.enable || cfg.ipAddress != null;
          message = "dnsConfig: ipAddress must be set when enable = true";
        }

        {
          assertion = !cfg.enable || cfg.entries != [];
          message = "dnsConfig: entries must contain at least one hostname when enabled = true";
        }

        {
          assertion =
            !cfg.enable
            || cfg.rootRedirect == null
            || builtins.any (entry: entry.name == cfg.rootRedirect) cfg.entries;
          message = "dnsConfig: rootRedirect '${toString cfg.rootRedirect}' was not found in existing entries (existing: ${
            lib.concatStringsSep ", " (map (e: e.name) cfg.entries)
          }).";
        }

        {
          assertion = !cfg.enable || duplicatePorts == { };
          message = "dnsConfig: each port can only be used by one entry, but found: ${
            lib.concatStringsSep "; " (
              lib.mapAttrsToList (
                port: entries: "${port} (${lib.concatMapStringsSep ", " (e: e.name) entries})"
              ) duplicatePorts
            )
          }.";
        }
      ];
    }

    # --- actual config ---
    (lib.mkIf cfg.enable {
      # allow the clients to reach the dns server
      networking.firewall.allowedTCPPorts = [ 53 ];
      networking.firewall.allowedUDPPorts = [ 53 ];
    })
  ];
}
