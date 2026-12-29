 # enabled profiles
 { config, lib, ... }:
let
  secrets = config.sops.secrets;
in
{
  my.profiles = {
    backup = {
      enable = true;
      device = "/dev/disk/by-uuid/40332bb2-1e4f-4887-add0-867f19048dc8";
      mountPoint = "/mnt/backup";
      schedule = "Sun 03:00";
      statusPort = 8090;
    };

    dnsConfig = {
      enable = true;
      ipAddress = "192.168.0.96";
      domain = "jakobsclou.de";
      rootRedirect = "dashboard";
      dnsServer = "adguard-home"; # or "dnsmasq", without ad blocking

      caddy.environmentFile = secrets."caddy/env".path;

      adguard-home = {
        dnsEntry = "adguard";
        user = "jakob";
        passwordHashFile = secrets."adguard-home/password-hash".path;
        # https://github.com/AdguardTeam/HostlistsRegistry
        blocklists = [
          { id = 1; name = "AdGuard DNS filter"; }
          { id = 7; name = "Smart-TV Blocklist"; }
          { id = 44; name = "HaGeZi's Threat Intelligence Feeds"; }
          { id = 48; name = "HaGeZi's Pro Blocklist"; }
        ];
      };
    };

    homepage.enable = true;

    home-assistant = {
      enable = true;
      dnsEntry = "automation";

      zigbee2mqtt = {
        enable = true;
        dnsEntry = "zigbee";
        networkKeySecret = "zigbee2mqtt/network-key";
        authTokenSecret = "zigbee2mqtt/auth-token";
      };
    };

    immich = {
      enable = true;
      dnsEntry = "immich";
      port = 2283;
    };

    syncthing = {
      enable = true;
      dnsEntry = "syncthing";
      guiUser = "jakob";
      guiPasswordFile = secrets."syncthing/gui-password".path;
      # name -> device ID (Syncthing: Actions > Show ID)
      devices = {
        phone = "WR644OD-YGGAGGA-M3CH7ML-UWSUX4I-KSYE3JP-BNAT7CS-ZYHFKTD-YSLCSQB";
        iPad = "WQAO5ST-P7A4YT3-B4IJEEY-SRZJNNP-4WSAROO-PM35DK4-MBGUFVR-QE4B3AM";
      };
    };

    tailscale = {
      enable = true;
      subnetRouter = "192.168.0.0/24";
      # authKeyFilePath = "/run/secrets/tailscale-key";
    };

    paperless = {
      enable = true;
      dnsEntry = "paperless";
      port = 28981;
      settings =  {
        PAPERLESS_OCR_LANGUAGE = "deu+eng";
        PAPERLESS_ADMIN_USER= "jakob";
      };
    };
  };
}
