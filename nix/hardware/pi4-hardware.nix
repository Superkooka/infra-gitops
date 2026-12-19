# Raspberry Pi 4: its firmware and U-Boot on the first partition of the SD card, which boot the kernel
# and the initrd of each generation through extlinux, and the mainline kernel that supports it.
#
# Nothing of what the host lays out on the card nor runs: that stays in hosts/og-sentinel. Another
# board for the same host replaces this file.
{
  lib,
  modulesPath,
  pkgs,
  ...
}:
{
  # The firmware partition of the Pi, U-Boot and extlinux.
  imports = [ (modulesPath + "/installer/sd-card/sd-image-aarch64.nix") ];

  boot.kernelPackages = pkgs.linuxPackages;
  # Only the HDMI console: the serial ports of the image are for other boards.
  boot.kernelParams = lib.mkForce [ "console=tty1" ];
  # Each generation is a kernel and an initrd on the card.
  boot.loader.generic-extlinux-compatible.configurationLimit = 5;
}
