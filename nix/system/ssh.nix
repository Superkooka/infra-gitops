# On og-server, 22 belongs to Forgejo (git@forge.superkooka.com).
{
  services.openssh = {
    enable = true;
    ports = [ 2222 ];
    openFirewall = true;
    hostKeys = [
      {
        type = "ed25519";
        path = "/persist/etc/ssh/ssh_host_ed25519_key";
      }
    ];
    settings = {
      # Signed by the SSH CA that the clients trust: a reinstall changes nothing for them.
      HostCertificate = "/persist/etc/ssh/ssh_host_ed25519_key-cert.pub";
      PermitRootLogin = "no";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      AllowUsers = [ "kooka" ];
      X11Forwarding = false;
    };
  };
}
