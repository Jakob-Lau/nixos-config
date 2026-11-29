{ config, lib, pkgs, ...}:
let
  cfg = config.my.profiles.backup;

  statusReportingEnabled = cfg.enable && (cfg.statusPort != null);

  statusDirName = "server-backup";
  statusDir = "/var/lib/${statusDirName}";
  statusFileName = "status.json";
  statusFile = "${statusDir}/${statusFileName}";

  statusSuccessStr = "success";
  statusFailedStr = "failed";

  # type definition of a job
  jobType = lib.types.submodule {
    options = {
      script = lib.mkOption {
        type = lib.types.lines;
        description = "Script to execute for this backup job.";
      };

      cleanup = lib.mkOption {
        type = lib.types.lines;
        description = "Script to execute after the backup job, even if it fails";
        default = "";
      };
    };
  };

  # generates a list of jobs out of an attribute
  jobs = lib.mapAttrsToList
    (name: job: {
      inherit name;
      inherit (job) script cleanup;
    })
    cfg.jobs;

  # Creates the shell script that contains all the backup scripts from the jobs
  jobScripts = lib.concatMapStringsSep "\n" (job: ''
    echo "Starting backup job: ${job.name}"

    export BACKUP_DIR="${cfg.mountPoint}/${job.name}"

    mkdir -p "$BACKUP_DIR"

    ${job.script}

    echo "Backup job completed: ${job.name}"
  '') jobs;

  # Creates a shell script that contains all the cleanup scripts from the jobs
  jobCleanups = lib.concatMapStringsSep "\n" (job: ''
    echo "Cleaning up backup job: ${job.name}"
    ${job.cleanup}
  '') jobs;

in
{
  options.my.profiles.backup = with lib; {
    enable = mkEnableOption "Backup Cronjob";

    device = lib.mkOption {
      type = lib.types.str;
      description = "Block device containing the backup filesystem.";
      example = "/dev/disk/by-uuid/1234-5678";
    };

    mountPoint = lib.mkOption {
      type = lib.types.path;
      description = "Where to mount the backup filesystem.";
    };

    schedule = lib.mkOption {
      type = lib.types.str;
      default = "Sun 03:00";
      description = "When the backup should run.";
    };

    jobs = lib.mkOption {
      type = lib.types.attrsOf jobType;
      default = {};
      description = "Backup jobs registered by services.";
    };

    statusPort = lib.mkOption {
      type = lib.types.nullOr lib.types.port;
      default = null;
      example = 8090;
      description = "Local port that serves the backup status JSON. If null, status json is not persisted nor served.";
    };
  };

  config = {
    assertions = [
      {
        assertion = !cfg.enable || cfg.jobs != {};
        message = "services.backup.enable requires at least one backup job.";
      }
    ];

    systemd.services.server-backup = lib.mkIf cfg.enable {
      description = "Backup the services data on this server";

      serviceConfig = {
        Type = "oneshot";
        StateDirectory = statusDirName;
        StateDirectoryMode = "0755"; # caddy must be able to read

        ExecStart = pkgs.writeShellScript "server-backup" ''
          set -euo pipefail

          MOUNT_POINT="${cfg.mountPoint}"

          cleanup() {
            local exit_code=$?

            echo "Running backup cleanup..."

            ${jobCleanups}

            echo "Unmounting backup drive..."

            if ! ${pkgs.util-linux}/bin/umount "$MOUNT_POINT"; then
              echo "ERROR: failed to unmount backup drive"
              exit_code=1
            fi

            echo "Writing backup status..."
            now=$(${pkgs.coreutils}/bin/date -Iseconds)

            if [ "$exit_code" -eq 0 ]; then
              state="${statusSuccessStr}"
              last_success="$now"
            else
              state="${statusFailedStr}"
              # keep last successful timestamp
              last_success=$(${pkgs.jq}/bin/jq -r '.lastSuccess // ""' "${statusFile}" 2>/dev/null || true)
            fi

            # write
            ${pkgs.jq}/bin/jq -n \
              --arg state "$state" --arg run "$now" --arg ok "$last_success" \
              '{status: $state, lastRun: $run, lastSuccess: $ok}' > "${statusFile}.tmp"
            mv "${statusFile}.tmp" "${statusFile}"

            exit "$exit_code"
          }

          trap cleanup EXIT

          echo "Mounting backup drive..."

          mkdir -p "$MOUNT_POINT"

          ${pkgs.util-linux}/bin/mount \
            "${cfg.device}" \
            "$MOUNT_POINT"

          # Make absolutely sure that we mounted something.
          if ! ${pkgs.util-linux}/bin/mountpoint -q "$MOUNT_POINT"; then
            echo "ERROR: backup drive is not mounted"
            exit 1
          fi

          echo "Backup drive mounted."

          ${jobScripts}

          echo "All backup jobs completed."
        '';

        TimeoutStartSec = "6h";
      };
    };

    systemd.timers.server-backup = lib.mkIf cfg.enable {
      description = "Run server backup";

      wantedBy = [ "timers.target" ];

      timerConfig = {
        OnCalendar = cfg.schedule;
        Persistent = true;
      };
    };

    services.caddy.virtualHosts = lib.mkIf statusReportingEnabled {
      "http://127.0.0.1:${toString cfg.statusPort}" = {
        extraConfig = ''
          root * ${statusDir}
          file_server
        '';
      };
    };

    my.profiles.homepage.services = lib.mkIf statusReportingEnabled [
      {
        group = "System";
        name = "Backup";
        description = "Weekly server backup";
        icon = "mdi-backup-restore";
        widget = {
          type = "customapi";
          url = "http://127.0.0.1:${toString cfg.statusPort}/${statusFileName}";
          refreshInterval = 60000;
          mappings = [
            {
              field = "status";
              label = "Status";
              format = "text";
              remap = [
                { value = "${statusSuccessStr}"; to = "OK"; }
                { value = "${statusFailedStr}"; to = "Failed"; }
              ];
            }
            {
              field = "lastSuccess";
              label = "Last success";
              format = "relativeDate";
            }
          ];
        };
      }
    ];
  };
}
