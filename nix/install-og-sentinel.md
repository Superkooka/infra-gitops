# Install og-sentinel

The card is written from an image built on the desktop, from the commit of `main` that comin will
deploy, so that its first run changes nothing. Merge on `main` first: until it holds og-sentinel,
its comin fails.

**1. Build the image.** The machine that builds needs to run aarch64 binaries: in nix-home, on
NixOS, `boot.binfmt.emulatedSystems = [ "aarch64-linux" ];`. Most of the system comes from the
binary cache of NixOS.

```sh
nix build 'git+https://forge.superkooka.com/Superkooka/infra-gitops?ref=main&dir=nix#og-sentinel-sd-image'
```

The image also updates the bootloader in the EEPROM of the Pi, to the release of nixpkgs and the
configuration of `hardware/pi4-hardware.nix`: at the first boot the ROM runs `recovery.bin` from
the firmware partition, which flashes `pieeprom.upd`, renames itself to `RECOVERY.000` and boots.
Nothing rewrites that partition afterwards, so it happens once, at each install.

**2. Write the card**, named by its id, never `/dev/sdX`, which can be another disk:

```sh
ls -l /dev/disk/by-id/ | grep -i usb
card=/dev/disk/by-id/usb-…   # the card reader
zstd -d --stdout result/sd-image/*.img.zst | sudo dd of="$card" bs=4M conv=fsync status=progress
```

**3. Before the first boot, on the card**, in its second partition (`NIXOS_SD`): the password asked
by sudo, and the host key of SSH with its certificate (see
[SSH host keys](README.md#ssh-host-keys)), so that the first connection is trusted.

```sh
sudo mount "$card-part2" /mnt
sudo mkdir -p /mnt/persist/passwords /mnt/persist/etc/ssh
nix-shell -p mkpasswd --run 'mkpasswd -m yescrypt' | sudo tee /mnt/persist/passwords/kooka > /dev/null
sudo chmod 600 /mnt/persist/passwords/kooka

sudo ssh-keygen -t ed25519 -N "" -C og-sentinel -f /mnt/persist/etc/ssh/ssh_host_ed25519_key
cp /mnt/persist/etc/ssh/ssh_host_ed25519_key.pub /tmp/og-sentinel.pub
# Its address, if the router already reserves it, can be added to -n.
ssh-keygen -s ~/.ssh/superkooka-host-ca -h -I og-sentinel -n og-sentinel /tmp/og-sentinel.pub
sudo install -m 644 /tmp/og-sentinel-cert.pub /mnt/persist/etc/ssh/ssh_host_ed25519_key-cert.pub
sudo umount /mnt
```

**4. First boot**, on Ethernet. It flashes the EEPROM and reboots, then grows the partition to the
whole card. Find its lease in the router (the MAC of a Pi starts with `dc:a6:32`, `e4:5f:01`,
`d8:3a:dd` or `2c:cf:67`) and give it a fixed address.

**5. Check it:**

```sh
ssh -p 2222 kooka@og-sentinel           # no question about the host key
systemctl --failed
comin status                            # on the commit of main, nothing being built
df -h /sd                               # the whole card
sudo mount /dev/disk/by-label/FIRMWARE /mnt && ls /mnt/RECOVERY.000 && sudo umount /mnt
systemctl list-timers 'git-mirror-*'
journalctl -fu git-mirror-nixpkgs       # the first fetch is a few GB: hours
curl -sI http://og-sentinel/ | head -n 1
```
