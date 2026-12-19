# What every server of the infrastructure shares; what a host runs lives in hosts/.
{
  imports = [
    ./base.nix
    ./firewall.nix
    ./gitops.nix
    ./nix.nix
    ./persistence.nix
    ./ssh.nix
  ];
}
