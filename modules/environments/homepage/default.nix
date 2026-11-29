{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.profiles.homepage;
  domain = config.my.profiles.dnsConfig.domain;

  # Group entries by group name and convert them to the homepage-dashboard format
  groupedServices = lib.groupBy (s: s.group) cfg.services;

  renderedServices = lib.mapAttrsToList (group: entries: {
    ${group} = map (e: {
      ${e.name} = {
        inherit (e) href description;
      }
      // lib.optionalAttrs (e.href != null) { inherit (e) href; };
      // lib.optionalAttrs (e.icon != null) { inherit (e) icon; };
      // lib.optionalAttrs (e.widget != null) { inherit (e) widget; };
    }) entries;
  }) groupedServices;
in
{
  options.my.profiles.homepage = with lib; {
    enable = mkEnableOption "Homepage Dashboard";

    port = mkOption {
      type = types.port;
      default = 8082;
      example = 8082;
      description = "Internal port for webui";
    };

    dnsEntry = mkOption {
      type = types.str;
      default = "dashboard";
      description = "Name to host service on.";
    };

    services = mkOption {
      type = types.listOf (types.submodule {
        options = {
          group = mkOption {
            type = types.str;
            example = "Documents";
            description = "Group under which the tile is displayed";
          };
          name = mkOption {
            type = types.str;
            example = "Paperless";
            description = "Display name of the tile.";
          };
          href = mkOption {
            type = types.nullOr types.str;
            default = null;
            example = "https:/paperless.example.com";
            description = "Link target of the tile.";
          };
          widget = mkOption {
            type = types.nullOr types.attrs;
            default = null;
            description = "Optional homepage widget definition for this tile.";
          };
          description = mkOption {
            type = types.str;
            default = "";
            description = "Short description.";
          };
          icon = mkOption {
            type = types.nullOr types.str;
            default = null;
            example = "paperless-ngx.png";
            description = "Icon (file name from the dashboard-icons, or an si-*/mdi-* name).";
          };
        };
      });
      default = [ ];
      description = "Tiles registered by the individual services.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.homepage-dashboard = {
      enable = true;
      listenPort = cfg.port;
      allowedHosts = lib.concatStringsSep "," [
        "${cfg.dnsEntry}.${domain}"
        "localhost:${toString cfg.port}"
        "127.0.0.1:${toString cfg.port}"
      ];

      settings = {
        # title = dashboardHost;
        headerStyle = "clean";
        language = "en";
        target = "_blank";
        color = "slate";
      };

      services = renderedServices;

      # Widgets
      widgets = [
        # Clock
        {
          datetime = {
            locale = "de";
            format = {
              dateStyle = "long";
              timeStyle = "short";
            };
          };
        }

        # System resources
        {
          resources = {
            cpu = true;
            units = "metric";
            memory = true;
            disk = "/";
            network = true;
            uptime = true;
          };
        }
      ];
    };

    # add dns entry to dnsmasq
    my.profiles.dnsConfig.entries = [
      { name = cfg.dnsEntry; port = cfg.port; }
    ];
  };
}
