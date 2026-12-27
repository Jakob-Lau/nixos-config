# secrets of this machine, see "Secrets" in the README
{ ... }:
{
  sops = {
    # encrypted, edit it with `sops secrets/server-jakob.yaml`
    defaultSopsFile = ../../secrets/server-jakob.yaml;

    # The server decrypts the secrets with its SSH host key
    age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
    age.generateKey = false;
    gnupg.sshKeyPaths = [ ];

    # Each entry is decrypted to /run/secrets/<name> on activation
    secrets."adguard-home/password-hash".restartUnits = [ "adguardhome.service" ];
  };
}
