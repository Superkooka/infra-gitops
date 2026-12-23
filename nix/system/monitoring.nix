# What the Prometheus and the Loki of the cluster (k3s/apps/base/monitoring) know of the hosts. On the
# hosts rather than in the cluster: og-sentinel is out of it, and a node still says why its pods do
# not start.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  # In memory, for the SD card. One directory per service that writes metrics.
  textfiles = "/run/metrics";
in
{
  services.prometheus.exporters = {
    node = {
      enable = true;
      # Not 9100: the exporter of the Prometheus chart holds it on og-server until Flux removes it,
      # which can be after this one starts.
      port = 9101;
      enabledCollectors = [ "systemd" ];
      # Without what Kubernetes and Docker create by the hundred: volumes, interfaces, mounts.
      extraFlags = [
        "--collector.textfile.directory=${textfiles}/*"
        "--collector.filesystem.mount-points-include=^/(boot|mnt/md0|sd)?$$"
        "--collector.diskstats.device-include=^(nvme[0-9]+n[0-9]+|mmcblk[0-9]+|md[0-9]+)$$"
        "--collector.netdev.device-include=^e"
        "--collector.netclass.ignored-devices=^[^e]"
        "--collector.systemd.unit-include=.+[.](service|timer)"
      ];
    };

    fail2ban = {
      enable = true;
      host = "0.0.0.0";
      # Else it stops with fail2ban, and systemd gives up restarting it.
      exitOnError = false;
    };
  };

  # To Prometheus only: the pods leave the cluster with the address of og-server. There, they come in
  # through a trusted interface.
  networking.firewall.extraCommands =
    lib.concatMapStrings
      (port: ''
        iptables -A nixos-fw -p tcp -s 192.168.0.11 --dport ${toString port} -j nixos-fw-accept
      '')
      (
        with config.services;
        [
          comin.exporter.port
          prometheus.exporters.fail2ban.port
          prometheus.exporters.node.port
        ]
      );

  # What no exporter tells.
  systemd.services.host-metrics = {
    description = "Metrics of the deployment and of the file systems, for node_exporter";
    wantedBy = [ "multi-user.target" ];
    path = [
      config.services.comin.package
      pkgs.jq
    ];
    # A loop rather than a timer, which would write in the journal, so on the SD card, every minute.
    script = ''
      while true; do
        {
          # The exporter of comin keeps the commit of the last switch, and most commits of this
          # repository leave the system unchanged. comin evaluates them all: the last one that gives
          # the running system is the one deployed.
          # Neither, or comin that does not answer: "unknown", which is not the last commit.
          { comin status --json || echo null; } | jq -r --arg running "$(readlink -f /run/current-system)" '
            [.builder.generation, .deployer.deployment.generation]
            | map(select(.out_path == $running))[0].source.git
              // { selected_commit_id: "unknown", selected_branch_name: "unknown" }
            | "nixos_running_commit_info{commit_id=\"\(.selected_commit_id)\",branch=\"\(.selected_branch_name)\"} 1"
          ' || true

          # The one of comin goes back to 0 when comin restarts.
          reboot=0
          for part in initrd kernel kernel-modules; do
            if [ "$(readlink -f /run/booted-system/$part)" != "$(readlink -f /run/current-system/$part)" ]; then
              reboot=1
            fi
          done
          echo "nixos_reboot_required $reboot"

          # The SD card has no SMART: its first errors show here. So do those of the RAID.
          for errors in /sys/fs/ext4/*/errors_count; do
            [ -e "$errors" ] || continue
            device=''${errors%/*}
            echo "node_ext4_errors{device=\"''${device##*/}\"} $(< "$errors")"
          done
        } > "$RUNTIME_DIRECTORY/metrics.tmp"
        mv "$RUNTIME_DIRECTORY/metrics.tmp" "$RUNTIME_DIRECTORY/host.prom"
        sleep 60
      done
    '';
    serviceConfig = {
      Restart = "always";
      RestartSec = "1min";
      DynamicUser = true;
      # The socket of comin.
      SupplementaryGroups = [ "users" ];
      RuntimeDirectory = "metrics/host";
      ProtectHome = true;
      PrivateNetwork = true;
      CapabilityBoundingSet = "";
    };
  };

  # The journal, filtered and anonymised on the host, by the same rules as the logs of the pods.
  # Through Traefik: Loki has no other door for og-sentinel.
  services.alloy = {
    enable = true;
    extraFlags = [ "--disable-reporting" ];
  };
  environment.etc = {
    # Read rather than linked: the path of the repository changes with each commit.
    "alloy/clean.alloy".text = builtins.readFile ../../k3s/apps/base/monitoring/alloy/clean.alloy;
    "alloy/journal.alloy".source = ./journal.alloy;
  };
}
