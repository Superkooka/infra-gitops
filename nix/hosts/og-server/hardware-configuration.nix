# Gigabyte B550 GAMING X V2, AMD Ryzen 5 2600, 32 GB.
{
  config,
  lib,
  modulesPath,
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
    # Ethernet, for the SSH of the initrd (boot.nix).
    "r8169"
  ];
  boot.kernelModules = [ "kvm-amd" ];

  # The filesystems of the system disk come from disko.nix, the RAID from storage.nix.
  # Swap in compressed memory only.
  zramSwap.enable = true;

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
  hardware.enableRedistributableFirmware = true;
  hardware.cpu.amd.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
}
