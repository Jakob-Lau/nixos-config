# file synchronisation, used for the KeePass database
{ config, lib, pkgs, ... }:
let
  cfg = config.my.profiles.syncthing;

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
  };

  config = lib.mkIf cfg.enable {
    warnings = lib.optional (cfg.devices == { })
      "my.profiles.syncthing: no devices configured, nothing will be synced.";

    services.syncthing = {
      enable = true;

      # The web UI has no password, so keep it on localhost.
      # Access: ssh -L 8385:127.0.0.1:8384 server-jakob -> http://127.0.0.1:8385
      guiAddress = "127.0.0.1:8384";

      # 22000 TCP/UDP (transfer), 21027 UDP (local discovery)
      openDefaultPorts = true;

      settings = {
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
