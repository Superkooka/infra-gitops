{
  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    # No trusted user but root: a trusted user is root through the daemon, without the password of
    # sudo.
  };

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };
  nix.optimise.automatic = true;
}
