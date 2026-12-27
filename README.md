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
adguard-home:
  password-hash: $2b$05$...
```
2. Declare it in `machines/server-jakob/secrets.nix`:
```nix
secrets."adguard-home/password-hash".restartUnits = [ "adguardhome.service" ];
```
3. Use its path in `machines/server-jakob/environments.nix`:
```nix
passwordHashFile = secrets."adguard-home/password-hash".path;
```
4. `git add` the files (flakes ignore untracked files) and rebuild.

Secrets are only readable by root. Set `owner` if the service reads them as its own user.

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

# todos
- [ ] How to properly define user groups per machine?
- [ ] How to properly define the ssh keys per machine?
- [ ] Last successful backup is displayed in dashbaord
  - [ ] Backup History anzeigen (letzten 4)
- [ ] Apps displayed in dashboard open the correct app on mobile instead of routing to the url
- [ ] HomeAssistant und Immich auf unstable laufen lassen (regelmäßige Updates)
