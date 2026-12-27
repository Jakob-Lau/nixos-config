# local network DNS server with ad blocking
# resolves the hostnames registered in dnsConfig, forwards everything else
{ config, lib, pkgs, ... }:
let
  cfg = config.my.profiles.adguard-home;
  dnsCfg = config.my.profiles.dnsConfig;

  configFile = "/var/lib/AdGuardHome/AdGuardHome.yaml";

  # hostnames of the local services
  localDomains =
    map (entry: "${entry.name}.${dnsCfg.domain}") dnsCfg.entries
    ++ lib.optional (dnsCfg.rootRedirect != null) dnsCfg.domain;

  passwordPlaceholder = "@ADGUARD_PASSWORD_HASH@";

  # Without the hash the placeholder stays in place. It is not a valid hash, so
  # logins are rejected, but DNS keeps working for the whole network.
  insertPassword = pkgs.writeShellScript "adguardhome-insert-password" ''
    if ! ${pkgs.replace-secret}/bin/replace-secret \
      '${passwordPlaceholder}' ${lib.escapeShellArg cfg.passwordHashFile} ${configFile}
    then
      echo "Could not read ${cfg.passwordHashFile}, web UI login is disabled" >&2
    fi
  '';
in
{
  options.my.profiles.adguard-home = with lib; {
    enable = mkEnableOption "AdGuard Home DNS server and ad blocker";

    port = mkOption {
      type = types.port;
      default = 3000;
      example = 3000;
      description = "Internal port for webui";
    };

    upstreamServers = mkOption {
      type = types.listOf types.str;
      default = [
        "8.8.8.8"
        "8.8.4.4"
      ];
      description = "DNS servers to forward requests to, as IP addresses.";
    };

    blocklists = mkOption {
      type = types.listOf (types.submodule ({ config, ... }: {
        options = {
          id = mkOption {
            type = types.ints.positive;
            example = 1;
            description = "Unique ID. Use the registry ID for lists of the AdGuard registry.";
          };

          name = mkOption {
            type = types.str;
            example = "AdGuard DNS filter";
            description = "Display name of the list.";
          };

          url = mkOption {
            type = types.str;
            default = "https://adguardteam.github.io/HostlistsRegistry/assets/filter_${toString config.id}.txt";
            defaultText = "URL of the list with this ID in the AdGuard registry";
            description = "URL to download the list from.";
          };
        };
      }));
      default = [ ];
      example = [
        { id = 1; name = "AdGuard DNS filter"; }
      ];
      description = ''
        Blocklists to use, see https://github.com/AdguardTeam/HostlistsRegistry.
        Lists added in the web UI are removed again on restart.
        If empty, the blocklists are managed in the web UI.
      '';
    };

    dnsEntry = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "adguard";
      description = "Name to add to DNS entries. If null, no entry is added.";
    };

    user = mkOption {
      type = types.str;
      default = "admin";
      example = "jakob";
      description = "User name for the web UI. Only used if passwordHashFile is set.";
    };

    passwordHashFile = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "/etc/adguardhome/password-hash";
      description = ''
        File on the server containing the bcrypt hash of the web UI password.
        Only needs to be readable by root. Required if dnsEntry is set.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = dnsCfg.enable;
        message = "my.profiles.adguard-home: dnsConfig must be enabled, it provides the local hostnames to resolve.";
      }
      {
        assertion = cfg.dnsEntry == null || cfg.passwordHashFile != null;
        message = "my.profiles.adguard-home: passwordHashFile must be set when dnsEntry is set, otherwise the web UI is exposed without a password.";
      }
      {
        assertion = lib.allUnique (map (list: list.id) cfg.blocklists);
        message = "my.profiles.adguard-home: the IDs of the blocklists must be unique.";
      }
    ];

    services.adguardhome = {
      enable = true;

      # Custom rules etc. are managed in the web UI.
      # The settings below always take precedence.
      mutableSettings = true;

      settings = {
        # Only reachable from outside through caddy (see dnsEntry)
        http.address = "127.0.0.1:${toString cfg.port}";

        users = lib.optional (cfg.passwordHashFile != null) {
          name = cfg.user;
          password = passwordPlaceholder;
        };

        dns = {
          bind_hosts = [ "0.0.0.0" ];
          port = 53;
          upstream_dns = cfg.upstreamServers;
          bootstrap_dns = cfg.upstreamServers;
          # The default of 20 requests/s is shared by the whole /24 network
          ratelimit = 0;
          # The upstream servers do not know the names of local clients
          use_private_ptr_resolvers = false;
        };

        filtering = {
          # Rewrites are only applied while filtering is enabled. To pause ad
          # blocking, disable the protection in the web UI instead.
          filtering_enabled = true;
          rewrites_enabled = true;

          # Rewrites added in the web UI are removed again on restart
          rewrites = map (domain: {
            inherit domain;
            answer = dnsCfg.ipAddress;
            enabled = true;
          }) localDomains;
        };
      } // lib.optionalAttrs (cfg.blocklists != [ ]) {
        filters = map (list: {
          inherit (list) id name url;
          enabled = true;
        }) cfg.blocklists;
      };
    };

    # "+" runs the script as root. Has to run after the preStart of the NixOS
    # module, which writes the config file.
    systemd.services.adguardhome.serviceConfig.ExecStartPre =
      lib.mkIf (cfg.passwordHashFile != null) (lib.mkAfter [ "+${insertPassword}" ]);

    # let the server itself use AdGuard Home as well
    networking.nameservers = [ "127.0.0.1" ];
    networking.resolvconf.useLocalResolver = true;

    networking.firewall.allowedTCPPorts = [ 53 ];
    networking.firewall.allowedUDPPorts = [ 53 ];

    # add dns entry
    my.profiles.dnsConfig.entries = lib.mkIf (cfg.dnsEntry != null) [
      { name = cfg.dnsEntry; port = cfg.port; }
    ];

    # homepage settings
    my.profiles.homepage.services = lib.mkIf (cfg.dnsEntry != null) [
      {
        group = "System";
        name = "AdGuard Home";
        description = "DNS ad blocker";
        icon = "adguard-home.png";
        href = "https://${cfg.dnsEntry}.${dnsCfg.domain}";
      }
    ];

    # backup description
    my.profiles.backup.jobs.adguard-home = {
      script = ''
        echo "Backing up AdGuard Home (config only, no query log)..."

        ${pkgs.rsync}/bin/rsync -a ${configFile} "$BACKUP_DIR/"
      '';
    };
  };
}
