# Secrets of this machine, stored encrypted in secrets/server-jakob.yaml.
# Each one is decrypted to /run/secrets/<name> on activation.
{ config, ... }:
{
  sops.secrets = {
    "adguard-home/password-hash" = {
      restartUnits = [ "adguardhome.service" ];
    };

    "syncthing/gui-password" = {
      owner = "syncthing";
      restartUnits = [ "syncthing.service" ];
    };

    "caddy/env" = {
      restartUnits = [ "caddy.service" ];
    };

    "zigbee2mqtt/network-key" = { };
    "zigbee2mqtt/auth-token" = { };
  };

  # Zigbee2MQTT reads both secrets from one YAML file
  sops.templates."zigbee2mqtt.yaml" = {
    owner = "zigbee2mqtt";
    restartUnits = [ "zigbee2mqtt.service" ];
    content = ''
      network_key: ${config.sops.placeholder."zigbee2mqtt/network-key"}
      auth_token: "${config.sops.placeholder."zigbee2mqtt/auth-token"}"
    '';
  };
}
