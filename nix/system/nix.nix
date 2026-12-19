{
  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    # nixos-rebuild --target-host copies the closure as the user who logs in.
    trusted-users = [ "@wheel" ];
  };

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };
  nix.optimise.automatic = true;

  # Only for the NVIDIA driver.
  nixpkgs.config.allowUnfree = true;
}
