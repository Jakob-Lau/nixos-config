# reverse proxy, forwards the hostnames in dnsConfig.entries to the services
{ config, lib, pkgs, ... }:
let
  cfg = config.my.profiles.dnsConfig.caddy;
  dnsCfg = config.my.profiles.dnsConfig;

  # The local DNS server rewrites the domain to the local IP, so caddy could not
  # find its zone there. Use the upstream servers for the DNS challenge instead.
  inwxTls = ''
    tls {
      resolvers ${lib.concatStringsSep " " dnsCfg.upstreamServers}
      # The upstream servers cache missing records for up to an hour, so checking
      # them can fail. Wait for the INWX nameservers to update instead.
      propagation_delay 2m
      propagation_timeout -1
      dns inwx {
        username {$INWX_USERNAME}
        password {$INWX_PASSWORD}
        shared_secret {$INWX_SHARED_SECRET}
      }
    }
  '';
in
{
  options.my.profiles.dnsConfig.caddy = with lib; {
    environmentFile = mkOption {
      type = types.str;
      example = "/run/secrets/caddy/env";
      description = "File on the machine containing INWX_USERNAME, INWX_PASSWORD and INWX_SHARED_SECRET";
    };
  };

  config = lib.mkIf dnsCfg.enable {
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
            name = "${entry.name}.${dnsCfg.domain}";
            value = {
              extraConfig = ''
                ${inwxTls}

                reverse_proxy 127.0.0.1:${builtins.toString entry.port} {
                  ${entry.extraConfig}
                }
              '';
            };
          }) dnsCfg.entries
        ))
        // lib.optionalAttrs (dnsCfg.rootRedirect != null) {
          "${dnsCfg.domain}".extraConfig = ''
            ${inwxTls}

            redir https://${dnsCfg.rootRedirect}.${dnsCfg.domain}{uri} permanent
          '';
        };
    };

    # set webserver network ports to open
    networking.firewall.allowedTCPPorts = [ 80 443 ];
  };
}
