{
  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    # No trusted user but root (the default): a trusted user is root through the daemon, without
    # the password of sudo. Each host builds its system itself, by comin or by hand (README.md).
  };

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };
  nix.optimise.automatic = true;
}
