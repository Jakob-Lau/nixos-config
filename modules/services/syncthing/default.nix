# file synchronisation, used for the KeePass database
{ config, lib, pkgs, ... }:
let
  cfg = config.my.profiles.syncthing;
  domain = config.my.profiles.dnsConfig.domain;

  keepassDir = "${config.services.syncthing.dataDir}/keepass";
in
{
  options.my.profiles.syncthing = with lib; {
    enable = mkEnableOption "Syncthing file synchronisation";

    devices = mkOption {
      type = types.attrsOf types.str;
      default = { };
      example = {
        desktop-pc = "7CFNTQM-IMTJBHJ-3UWRDIU-ZGQJFR6-VCXZ3NB-XUH3KZO-N52ITXR-LAIYUAU";
      };
      description = ''
        Devices to sync with, as name -> device ID. Device IDs are not secret.
        Devices that are only added in the web UI are removed again on restart.
      '';
    };

    port = mkOption {
      type = types.port;
      default = 8384;
      example = 8384;
      description = "Internal port for webui";
    };

    dnsEntry = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "syncthing";
      description = "Name to add to DNS entries. If null, no entry is added.";
    };

    guiUser = mkOption {
      type = types.str;
      default = "admin";
      example = "jakob";
      description = "User name for the web UI. Only used if guiPasswordFile is set.";
    };

    guiPasswordFile = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "/etc/syncthing/gui-password";
      description = ''
        File on the server containing the plaintext web UI password.
        Must be readable by the syncthing user. Required if dnsEntry is set.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.dnsEntry == null || cfg.guiPasswordFile != null;
        message = "my.profiles.syncthing: guiPasswordFile must be set when dnsEntry is set, otherwise the web UI is exposed without a password.";
      }
    ];

    warnings = lib.optional (cfg.devices == { })
      "my.profiles.syncthing: no devices configured, nothing will be synced.";

    services.syncthing = {
      enable = true;

      # Only reachable from outside through caddy (see dnsEntry)
      guiAddress = "127.0.0.1:${toString cfg.port}";
      guiPasswordFile = cfg.guiPasswordFile;

      # 22000 TCP/UDP (transfer), 21027 UDP (local discovery)
      openDefaultPorts = true;

      settings = {
        gui = lib.mkIf (cfg.guiPasswordFile != null) {
          user = cfg.guiUser;
        };

        options = {
          # Only connect via LAN or tailscale, never via public infrastructure
          globalAnnounceEnabled = false;
          relaysEnabled = false;
          natEnabled = false;
          localAnnounceEnabled = true;

          # No telemetry
          urAccepted = -1;
          crashReportingEnabled = false;
        };

        devices = lib.mapAttrs (_: id: { inherit id; }) cfg.devices;

        folders.keepass = {
          path = keepassDir;
          type = "sendreceive";
          devices = lib.attrNames cfg.devices;

          # Lock and temporary files are only relevant on the device creating them
          ignorePatterns = [
            "*.lock"
            "*.tmp"
          ];

          # Keep old versions in .stversions, thinned out with increasing age
          versioning = {
            type = "staggered";
            cleanupIntervalS = 3600;
            params.maxAge = toString (365 * 24 * 60 * 60); # 1 year
          };
        };
      };
    };

    # Refuse to start if the password can't be read. Otherwise only setting the
    # password would fail and the web UI would run without one.
    systemd.services.syncthing.serviceConfig.ExecStartPre =
      lib.mkIf (cfg.guiPasswordFile != null) "${pkgs.coreutils}/bin/test -r ${cfg.guiPasswordFile}";

    # add dns entry to dnsmasq
    my.profiles.dnsConfig.entries = lib.mkIf (cfg.dnsEntry != null) [
      {
        name = cfg.dnsEntry;
        port = cfg.port;
        # Syncthing rejects requests with a foreign host name while listening on localhost
        extraConfig = "header_up Host {upstream_hostport}";
      }
    ];

    # homepage settings
    my.profiles.homepage.services = lib.mkIf (cfg.dnsEntry != null) [
      {
        group = "System";
        name = "Syncthing";
        description = "File synchronisation";
        icon = "syncthing.png";
        href = "https://${cfg.dnsEntry}.${domain}";
      }
    ];

    # backup description
    my.profiles.backup.jobs.syncthing = {
      script = ''
        echo "Backing up Syncthing (KeePass folder incl. old versions)..."

        ${pkgs.rsync}/bin/rsync -a --delete \
          ${keepassDir}/ \
          "$BACKUP_DIR/"
      '';
    };
  };
}
