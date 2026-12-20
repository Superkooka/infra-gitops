# Each module opens the ports of its service.
{
  networking.firewall = {
    enable = true;
    # Not logged: the scans of the Internet would flood the journal.
    logRefusedConnections = false;
  };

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
  };
  # The increment counts from the previous bans.
  environment.persistence."/persist".directories = [ "/var/lib/fail2ban" ];
}
