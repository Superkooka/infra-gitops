# What leaves a host: the metrics to og-server only, the journal without personal data.
{ inputs }:
{ pkgs, ... }:
{
  name = "monitoring";

  nodes.server = {
    virtualisation.vlans = [ 1 ];
    networking.useDHCP = false;
    networking.interfaces.eth1.ipv4.addresses = pkgs.lib.mkForce [
      {
        address = "192.168.0.11";
        prefixLength = 24;
      }
      # Another machine of the network.
      {
        address = "192.168.0.12";
        prefixLength = 24;
      }
    ];
    networking.firewall.enable = false;
    # On the port of Traefik.
    systemd.services.loki.serviceConfig.AmbientCapabilities = [ "CAP_NET_BIND_SERVICE" ];
    services.loki = {
      enable = true;
      configuration = {
        auth_enabled = false;
        server.http_listen_port = 80;
        common = {
          path_prefix = "/var/lib/loki";
          replication_factor = 1;
          ring.instance_addr = "127.0.0.1";
          ring.kvstore.store = "inmemory";
          storage.filesystem.chunks_directory = "/var/lib/loki/chunks";
          storage.filesystem.rules_directory = "/var/lib/loki/rules";
        };
        schema_config.configs = [
          {
            from = "2024-01-01";
            store = "tsdb";
            object_store = "filesystem";
            schema = "v13";
            index.prefix = "index_";
            index.period = "24h";
          }
        ];
      };
    };
  };

  nodes.host = {
    imports = [
      inputs.comin.nixosModules.comin
      ./monitoring.nix
    ];
    virtualisation.vlans = [ 1 ];
    networking.useDHCP = false;
    networking.interfaces.eth1.ipv4.addresses = pkgs.lib.mkForce [
      {
        address = "192.168.0.4";
        prefixLength = 24;
      }
    ];
    services.fail2ban.enable = true;
    services.openssh.enable = true;
    # What it answers once a commit that leaves the system unchanged is built.
    services.comin.package = pkgs.writeShellScriptBin "comin" ''
      system=$(readlink -f /run/current-system)
      ${pkgs.jq}/bin/jq -n --arg system "$system" '
        def generation($commit): { out_path: $system, source: { git: {
          selected_commit_id: $commit, selected_branch_name: "main" } } };
        { builder: { generation: generation("new") }, deployer: { deployment: { generation: generation("old") } } }'
    '';
  };

  testScript = ''
    import json

    def logs():
        query = "query=%7Bhost%3D%22host%22%7D&since=1h&limit=5000"
        answer = json.loads(server.succeed(f"curl -sf 'http://192.168.0.11/loki/api/v1/query_range?{query}'"))
        return "\n".join(line for stream in answer["data"]["result"] for _, line in stream["values"])

    def say(priority, message):
        host.succeed(f"systemd-run --wait -q sh -c 'echo \"<{priority}>{message}\"'")

    start_all()
    server.wait_for_unit("loki.service")
    server.wait_until_succeeds("curl -sf http://192.168.0.11/ready", timeout=120)
    host.wait_for_unit("multi-user.target")

    with subtest("the metrics"):
        host.wait_for_file("/run/metrics/host/host.prom")
        node = server.succeed("curl -sf http://192.168.0.4:9101/metrics")
        assert 'nixos_running_commit_info{branch="main",commit_id="new"} 1' in node, node
        assert "nixos_reboot_required 0" in node
        assert "node_textfile_scrape_error 0" in node
        assert 'node_systemd_unit_state{name="alloy.service",state="active",type="simple"} 1' in node
        assert 'node_filesystem_size_bytes{device="/dev/vda",device_error="",fstype="ext4",mountpoint="/"}' in node
        server.wait_until_succeeds("curl -sf http://192.168.0.4:9191/metrics | grep -q 'f2b_up 1'")

    with subtest("only to og-server"):
        for port in [9101, 9191]:
            server.fail(f"curl -sf --max-time 3 --interface 192.168.0.12 http://192.168.0.4:{port}/metrics")

    with subtest("the journal, without personal data"):
        say(4, "login failed: user=alice from=203.0.113.7 mail=bob@example.org")
        say(6, "nothing to see")
        server.wait_until_succeeds("curl -sf 'http://192.168.0.11/loki/api/v1/label/app/values' | grep -q run-", timeout=60)
        host.succeed("sleep 5")
        lines = logs()
        assert "login failed: user=<user> from=203.0.113.x mail=<email>" in lines, lines
        for leak in ["alice", "203.0.113.7", "bob@", "nothing to see"]:
            assert leak not in lines, lines

    with subtest("nothing is lost while Loki is down"):
        server.succeed("systemctl stop loki.service")
        say(3, "said during the outage")
        host.succeed("sleep 40")
        server.succeed("systemctl start loki.service")
        server.wait_until_succeeds("curl -sf http://192.168.0.11/ready", timeout=120)
        host.succeed("sleep 60")
        assert "said during the outage" in logs()
  '';
}
