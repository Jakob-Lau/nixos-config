# Secrets of this machine, stored encrypted in secrets/server-jakob.yaml.
# Each one is decrypted to /run/secrets/<name> on activation.
{ ... }:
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
}
