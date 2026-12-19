# On 2222 on every server: on og-server, 22 belongs to Forgejo, through Traefik
# (git@forge.superkooka.com).
{
  services.openssh = {
    enable = true;
    ports = [ 2222 ];
    openFirewall = true;
    # In /persist, so that it survives the reset of /.
    hostKeys = [
      {
        type = "ed25519";
        path = "/persist/etc/ssh/ssh_host_ed25519_key";
      }
    ];
    settings = {
      # The host key signed by the SSH CA of the hosts, whose public key the clients trust
      # (@cert-authority): written at install next to the key, see README.md. A client trusts a new
      # key, such as after a reinstall, with no change. sshd starts without it, on the key alone.
      HostCertificate = "/persist/etc/ssh/ssh_host_ed25519_key-cert.pub";
      PermitRootLogin = "no";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      AllowUsers = [ "kooka" ];
      X11Forwarding = false;
    };
  };
}
