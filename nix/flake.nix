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
  };

  outputs =
    { nixpkgs, ... }@inputs:
    let
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
    in
    {
      nixosModules = {
        root-reset = ./modules/nixos/root-reset.nix;
      };

      nixosConfigurations.og-server = nixpkgs.lib.nixosSystem {
        specialArgs = { inherit inputs; };
        modules = [ ./hosts/og-server ];
      };

      checks.x86_64-linux = {
        og-server-disks = import ./hosts/og-server/disko-test.nix { inherit inputs pkgs; };
      };

      formatter.x86_64-linux = pkgs.nixfmt-tree;
    };
}
