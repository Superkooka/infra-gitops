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

  # The LTS kernel: the NVIDIA driver of nvidia.nix follows it, and a server has no use for newer
  # hardware support.
  boot.kernelPackages = pkgs.linuxPackages;

  # Each generation is an image of about 50 MB on the 1 GB ESP.
  boot.loader.systemd-boot.configurationLimit = 10;
  boot.loader.efi.canTouchEfiVariables = true;
  # No editing of the kernel command line in the menu, such as init=/bin/sh. With Secure Boot on,
  # the stub of lanzaboote ignores it anyway; this covers the firmware with Secure Boot off.
  boot.loader.systemd-boot.editor = false;

  # Secure Boot: lanzaboote replaces systemd-boot and signs the images. The first boot generates the
  # keys in /var/lib/sbctl and puts them on the ESP; systemd-boot enrolls them, with those of
  # Microsoft that sign the firmware of the graphics card, at the first boot with the firmware in
  # setup mode.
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

  # Without a screen nor a keyboard, the TPM opens the disk alone, without a PIN: Secure Boot keeps
  # a modified system from getting the key. When it refuses, such as after a firmware update, the
  # recovery key is typed through SSH, on its own port so that its host key does not clash with the
  # one of the system on 2222. Log in as root, then run systemd-tty-ask-password-agent.
  boot.initrd.network = {
    enable = true;
    ssh = {
      enable = true;
      port = 2223;
      # Generated at install, see README.md. Copied in the initrd, which lanzaboote leaves unsigned:
      # this key proves nothing once someone had the machine in hand.
      hostKeys = [ "/persist/etc/ssh/initrd_ssh_host_ed25519_key" ];
      authorizedKeyFiles = config.users.users.kooka.openssh.authorizedKeys.keyFiles;
    };
  };
  # The network of the initrd, the same as the system's (network.nix).
  boot.initrd.systemd.network = {
    enable = true;
    inherit (config.systemd.network) networks;
  };
}
