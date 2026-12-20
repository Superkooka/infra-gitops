# Gigabyte B550 GAMING X V2, AMD Ryzen 5 2600, 32 GB, NVMe, Realtek RTL8111, GeForce GTX 1060 6GB
# (Pascal).
{
  config,
  lib,
  modulesPath,
  pkgs,
  ...
}:
{
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
  ];

  boot.initrd.availableKernelModules = [
    "nvme"
    "xhci_pci"
    "ahci"
    "usbhid"
    "usb_storage"
    "sd_mod"
    # For the SSH of the initrd.
    "r8169"
  ];
  boot.kernelModules = [ "kvm-amd" ];

  # Updates are applied by hand, with `fwupdmgr update`.
  services.fwupd.enable = true;
  environment.persistence."/persist".directories = [ "/var/lib/fwupd" ];

  hardware.enableRedistributableFirmware = true;
  hardware.cpu.amd.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;

  # The LTS kernel, which the NVIDIA driver below follows.
  boot.kernelPackages = pkgs.linuxPackages;

  nixpkgs.config.allowUnfree = true;
  # Loads the driver; X stays disabled.
  services.xserver.videoDrivers = [ "nvidia" ];
  hardware.nvidia = {
    # The last branch that supports Pascal: neither the open modules nor the branches after 580 do.
    package = config.boot.kernelPackages.nvidiaPackages.legacy_580;
    open = false;
  };
}
