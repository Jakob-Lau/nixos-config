{ self, ... }:
let
  inherit
    (self.inputs)
    nixpkgs
    nixos-hardware
    sops-nix
    ;
  nixosSystem = nixpkgs.lib.makeOverridable nixpkgs.lib.nixosSystem;

  customModules = import ./core/default.nix;
  baseModules = [
    # make flake inputs accessible in NixOS
    {
      _module.args.self = self;
      _module.args.inputs = self.inputs;
    }
    {
      imports = [
        ({ pkgs, ... }: {
          nixpkgs.overlays = [ self.overlays.default ];
          nix.nixPath = [
            "nixpkgs=${pkgs.path}"
          ];
          documentation.info.enable = true;
        })
      ];
    }
    sops-nix.nixosModules.sops
    ../modules
    # ../profiles
  ];
  defaultModules = baseModules ++ customModules;
in
{
  flake.nixosConfigurations = {
    server-jakob = nixosSystem {
      system = "x86_64-linux";
      modules = defaultModules ++ [
        ./server-jakob/configuration.nix
      ];
    };
  };
}
