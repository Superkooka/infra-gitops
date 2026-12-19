{ pkgs, ... }:
{
  time.timeZone = "Europe/Paris";
  i18n.defaultLocale = "en_US.UTF-8";

  services.journald.settings.Journal.SystemMaxUse = "2G";

  # SSD trim, weekly.
  services.fstrim.enable = true;
  # Scrub of the btrfs of the system disk: checksums of every block checked monthly.
  services.btrfs.autoScrub = {
    enable = true;
    fileSystems = [ "/" ];
  };

  # Firmware of the devices from the LVFS. Its timer only refreshes the metadata;
  # updates are applied by hand, with `fwupdmgr update`.
  services.fwupd.enable = true;

  programs.git.enable = true;
  environment.systemPackages = with pkgs; [
    btop
    curl
    dnsutils
    jq
    lsof
    pciutils
    smartmontools
    tcpdump
    usbutils
  ];
}
