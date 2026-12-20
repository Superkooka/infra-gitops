{ pkgs, ... }:
{
  time.timeZone = "Europe/Paris";
  i18n.defaultLocale = "en_US.UTF-8";

  services.journald.settings.Journal.SystemMaxUse = "2G";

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
