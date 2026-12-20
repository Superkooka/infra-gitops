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

  users.users.root.hashedPassword = "!";
}
