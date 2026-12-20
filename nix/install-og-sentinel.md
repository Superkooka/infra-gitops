# Install og-sentinel

The SD card is written from the image of `main`, so that the first run of comin changes nothing.

1. **Image**, built on a machine that runs aarch64 binaries (QEMU in binfmt_misc with the `F` flag,
   `extra-platforms = aarch64-linux`):
   `nix build 'git+https://forge.superkooka.com/Superkooka/infra-gitops?ref=main&dir=nix#packages.aarch64-linux.og-sentinel-sd-image'`.
2. **Card**: the image, decompressed with `zstd -dc`, written with `dd`; then, under `persist/` of
   its partition `NIXOS_SD`:
   - `passwords/kooka`: the hash of `mkpasswd -m yescrypt`, mode 600, asked by sudo;
   - `etc/ssh/ssh_host_ed25519_key`, `.pub` and `-cert.pub`: the host key and its certificate
     ([SSH host keys](README.md#ssh-host-keys)).

   Without a card reader, the Pi writes its own card (`/dev/mmcblk0`), booted from a USB stick
   (Raspberry Pi OS Lite with SSH), the card inserted once booted or `BOOT_ORDER=0xf14`.
3. **First boot**, on Ethernet: the EEPROM is flashed from the firmware partition (`RECOVERY.000`
   once done) and the partition grows to the whole card. Fixed address in the DHCP of the router.
