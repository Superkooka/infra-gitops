# GitOps of the hosts: comin polls this repository every minute and switches the host to the last
# commit of main, evaluated and built on the host itself from nixosConfigurations.<hostname> of
# nix/flake.nix. A branch testing-<hostname> on top of main is tried first with `test`: active
# until the next reboot, without a boot entry. Commits forced onto main are refused, and so is a
# main behind the last one deployed.
#
# The remotes are tried in order, so that the host still converges while the forge, which runs on
# og-server, is down. Any remote, such as the mirror on GitHub, could serve other commits: only one
# signed by the user, or by the forge when it merges a pull request, is deployed.
#
# It never reboots: a new kernel or initrd waits for a reboot by hand (`comin status` tells it).
{ inputs, ... }:
let
  remote = name: url: {
    inherit name url;
    branches.main.name = "main";
  };
in
{
  imports = [ inputs.comin.nixosModules.comin ];

  services.comin = {
    enable = true;
    repositorySubdir = "nix";
    remotes = [
      (remote "forge" "https://forge.superkooka.com/Superkooka/infra-gitops.git")
      (remote "github" "https://github.com/Superkooka/infra-gitops.git")
    ];
    gpgPublicKeyPaths = [
      "${../users/kooka/git-signing-key.asc}"
      "${./forgejo-signing-key.asc}"
    ];
  };

  # Its clone and the last commit deployed, without which it would refuse nothing after a reboot.
  # The fetches of the flake inputs are cached beside it rather than in /root, reset at each boot
  # (and in memory on og-sentinel).
  systemd.services.comin.environment.XDG_CACHE_HOME = "/var/cache/comin";
  environment.persistence."/persist".directories = [
    "/var/lib/comin"
    "/var/cache/comin"
  ];
}
