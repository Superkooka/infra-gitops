# The mirrored repositories, and cgit to browse and clone them over HTTP, from the local network:
# http://og-sentinel/ (or its address), `git clone http://og-sentinel/<name>`.
{ config, ... }:
let
  forge = name: description: {
    url = "https://forge.superkooka.com/Superkooka/${name}.git";
    section = "forge.superkooka.com";
    inherit description;
  };
  flake = url: description: {
    inherit url description;
    section = "Flake inputs";
  };
  github = repo: flake "https://github.com/${repo}.git";
in
{
  gitMirrors = {
    enable = true;
    web = {
      enable = true;
      virtualHost = "og-sentinel";
      description = "Read-only mirrors of forge.superkooka.com and of its upstreams";
    };
    repos = {
      # The infrastructure and the desktop, to rebuild the machines.
      infra-gitops = forge "infra-gitops" "Flux, Helm and k3s of the cluster, NixOS of the servers";
      nix-home = forge "nix-home" "NixOS and Home Manager of the desktop";

      # Their flake inputs, those of the forge then the others.
      nix-world-of-warcraft-addons = flake "https://forge.superkooka.com/Superkooka/nix-world-of-warcraft-addons.git" "World of Warcraft addons as Nix packages";
      steam_exporter = flake "https://forge.superkooka.com/Superkooka/steam_exporter.git" "Prometheus exporter of Steam";
      ue5-flake = flake "https://forge.superkooka.com/Superkooka/ue5-flake.git" "Unreal Engine 5 with Proton";
      disko = github "nix-community/disko" "Declarative disk partitioning";
      home-manager = github "nix-community/home-manager" "Manage a user environment using Nix";
      impermanence = github "nix-community/impermanence" "Persistent state on systems with ephemeral root storage";
      lanzaboote = github "nix-community/lanzaboote" "Secure Boot for NixOS";
      nix-flatpak = github "gmodena/nix-flatpak" "Declarative flatpak manager for NixOS";
      NUR = github "nix-community/NUR" "Nix User Repository";
      superpowers = github "obra/superpowers" "Skills library of Claude Code";
      # The channels used only, without the tags of the releases: the full history of nixpkgs, a few
      # GB, held by these branches. nixos-24.05, frozen since its end of life, ends on the commit
      # nix-home pins for TeamSpeak 3.
      nixpkgs = github "NixOS/nixpkgs" "Nix Packages collection and NixOS" // {
        branches = [
          "nixos-26.11"
          "nixos-unstable"
          "nixos-24.05"
        ];
        tags = false;
      };
    };
  };
  environment.persistence."/persist".directories = [
    {
      directory = config.gitMirrors.directory;
      user = "git-mirror";
      inherit (config.gitMirrors) group;
      mode = "0750";
    }
  ];

  # On the local network only: the router forwards nothing to it.
  networking.firewall.allowedTCPPorts = [ 80 ];
}
