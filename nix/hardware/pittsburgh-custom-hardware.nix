# The custom-built tower of og-server: Gigabyte B550 GAMING X V2, AMD Ryzen 5 2600, 32 GB, NVMe,
# Realtek RTL8111 Ethernet, GeForce GTX 1060 6GB (Pascal).
#
# The drivers, firmware and kernel its components need, and nothing of what the host does with them:
# disks, boot, network and services stay in hosts/og-server. Another machine for the same host
# replaces this file.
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
    # Ethernet, for the SSH of the initrd (hosts/og-server/boot.nix).
    "r8169"
  ];
  boot.kernelModules = [ "kvm-amd" ];

  # Firmware of the devices from the LVFS. Its timer only refreshes the metadata;
  # updates are applied by hand, with `fwupdmgr update`.
  services.fwupd.enable = true;
  environment.persistence."/persist".directories = [ "/var/lib/fwupd" ];

  hardware.enableRedistributableFirmware = true;
  hardware.cpu.amd.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;

  # The LTS kernel: the NVIDIA driver below follows it, and a server has no use for newer hardware
  # support.
  boot.kernelPackages = pkgs.linuxPackages;

  # The driver of the GPU, not free software. Loaded without X, which stays disabled; what uses it,
  # the transcoding of Jellyfin through the cluster, is in hosts/og-server/nvidia.nix.
  nixpkgs.config.allowUnfree = true;
  services.xserver.videoDrivers = [ "nvidia" ];
  hardware.nvidia = {
    # The last branch that supports Pascal: neither the open modules nor the branches after 580 do.
    package = config.boot.kernelPackages.nvidiaPackages.legacy_580;
    open = false;
  };
}
