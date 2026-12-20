{
  config,
  inputs,
  pkgs,
  ...
}:
{
  imports = [
    inputs.lanzaboote.nixosModules.lanzaboote
    inputs.self.nixosModules.root-reset
  ];

  # Each generation is an image of about 50 MB on the 1 GB ESP.
  boot.loader.systemd-boot.configurationLimit = 10;
  boot.loader.efi.canTouchEfiVariables = true;
  # The stub of lanzaboote ignores an edited command line (init=/bin/sh) only with Secure Boot on.
  boot.loader.systemd-boot.editor = false;

  # The keys of Microsoft are enrolled too: they sign the option ROM of the graphics card.
  boot.lanzaboote = {
    enable = true;
    pkiBundle = "/var/lib/sbctl";
    autoGenerateKeys.enable = true;
    autoEnrollKeys.enable = true;
  };
  environment.systemPackages = [ pkgs.sbctl ];
  environment.persistence."/persist".directories = [ "/var/lib/sbctl" ];

  rootReset = {
    enable = true;
    device = "/dev/mapper/cryptroot";
  };

  # No screen nor keyboard: the TPM unlocks the disk without a PIN, and when it refuses, the recovery
  # key is typed through this SSH. Its own port, so that its host key does not clash with the
  # system's on 2222.
  boot.initrd.network = {
    enable = true;
    ssh = {
      enable = true;
      port = 2223;
      # lanzaboote leaves the initrd unsigned: this key proves nothing once someone had the machine
      # in hand.
      hostKeys = [ "/persist/etc/ssh/initrd_ssh_host_ed25519_key" ];
      authorizedKeyFiles = config.users.users.kooka.openssh.authorizedKeys.keyFiles;
    };
  };
  boot.initrd.systemd.network = {
    enable = true;
    inherit (config.systemd.network) networks;
  };
}
