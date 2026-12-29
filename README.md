# real-nixos
Nixos config


## Common commands

- rebuild
```bash
sudo nixos-rebuild switch
```

- rebuild with specific machine name
```bash
sudo nixos-rebuild switch --flake /etc/nixos#<machine-name>
```

## Secrets

Secrets are encrypted with [sops](https://github.com/getsops/sops) and decrypted on the server by [sops-nix](https://github.com/Mic92/sops-nix).

- `.sops.yaml`: public keys that can decrypt the secrets
- `secrets/server-jakob.yaml`: the encrypted secrets, safe to commit
- `machines/core/sops.nix`: settings of all machines
- `machines/server-jakob/secrets.nix`: which secrets are decrypted to `/run/secrets/<name>`

### Setup on the desktop (once, PowerShell)

Both the desktop and the server use their existing SSH keys. sops needs the one of the desktop as age key:
```powershell
winget install SecretsOPerationS.SOPS
gh release download -R Mic92/ssh-to-age -p ssh-to-age.windows-amd64.exe -O "$HOME\.local\bin\ssh-to-age.exe"
mkdir -Force "$env:AppData\sops\age"
ssh-to-age -private-key -i "$HOME\.ssh\jakob-server\id_ed25519" -o "$env:AppData\sops\age\keys.txt"
```
`keys.txt` is a private key, never commit it.

With Nix installed (server, WSL), `nix develop` starts a shell with `sops`, `age`, `ssh-to-age` and `nixfmt` instead.
It only provides the tools, decrypting still needs a private key matching `.sops.yaml`.

### Add or change a secret

1. Edit the decrypted file, sops encrypts it again on save:
```powershell
$env:EDITOR = "code --wait"
sops secrets/server-jakob.yaml
```
```yaml
syncthing:
  gui-password: my-password
```
2. Declare it in `machines/server-jakob/secrets.nix`:
```nix
sops.secrets."syncthing/gui-password" = {
  owner = "syncthing";
  restartUnits = [ "syncthing.service" ];
};
```
3. Use its path in `machines/server-jakob/environments.nix`:
```nix
guiPasswordFile = secrets."syncthing/gui-password".path;
```
4. `git add` the files (flakes ignore untracked files) and rebuild.

Secrets are only readable by root by default. Set `owner` if the service reads them as its own user.

### Add a machine

1. Get its public key by running `ssh-to-age -i /etc/ssh/ssh_host_ed25519_key.pub` on it.
2. Add the key and a rule for `secrets/<hostname>.yaml` to `.sops.yaml`.
3. Create the secrets file with `sops secrets/<hostname>.yaml`.
4. Declare the secrets in `machines/<hostname>/secrets.nix` and import it in the `configuration.nix` of the machine.

If the SSH host key of a machine changes, replace its key in `.sops.yaml` and run `sops updatekeys secrets/<hostname>.yaml`.

## What to do after startup

### Tailscale

To log into tailscale:
```shell
sudo tailscale up
```

To update the tailscale settings:
```shell
sudo systemctl restart tailscaled
```

### AdGuard Home

The web UI login needs a bcrypt hash of the password, stored as `adguard-home/password-hash` in the [secrets](#secrets). Without it, DNS works but logins are rejected.

To create a new hash:
```shell
nix-shell -p mkpasswd --run 'mkpasswd -m bcrypt'
```

### Zigbee2MQTT

1. Flash the Zigbee firmware onto the ZBT-2 with the [Open Home Foundation Toolbox](https://toolbox.openhomefoundation.org/home-assistant-connect-zbt-2) (needs Chrome or Edge), then plug it into the server.
2. In Home Assistant, add the MQTT integration with broker `127.0.0.1`, port `1883` and no login. Don't set up ZHA or the discovered ZBT-2, only one program can use the stick.
3. To add a device, click "Permit join" in Zigbee2MQTT and put the device into pairing mode. It shows up in Home Assistant automatically.

The key of the Zigbee network and the login of the web UI are stored in the [secrets](#secrets). The key is a list of 16 random numbers from 0 to 255, written as text in quotes:
```yaml
zigbee2mqtt:
  network-key: "[1, 2, 3, ...]"
  auth-token: my-password
```
If the key changes, all devices have to be paired again.

# todos
- [ ] How to properly define user groups per machine?
- [ ] How to properly define the ssh keys per machine?
