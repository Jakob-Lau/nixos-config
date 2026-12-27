# sops-nix settings of all machines, see "Secrets" in the README
{ config, lib, pkgs, ... }:
{
  sops = {
    # Each machine uses its own encrypted secrets/<hostname>.yaml.
    # Set `sopsFile` on a secret to read it from another file.
    defaultSopsFile = lib.mkDefault (../../secrets + "/${config.networking.hostName}.yaml");
    defaultSopsFormat = "yaml";
    validateSopsFiles = true;

    # The machines decrypt the secrets with their SSH host key
    age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
    age.generateKey = false;
    # Only age is used, don't import the RSA host key as GPG key
    gnupg.sshKeyPaths = [ ];
  };

  environment.systemPackages = with pkgs; [
    sops
    age
    ssh-to-age
  ];
}
