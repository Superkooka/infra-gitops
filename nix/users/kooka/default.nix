{
  users.users.kooka = {
    isNormalUser = true;
    uid = 1000;
    hashedPasswordFile = "/persist/passwords/kooka";
    extraGroups = [
      "wheel"
    ];
    openssh.authorizedKeys.keyFiles = [ ./authorized_keys ];
  };

  # No password: nobody logs in as root, sudo from kooka instead.
  users.users.root.hashedPassword = "!";
}
