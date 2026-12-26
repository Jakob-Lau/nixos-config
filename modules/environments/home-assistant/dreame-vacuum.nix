# Integration for Dreame and MOVA vacuum cleaners, not available in nixpkgs.
{
  lib,
  buildHomeAssistantComponent,
  fetchFromGitHub,
  home-assistant,
}:
let
  inherit (home-assistant) python3Packages;
in
buildHomeAssistantComponent rec {
  owner = "Tasshack";
  domain = "dreame_vacuum";
  version = "2.0.5";

  src = fetchFromGitHub {
    inherit owner;
    repo = "dreame-vacuum";
    tag = "v${version}";
    hash = "sha256-HmSj4dZtxlsP+MiJdsdNrrW/GPtx2JH6HN7vz5vMWSU=";
  };

  # python requirements, as specified in manifest.json
  dependencies = [
    (python3Packages.callPackage ./mini-racer.nix { })
    python3Packages.numpy
    python3Packages.paho-mqtt
    python3Packages.pycryptodome
    python3Packages.python-miio
  ];

  meta = {
    description = "Home Assistant integration for Dreame and MOVA robot vacuums";
    homepage = "https://github.com/Tasshack/dreame-vacuum";
    license = lib.licenses.mit;
  };
}
