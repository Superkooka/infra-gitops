# The firmware partition of sd-image-aarch64.nix for the Pi 4 only, without the profile of the
# installers it imports: its tools, and ZFS, NTFS, XFS... built for the kernel.
{
  modulesPath,
  pkgs,
  ...
}:
let
  firmware = "${pkgs.raspberrypifw}/share/raspberrypi/boot";
  configTxt = pkgs.writeText "config.txt" ''
    kernel=u-boot.bin

    arm_64bit=1

    # U-Boot needs it, whether the UART is used or not.
    enable_uart=1

    # Keeps the firmware from overwriting the framebuffer of the mainline kernel with its
    # low-voltage or overtemperature warnings.
    avoid_warnings=1

    enable_gic=1
    armstub=armstub8-gic.bin

    disable_overscan=1

    arm_boost=1
  '';

  # Flashed in the EEPROM at the first boot only: the ROM runs recovery.bin, which writes
  # pieeprom.upd then renames itself to RECOVERY.000, and nothing rewrites the firmware partition
  # after the image.
  bootloader = "${pkgs.raspberrypi-eeprom}/lib/firmware/raspberrypi/bootloader-2711/default";
  bootloaderConfig = pkgs.writeText "boot.conf" ''
    [all]
    BOOT_UART=0
    WAKE_ON_GPIO=1
    POWER_OFF_ON_HALT=0
    NET_INSTALL_AT_POWER_ON=1
    # The SD card, then USB mass storage, then again.
    BOOT_ORDER=0xf41
  '';
  eeprom = pkgs.runCommand "pi4-eeprom-update" { nativeBuildInputs = [ pkgs.raspberrypi-eeprom ]; } ''
    mkdir $out
    image=$(ls ${bootloader}/pieeprom-*.bin | sort | tail -n 1)
    rpi-eeprom-config --config ${bootloaderConfig} --out $out/pieeprom.upd "$image"
    # Its timestamp is SOURCE_DATE_EPOCH, for a reproducible image.
    rpi-eeprom-digest -c 2711 -i $out/pieeprom.upd -o $out/pieeprom.sig
    cp ${bootloader}/recovery.bin $out/
  '';
in
{
  imports = [ (modulesPath + "/installer/sd-card/sd-image.nix") ];

  boot.loader.grub.enable = false;
  boot.loader.generic-extlinux-compatible = {
    enable = true;
    configurationLimit = 5;
  };

  boot.kernelPackages = pkgs.linuxPackages;
  boot.kernelParams = [ "console=tty1" ];

  # The trim of an SD card is not worth it.
  services.fstrim.enable = false;

  sdImage.populateFirmwareCommands = ''
    (cd ${firmware} && cp fixup4*.dat start4*.elf bcm2711-rpi-4-b.dtb $NIX_BUILD_TOP/firmware/)
    cp ${pkgs.ubootRaspberryPiAarch64}/u-boot.bin firmware/u-boot.bin
    cp ${pkgs.raspberrypi-armstubs}/armstub8-gic.bin firmware/armstub8-gic.bin
    cp ${configTxt} firmware/config.txt
    cp ${eeprom}/* firmware/
  '';
}
