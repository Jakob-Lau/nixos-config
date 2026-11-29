{ config, lib, pkgs, ... }:
let
  cfg = config.my.profiles.paperless;
  domain = config.my.profiles.dnsConfig.domain;
in
{
  options.my.profiles.paperless = with lib; {
    enable = mkEnableOption "Paperless Server";

    port = mkOption {
      type = types.port;
      default = 28981;
      example = 8080;
      description = "Internal port for webui";
    };

    settings = mkOption {
      type = types.attrs;
      default = { };
      example = {
        PAPERLESS_OCR_LANGUAGE = "deu+eng";
      };
      description = "Extra configuration options";
    };

    dnsEntry = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "paperless";
      description = "Name to add to DNS entries. If null, no entry is added.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.paperless = {
      enable = true;
      address = "127.0.0.1";
      port = cfg.port;
      settings = lib.mkMerge [
        cfg.settings
        (lib.mkIf (cfg.dnsEntry != null && config.my.profiles.dnsConfig.enable) {
          PAPERLESS_URL = lib.mkDefault "https://${cfg.dnsEntry}.${config.my.profiles.dnsConfig.domain}";
        })
      ];
    };

    networking.firewall.allowedTCPPorts = [ cfg.port ];

    # add dns entry to dnsmasq
    my.profiles.dnsConfig.entries = lib.mkIf (cfg.dnsEntry != null) [
      { name = cfg.dnsEntry; port = cfg.port; }
    ];

    # homepage settings
    my.profiles.homepage.services = lib.mkIf (cfg.dnsEntry != null) [
      {
        group = "Documents";
        name = "Paperless";
        description = "Document management";
        icon = "paperless-ngx.png";
        href = "https://${cfg.dnsEntry}.${domain}";
      }
    ];


    # backup description
    my.profiles.backup.jobs.paperless = {
      script = ''
        echo "Stopping Paperless services..."

        ${pkgs.systemd}/bin/systemctl stop \
            paperless-consumer.service \
            paperless-scheduler.service \
            paperless-task-queue.service \
            paperless-web.service

        echo "Backing up Paperless..."

        ${pkgs.rsync}/bin/rsync -a \
            ${config.services.paperless.dataDir}/ \
            "$BACKUP_DIR/"

      '';
      cleanup = ''
        echo "Starting Paperless services..."

        ${pkgs.systemd}/bin/systemctl start \
            paperless-consumer.service \
            paperless-scheduler.service \
            paperless-task-queue.service \
            paperless-web.service
      '';
    };
  };
}
