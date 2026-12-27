# Secrets of this machine, stored encrypted in secrets/server-jakob.yaml.
# Each one is decrypted to /run/secrets/<name> on activation.
{ ... }:
{
  sops.secrets = {
    "syncthing/gui-password" = {
      owner = "syncthing";
      restartUnits = [ "syncthing.service" ];
    };

    "caddy/env" = {
      restartUnits = [ "caddy.service" ];
    };
  };
}
