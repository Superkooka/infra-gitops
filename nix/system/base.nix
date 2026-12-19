{ pkgs, ... }:
{
  time.timeZone = "Europe/Paris";
  i18n.defaultLocale = "en_US.UTF-8";

  services.journald.settings.Journal.SystemMaxUse = "2G";

  # SSD trim, weekly.
  services.fstrim.enable = true;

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
