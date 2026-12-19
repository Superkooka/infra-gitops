# On 2222 on every server: on og-server, 22 belongs to Forgejo, through Traefik
# (git@forge.superkooka.com).
{
  services.openssh = {
    enable = true;
    ports = [ 2222 ];
    openFirewall = true;
    # In /persist, so that clients keep trusting the server across the reset of / and reinstalls.
    hostKeys = [
      {
        type = "ed25519";
        path = "/persist/etc/ssh/ssh_host_ed25519_key";
      }
    ];
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      AllowUsers = [ "kooka" ];
      X11Forwarding = false;
    };
  };
}
