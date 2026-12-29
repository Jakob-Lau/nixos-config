# Connects Zigbee devices to Home Assistant:
# Zigbee stick <-> Zigbee2MQTT <-> MQTT broker (mosquitto) <-> Home Assistant
{ config, lib, pkgs, ... }:
let
  haCfg = config.my.profiles.home-assistant;
  cfg = haCfg.zigbee2mqtt;
  domain = config.my.profiles.dnsConfig.domain;

  dataDir = config.services.zigbee2mqtt.dataDir;
  mqttPort = 1883;
in
{
  options.my.profiles.home-assistant.zigbee2mqtt = with lib; {
    enable = mkEnableOption "Zigbee2MQTT, using a Home Assistant Connect ZBT-2";

    port = mkOption {
      type = types.port;
      default = 8080;
      description = "Internal port for webui";
    };

    dnsEntry = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "zigbee";
      description = "Name to add to DNS entries. If null, no entry is added.";
    };
  };

  config = lib.mkIf (haCfg.enable && cfg.enable) {
    # Fixed name for the stick, independent of its serial number and the USB port
    services.udev.extraRules = ''
      SUBSYSTEM=="tty", ATTRS{idVendor}=="303a", ATTRS{product}=="ZBT-2", SYMLINK+="zbt-2"
    '';

    # Only reachable from this machine, so no login is needed
    services.mosquitto = {
      enable = true;
      listeners = [
        {
          address = "127.0.0.1";
          port = mqttPort;
          omitPasswordAuth = true;
          settings.allow_anonymous = true;
          acl = [ "pattern readwrite #" ];
        }
      ];
    };

    services.home-assistant.extraComponents = [ "mqtt" ];

    services.zigbee2mqtt = {
      enable = true;

      # Overwrites changes made in the web UI on each start.
      # Devices and groups are not affected, they are saved in separate files.
      settings = {
        mqtt.server = "mqtt://127.0.0.1:${toString mqttPort}";

        serial = {
          port = "/dev/zbt-2";
          adapter = "ember";
          baudrate = 460800;
          rtscts = true;
        };

        # Don't use GENERATE here: it would create a new key on each start,
        # which disconnects all devices.
        advanced.network_key = "!secret.yaml network_key";

        frontend = {
          enabled = true;
          host = "127.0.0.1";
          port = cfg.port;
        }
        // lib.optionalAttrs (cfg.dnsEntry != null) {
          url = "https://${cfg.dnsEntry}.${domain}";
        };
      };
    };

    systemd.services.zigbee2mqtt = {
      wants = [ "mosquitto.service" ];
      after = [ "mosquitto.service" ];

      # Create the encryption key of the Zigbee network on the first start.
      # All devices have to be paired again if it gets lost.
      preStart = ''
        if [ ! -e ${dataDir}/secret.yaml ]; then
          key=$(od -An -v -tu1 -w1 -N16 /dev/urandom | paste -sd,)
          echo "network_key: [$key]" > ${dataDir}/secret.yaml.tmp
          mv ${dataDir}/secret.yaml.tmp ${dataDir}/secret.yaml
        fi
      '';
    };

    # add dns entry
    my.profiles.dnsConfig.entries = lib.mkIf (cfg.dnsEntry != null) [
      { name = cfg.dnsEntry; port = cfg.port; }
    ];

    # homepage settings
    my.profiles.homepage.services = lib.mkIf (cfg.dnsEntry != null) [
      {
        group = "Home";
        name = "Zigbee2MQTT";
        description = "Zigbee devices";
        icon = "zigbee2mqtt.png";
        href = "https://${cfg.dnsEntry}.${domain}";
      }
    ];

    # backup description
    my.profiles.backup.jobs.zigbee2mqtt = {
      # Stopped while copying, so that the device database is consistent
      script = ''
        echo "Stopping Zigbee2MQTT..."
        ${pkgs.systemd}/bin/systemctl stop zigbee2mqtt.service

        echo "Backing up Zigbee2MQTT..."

        ${pkgs.rsync}/bin/rsync -a --delete \
          ${dataDir}/ \
          "$BACKUP_DIR/"

        # Don't wait for the remaining backup jobs
        ${pkgs.systemd}/bin/systemctl start zigbee2mqtt.service
      '';
      # In case the script failed before starting it again
      cleanup = ''
        ${pkgs.systemd}/bin/systemctl start zigbee2mqtt.service
      '';
    };
  };
}
