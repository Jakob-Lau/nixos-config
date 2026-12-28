{ config, lib, pkgs, ... }:
let
  cfg = config.my.profiles.home-assistant;
  domain = config.my.profiles.dnsConfig.domain;

  # Home Assistant's default. Can only be changed in its web UI, not from here.
  port = 8123;

  configDir = config.services.home-assistant.configDir;

  # Builds the dashboard from the automations of the ask_to_clean blueprint
  cleaningDashboard =
    pkgs.writeTextDir "cleaning-dashboard.js" (builtins.readFile ./dashboards/cleaning-dashboard.js)
    // {
      pname = "cleaning-dashboard";
      # Makes browsers load the new file after a change
      version = builtins.substring 0 8 (builtins.hashFile "sha256" ./dashboards/cleaning-dashboard.js);
    };

  cleaningDashboardConfig = (pkgs.formats.yaml { }).generate "cleaning-dashboard.yaml" {
    strategy = {
      type = "custom:cleaning";
      style = "mushroom"; # or "default"
      quick_clean = {
        name = "Küche + Esszimmer saugen";
        script = "script.vacuum_kitchen_dining_room";
      };
    };
  };
in
{
  options.my.profiles.home-assistant = with lib; {
    enable = mkEnableOption "Home Assistant";

    dnsEntry = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "automation";
      description = "Name to add to DNS entries. If null, no entry is added.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.home-assistant = {
      enable = true;

      # Only makes the integrations available, devices are added in the web UI
      extraComponents = [
        # set up during onboarding
        "google_translate"
        "met"
        "radio_browser"
        "shopping_list"

        "shelly"
        "vodafone_station"

        "mcp_server" # lets AI assistants access Home Assistant
      ];

      # Integrations that are not part of Home Assistant itself
      customComponents = [
        pkgs.dreame-vacuum # MOVA vacuum cleaner
      ];

      customLovelaceModules = [
        pkgs.home-assistant-custom-lovelace-modules.mushroom
        cleaningDashboard
      ];

      config = {
        default_config = { };

        lovelace.dashboards.cleaning-plan = {
          mode = "yaml";
          title = "Putzplan";
          icon = "mdi:robot-vacuum";
          show_in_sidebar = true;
          filename = "${cleaningDashboardConfig}";
        };
        "script cleaning" = "!include ${./scripts/cleaning.yaml}";

        # Needed to log in from other apps, e.g. AI assistants using the MCP server.
        # Doesn't make Home Assistant reachable from the internet.
        homeassistant = lib.mkIf (cfg.dnsEntry != null) {
          external_url = "https://${cfg.dnsEntry}.${domain}";
        };

        # Created in the web UI, which only saves them to these files
        automation = "!include automations.yaml";
        script = "!include scripts.yaml";
        scene = "!include scenes.yaml";
      };

      blueprints.automation = [
        ./blueprints/ask_to_clean.yaml
      ];
    };

    # Home Assistant doesn't start properly if an included file is missing.
    # Existing files are left untouched.
    systemd.tmpfiles.rules = [
      "f ${configDir}/automations.yaml 0644 hass hass - []"
      "f ${configDir}/scripts.yaml 0644 hass hass -"
      "f ${configDir}/scenes.yaml 0644 hass hass -"
    ];

    networking.firewall.allowedUDPPorts = [
      5353 # mDNS, to discover devices in the local network
      5683 # CoIoT, status updates of Shelly devices of generation 1
    ];

    # add dns entry
    my.profiles.dnsConfig.entries = lib.mkIf (cfg.dnsEntry != null) [
      {
        name = cfg.dnsEntry;
        inherit port;
        # Home Assistant rejects proxied requests unless the proxy is trusted, which
        # can't be configured declaratively anymore. Without this header it treats them
        # as direct requests, so all clients show up as 127.0.0.1.
        #
        # It also only sees plain HTTP from the proxy and would assume port 80, which
        # doesn't match external_url. Without a match the OAuth login fails.
        extraConfig = ''
          header_up -X-Forwarded-For
          header_up Host {host}:443
        '';
      }
    ];

    # homepage settings
    my.profiles.homepage.services = lib.mkIf (cfg.dnsEntry != null) [
      {
        group = "Home";
        name = "Home Assistant";
        description = "Home automation";
        icon = "home-assistant.png";
        href = "https://${cfg.dnsEntry}.${domain}";
      }
    ];

    # backup description
    my.profiles.backup.jobs.home-assistant = {
      # Stopped while copying, so that the database is consistent
      script = ''
        echo "Stopping Home Assistant..."
        ${pkgs.systemd}/bin/systemctl stop home-assistant.service

        echo "Backing up Home Assistant..."

        ${pkgs.rsync}/bin/rsync -a --delete \
          ${configDir}/ \
          "$BACKUP_DIR/"

        # Don't wait for the remaining backup jobs
        ${pkgs.systemd}/bin/systemctl start home-assistant.service
      '';
      # In case the script failed before starting it again
      cleanup = ''
        ${pkgs.systemd}/bin/systemctl start home-assistant.service
      '';
    };
  };
}
