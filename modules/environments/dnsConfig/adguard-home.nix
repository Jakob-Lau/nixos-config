# dns server with ad blocking
# resolves the hostnames in dnsConfig.entries, forwards everything else
{ config, lib, pkgs, ... }:
let
  cfg = config.my.profiles.dnsConfig.adguard-home;
  dnsCfg = config.my.profiles.dnsConfig;

  # hostnames of the local services
  localDomains =
    map (entry: "${entry.name}.${dnsCfg.domain}") dnsCfg.entries
    ++ lib.optional (dnsCfg.rootRedirect != null) dnsCfg.domain;

  passwordPlaceholder = "@ADGUARD_PASSWORD_HASH@";

  # AdGuard Home can only read the password hash from its config file. Nix must not
  # write it there, as everyone can read the nix store. So the generated config
  # contains a placeholder, which is replaced on the server before each start.
  #
  # Without the hash the placeholder stays in place. It is not a valid hash, so
  # logins are rejected, but DNS keeps working for the whole network.
  insertPassword = pkgs.writeShellScript "adguardhome-insert-password" ''
    if ! ${pkgs.replace-secret}/bin/replace-secret \
      '${passwordPlaceholder}' ${lib.escapeShellArg cfg.passwordHashFile} "$STATE_DIRECTORY/AdGuardHome.yaml"
    then
      echo "Could not read ${cfg.passwordHashFile}, web UI login is disabled" >&2
    fi
  '';
in
{
  # Only used if dnsConfig.dnsServer is "adguard-home"
  options.my.profiles.dnsConfig.adguard-home = with lib; {
    port = mkOption {
      type = types.port;
      default = 3000;
      example = 3000;
      description = "Internal port for webui";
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
      '';
    };

    userRules = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [ "@@||example.com^" "||ads.example.com^" ];
      description = ''
        Custom filtering rules, e.g. to unblock (`@@||example.com^`) or block
        (`||example.com^`) a domain including its subdomains.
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

  config = lib.mkIf (dnsCfg.enable && dnsCfg.dnsServer == "adguard-home") {
    assertions = [
      {
        assertion = cfg.dnsEntry == null || cfg.passwordHashFile != null;
        message = "my.profiles.dnsConfig.adguard-home: passwordHashFile must be set when dnsEntry is set, otherwise the web UI is exposed without a password.";
      }
      {
        assertion = lib.allUnique (map (list: list.id) cfg.blocklists);
        message = "my.profiles.dnsConfig.adguard-home: the IDs of the blocklists must be unique.";
      }
    ];

    services.adguardhome = {
      enable = true;

      # Everything is configured here, changes in the web UI are lost on restart
      mutableSettings = false;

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
          upstream_dns = dnsCfg.upstreamServers;
          bootstrap_dns = dnsCfg.upstreamServers;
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

          rewrites = map (domain: {
            inherit domain;
            answer = dnsCfg.ipAddress;
            enabled = true;
          }) localDomains;
        };

        filters = map (list: {
          inherit (list) id name url;
          enabled = true;
        }) cfg.blocklists;

        user_rules = cfg.userRules;
      };
    };

    # "+" runs the script as root. Has to run after the preStart of the NixOS
    # module, which writes the config file.
    systemd.services.adguardhome.serviceConfig.ExecStartPre =
      lib.mkIf (cfg.passwordHashFile != null) (lib.mkAfter [ "+${insertPassword}" ]);

    # let the server itself use AdGuard Home as well
    networking.nameservers = [ "127.0.0.1" ];
    networking.resolvconf.useLocalResolver = true;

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
  };
}
