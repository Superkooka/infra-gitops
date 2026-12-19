# Install og-server

Migration from Debian. The install wipes the NVMe: the state of the cluster goes through the RAID,
then back into its subvolumes before the first boot, so that k3s and Longhorn start as after a
reboot.

| On Debian | On NixOS |
|---|---|
| `/var/lib/rancher`, without `k3s/agent/containerd` and `k3s/data` | `/var/lib/rancher` |
| `/var/lib/longhorn` | `/var/lib/longhorn` |
| `/var/lib/pelican` | `/var/lib/pelican` |
| `/etc/pelican` | `/persist/etc/pelican` |
| `/etc/rancher/node` | `/persist/etc/rancher/node` |
| `/etc/ssh/ssh_host_ed25519_key*`, with its certificate | `/persist/etc/ssh/` |

Created at install: `/persist/etc/ssh/initrd_ssh_host_ed25519_key`, the host key of the SSH of the
initrd, and `/persist/passwords/kooka` (`mkpasswd -m yescrypt`, mode 600).

1. **Back up** the Longhorn volumes to the NFS of the RAID.
2. **On Debian**: `systemctl disable --now k3s docker`, `k3s-killall.sh`, then the state above and a
   clone of this repository, `nix/` committed, copied to `/mnt/md0/migration`
   (`rsync -aHAXS --numeric-ids`).
3. **Firmware**: Secure Boot in setup mode, TPM on.
4. **From the NixOS ISO**, `md0` assembled and mounted read-only:
   ```sh
   flake=/md0/migration/infra-gitops/nix
   nix run --inputs-from $flake disko -- --mode destroy,format,mount --flake $flake#og-server
   # state and files above into /mnt
   nixos-install --flake $flake#og-server --no-root-passwd
   ```
5. **First boot**, with the LUKS passphrase: lanzaboote enrolls its keys at the next boot
   (`sbctl status`). Administrator password in the firmware.
6. **TPM**, once Secure Boot is on, on `/dev/disk/by-partlabel/disk-main-luks`:
   ```sh
   systemd-cryptenroll --recovery-key $dev
   systemd-cryptenroll --tpm2-device=auto \
     --tpm2-pcrs=7+15:sha256=0000000000000000000000000000000000000000000000000000000000000000 $dev
   systemd-cryptenroll --wipe-slot=password $dev   # once a reboot opened it alone
   ```
7. **Check** the node, the pods and the Longhorn volumes, then remove `/mnt/md0/migration`.
8. **RAID 1**: `mdadm --manage /dev/md0 --add /dev/disk/by-id/ata-ST20000NM007D-3DJ103_WVT1ALRS`,
   a day or two of resync.
