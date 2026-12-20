{
  description = "NixOS configuration of the servers of the infrastructure";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    # Disks, root reset and Secure Boot of the hosts.
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    impermanence = {
      url = "github:nix-community/impermanence";
      inputs.nixpkgs.follows = "nixpkgs";
      # Only its NixOS module is used.
      inputs.home-manager.follows = "";
    };
    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.2.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Each host pulls this repository and switches to its main branch (system/gitops.nix).
    comin = {
      url = "github:nlewo/comin/v0.15.0";
      inputs.nixpkgs.follows = "nixpkgs";
      # Only its NixOS module and package are used.
      inputs.treefmt-nix.follows = "";
      inputs.flake-compat.follows = "";
    };
  };

  outputs =
    { self, nixpkgs, ... }@inputs:
    let
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
    in
    {
      nixosModules = {
        git-mirrors = ./modules/nixos/git-mirrors.nix;
        root-reset = ./modules/nixos/root-reset.nix;
      };

      nixosConfigurations = {
        og-server = nixpkgs.lib.nixosSystem {
          specialArgs = { inherit inputs; };
          modules = [ ./hosts/og-server ];
        };
        og-sentinel = nixpkgs.lib.nixosSystem {
          specialArgs = { inherit inputs; };
          modules = [ ./hosts/og-sentinel ];
        };
      };

      # The image to write on the SD card of og-sentinel: nix build ./nix#packages.aarch64-linux.og-sentinel-sd-image
      packages.aarch64-linux.og-sentinel-sd-image =
        self.nixosConfigurations.og-sentinel.config.system.build.sdImage;

      checks.x86_64-linux = {
        og-server-disks = import ./hosts/og-server/disko-test.nix { inherit inputs pkgs; };
        git-mirrors = pkgs.testers.runNixOSTest ./modules/nixos/git-mirrors-test.nix;
      };

      formatter.x86_64-linux = pkgs.nixfmt-tree;
    };
}
