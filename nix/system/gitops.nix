# The remotes are tried in order, so that the host still converges while the forge, which runs on
# og-server, is down. Any of them could serve other commits: only those signed by the user, or by
# the forge when it merges a pull request, are deployed.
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

  # Without the last commit deployed, comin would refuse no older main after a reboot. The flake
  # inputs are cached here rather than in /root, reset at each boot.
  systemd.services.comin.environment.XDG_CACHE_HOME = "/var/cache/comin";
  environment.persistence."/persist".directories = [
    "/var/lib/comin"
    "/var/cache/comin"
  ];
}
