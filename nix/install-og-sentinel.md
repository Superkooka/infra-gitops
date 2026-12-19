# Install og-sentinel

Merge on `main` first: the image is built from it, so that the first run of comin changes nothing.

**1. Build the image.** The builder needs to run aarch64 binaries (QEMU in binfmt_misc, with the
`F` flag) and `extra-platforms = aarch64-linux` in `nix.conf`.

```sh
nix build 'git+https://forge.superkooka.com/Superkooka/infra-gitops?ref=main&dir=nix#og-sentinel-sd-image'
```

**2. Write the card**, by its id in `/dev/disk/by-id/`:

```sh
card=/dev/disk/by-id/usb-…
zstd -d --stdout result/sd-image/*.img.zst | sudo dd of="$card" bs=4M conv=fsync status=progress
```

**3. Add to `/persist`** the password asked by sudo, and the host key with its certificate
([SSH host keys](README.md#ssh-host-keys)):

```sh
sudo mount "$card-part2" /mnt
sudo mkdir -p /mnt/persist/passwords /mnt/persist/etc/ssh
nix run nixpkgs#mkpasswd -- -m yescrypt | sudo tee /mnt/persist/passwords/kooka > /dev/null
sudo chmod 600 /mnt/persist/passwords/kooka

key=/mnt/persist/etc/ssh/ssh_host_ed25519_key
sudo ssh-keygen -t ed25519 -N "" -C og-sentinel -f $key
cp $key.pub /tmp/og-sentinel.pub
ssh-keygen -s ~/.ssh/superkooka-host-ca -h -I og-sentinel -n og-sentinel /tmp/og-sentinel.pub
sudo install -m 644 /tmp/og-sentinel-cert.pub $key-cert.pub
sudo umount /mnt
```

**4. First boot**, on Ethernet. The ROM flashes the EEPROM from the firmware partition
(`hardware/pi4-hardware.nix`) and reboots, then the partition grows to the whole card. Give it a
fixed address in the DHCP of the router.

**5. Check:**

```sh
ssh -p 2222 kooka@og-sentinel
systemctl --failed
comin status                     # on main, nothing being built
sudo mount /dev/disk/by-label/FIRMWARE /mnt && ls /mnt/RECOVERY.000 && sudo umount /mnt
systemctl list-timers 'git-mirror-*'
```
