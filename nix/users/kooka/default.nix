{
  users.users.kooka = {
    isNormalUser = true;
    # Written at install by mkpasswd, see README.md. Asked by sudo only: SSH takes keys alone.
    hashedPasswordFile = "/persist/passwords/kooka";
    extraGroups = [
      "wheel"
      "docker"
    ];
    openssh.authorizedKeys.keyFiles = [ ./authorized_keys ];
  };

  # No password: nobody logs in as root, sudo from kooka instead.
  users.users.root.hashedPassword = "!";
}
