# dns server
{ config, lib, pkgs, ... }:
let
  cfg = config.my.profiles.dnsConfig;

  inwxTls = ''
    tls {
      dns inwx {
        username {$INWX_USERNAME}
        password {$INWX_PASSWORD}
        shared_secret {$INWX_SHARED_SECRET}
      }
    }
  '';
in
{
  options.my.profiles.dnsConfig = with lib; {
    enable = mkEnableOption "Local Network DNS Server + Reverse Proxy";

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

    environmentFile = mkOption {
      type = types.str;
      example = "/run/secrets/caddy/env";
      description = "File on the machine containing INWX_USERNAME, INWX_PASSWORD and INWX_SHARED_SECRET";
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
            lib.concatStringSep ", " (map (e: e.name) cfg.entries)
          }).";
        }
      ];
    }

    # --- actual config ---
    (lib.mkIf cfg.enable {
      services.dnsmasq = {
        enable = true;
        settings = {
          server = [
            "8.8.8.8"
            "8.8.4.4"
          ];
          # Listen on interfaces (local and tailsacle) for DNS requests
          bind-interfaces = false;

          address = builtins.map (entry: "/${entry.name}.${cfg.domain}/${cfg.ipAddress}") cfg.entries;

          host-record = lib.optional (cfg.rootRedirect != null) "${cfg.domain},${cfg.ipAddress}";

          # Increase cache size to solve "We detected weir network activity from you address" warning
          cache-size = 2000;
        };
      };
      services.caddy = {
        enable = true;

        package = pkgs.caddy.withPlugins {
          plugins = [
            "github.com/caddy-dns/inwx@v0.4.1"
          ];
          hash = "sha256-IhJSWRxfdRLNFPkSdr/GmeYU3B/jUyKLCIU5jwSmNzk=";
        };

        # register certificate and enable tls on domain
        environmentFile = cfg.environmentFile;

        virtualHosts =
          (builtins.listToAttrs (
            builtins.map (entry: {
              name = "${entry.name}.${cfg.domain}";
              value = {
                extraConfig = ''
                  ${inwxTls}

                  reverse_proxy 127.0.0.1:${builtins.toString entry.port} {
                    ${entry.extraConfig}
                  }
                '';
              };
            }) cfg.entries
          ))
          // lib.optionalAttrs (cfg.rootRedirect != null) {
            "${cfg.domain}".extraConfig = ''
              ${inwxTls}

              redir https://${cfg.rootRedirect}.${cfg.domain}{uri} permanent
            '';
          };
      };

      # set webserver network ports to open (53 required for DNS server)
      networking.firewall.allowedTCPPorts = [ 53 80 443 ];
      networking.firewall.allowedUDPPorts = [ 53 ];
    })
  ];
}
