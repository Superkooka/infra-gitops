# Everything refused but what a module opens, next to the service it opens it for.
{
  networking.firewall = {
    enable = true;
    # Not logged: the scans of the Internet would flood the journal.
    logRefusedConnections = false;
  };

  # Bans for an hour, then longer at each new ban, the addresses that fail to log in through SSH.
  services.fail2ban = {
    enable = true;
    maxretry = 5;
    bantime = "1h";
    ignoreIP = [ "192.168.0.0/24" ];
    bantime-increment = {
      enable = true;
      maxtime = "1w";
      overalljails = true;
    };
    # The sshd jail is enabled by the module, on the ports of services.openssh.
  };
  # Bans and their count, across reboots: the increment counts from it.
  environment.persistence."/persist".directories = [ "/var/lib/fail2ban" ];
}
