# Docker of the game servers: Pelican Wings runs in the cluster (k3s/apps/*/game/pelican-wings) and
# starts the servers through the socket of this daemon, with their files in /var/lib/pelican.
# Docker publishes the ports of the servers itself, ahead of the firewall.
{
  virtualisation.docker = {
    enable = true;
    daemon.settings = {
      # Away from the networks of k3s (10.42.0.0/16 and 10.43.0.0/16) and of Wings (pelican0,
      # 172.18.0.0/16).
      bip = "172.20.0.1/16";
      default-address-pools = [
        {
          base = "172.25.0.0/16";
          size = 24;
        }
      ];
    };
    # Images of the eggs that no server uses any more.
    autoPrune = {
      enable = true;
      dates = "weekly";
    };
  };

  # Configuration of Wings, written by the panel; its data has its own subvolume (disko.nix).
  environment.persistence."/persist".directories = [ "/etc/pelican" ];

  users.users.pelican = {
    uid = 988;
    group = "pelican";
    isSystemUser = true;
  };
  users.groups.pelican.gid = 988;
}
