# Overlay with packages that are not available in nixpkgs, usable as `pkgs.<name>`
final: prev: {
  # built with the Python packages of Home Assistant, to not mix versions
  mini-racer = final.home-assistant.python3Packages.callPackage ./mini-racer { };

  dreame-vacuum = final.callPackage ./dreame-vacuum { };
}
