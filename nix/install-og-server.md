# Install og-server

From Debian, where the cluster ran before NixOS.

The install wipes the NVMe. The state of the cluster is copied to the RAID first, then put back in
its subvolumes before the first boot: k3s starts with its datastore, certificates and token, and
Longhorn with its replicas, as if the node had only rebooted.

**1. Back up the Longhorn volumes**, from its UI, to the NFS of the RAID: the way back if the copy
goes wrong.

**2. On Debian, stop the cluster and copy its state.** Images of containerd are left out, pulled
again.

Forgejo stops with the cluster: the repository goes on the RAID first, for the ISO. From a clone
where `nix/` is committed, since a flake in git sees only the tracked files:

```sh
ssh -t -p 2222 kooka@192.168.0.11 'sudo install -d -o kooka /mnt/md0/migration'
rsync -a -e "ssh -p 2222" ./ kooka@192.168.0.11:/mnt/md0/migration/infra-gitops/
```

Then on the server:

```sh
dst=/mnt/md0/migration
sudo systemctl disable --now k3s docker
sudo /usr/local/bin/k3s-killall.sh
sudo mkdir -p "$dst/ssh"
sudo rsync -aHAXS --numeric-ids \
  --exclude k3s/agent/containerd --exclude k3s/data \
  /var/lib/rancher /var/lib/longhorn /var/lib/pelican "$dst/"
sudo rsync -aHAX --numeric-ids /etc/pelican/ "$dst/etc-pelican/"
sudo rsync -aHAX --numeric-ids /etc/rancher/node/ "$dst/etc-rancher-node/"
# Its host key moves with it.
sudo cp -a /etc/ssh/ssh_host_ed25519_key /etc/ssh/ssh_host_ed25519_key.pub "$dst/ssh/"
```

Then, from the desktop, sign that key with the CA (see [SSH host keys](README.md#ssh-host-keys)),
and put the certificate beside it, which step 4 copies with the key:

```sh
ssh -p 2222 kooka@192.168.0.11 cat /etc/ssh/ssh_host_ed25519_key.pub > ssh_host_ed25519_key.pub
ssh-keygen -s ~/.ssh/superkooka-host-ca -h -I og-server -n og-server,192.168.0.11 ssh_host_ed25519_key.pub
scp -P 2222 ssh_host_ed25519_key-cert.pub kooka@192.168.0.11:/tmp/
ssh -t -p 2222 kooka@192.168.0.11 \
  'sudo install -m 644 /tmp/ssh_host_ed25519_key-cert.pub /mnt/md0/migration/ssh/'
```

**3. Firmware settings.** Secure Boot off (it is already in setup mode), TPM on (fTPM on AMD).

**4. From the NixOS ISO.** Keep the LUKS passphrase asked by disko: it opens the disk until step 6.

```sh
# The flake and the state copied at step 2.
sudo mdadm --assemble --scan
sudo mkdir -p /md0 && sudo mount -o ro /dev/md0 /md0
src=/md0/migration
flake=$src/infra-gitops/nix

sudo nix --experimental-features 'nix-command flakes' run --inputs-from "$flake" disko -- \
  --mode destroy,format,mount --flake "$flake#og-server"

sudo rsync -aHAXS --numeric-ids "$src/rancher/" /mnt/var/lib/rancher/
sudo rsync -aHAXS --numeric-ids "$src/longhorn/" /mnt/var/lib/longhorn/
sudo rsync -aHAXS --numeric-ids "$src/pelican/" /mnt/var/lib/pelican/
sudo mkdir -p /mnt/persist/etc/rancher /mnt/persist/etc/ssh /mnt/persist/passwords
sudo rsync -aHAX --numeric-ids "$src/etc-pelican/" /mnt/persist/etc/pelican/
sudo rsync -aHAX --numeric-ids "$src/etc-rancher-node/" /mnt/persist/etc/rancher/node/
sudo cp -a "$src"/ssh/ssh_host_ed25519_key* /mnt/persist/etc/ssh/
# Host key of the SSH of the initrd, its own.
sudo ssh-keygen -t ed25519 -N "" -C og-server-initrd -f /mnt/persist/etc/ssh/initrd_ssh_host_ed25519_key

# /etc/shadow does not survive the reset of /: the password, asked by sudo, is a file of /persist.
nix-shell -p mkpasswd --run 'mkpasswd -m yescrypt' | sudo tee /mnt/persist/passwords/kooka > /dev/null
sudo chmod 600 /mnt/persist/passwords/kooka

sudo nixos-install --flake "$flake#og-server" --no-root-passwd
sudo umount /md0
```

**5. First boot.** Remove the ISO, boot, type the passphrase. lanzaboote generates the Secure Boot
keys in `/var/lib/sbctl` and puts them on the ESP, and enrolls them at the next boot, since the
firmware is in setup mode. Then `sbctl status` tells `Secure Boot: enabled`. Set an administrator
password in the firmware settings: without it, anyone at the machine can turn Secure Boot off.

**6. Enroll the TPM**, only once Secure Boot is on: it binds to the Secure Boot state.

```sh
dev=/dev/disk/by-partlabel/disk-main-luks
# Prints the recovery key: write it down, away from the machine.
sudo systemd-cryptenroll --recovery-key "$dev"
sudo systemd-cryptenroll --tpm2-device=auto \
  --tpm2-pcrs=7+15:sha256=0000000000000000000000000000000000000000000000000000000000000000 "$dev"
```

Reboot: the disk opens alone. Check the recovery key with
`sudo cryptsetup open --test-passphrase "$dev"`, then remove the passphrase:

```sh
sudo systemd-cryptenroll --wipe-slot=password "$dev"
```

**7. Check the cluster.**

```sh
sudo k3s kubectl get nodes
sudo k3s kubectl get pods -A | grep -v -E 'Running|Completed'
sudo k3s kubectl -n longhorn get volumes.longhorn.io
# The GPU, from a pod of the runtime class nvidia.
sudo k3s kubectl -n nvidia logs daemonset/nvidia-gpu-exporter | tail
```

Then remove `/mnt/md0/migration`.

**8. Rebuild the RAID 1.** `md0` runs on one disk; the second, `sdb`, is blank. Adding it copies
the whole array to it, a day or two:

```sh
sudo mdadm --manage /dev/md0 --add /dev/disk/by-id/ata-ST20000NM007D-3DJ103_WVT1ALRS
cat /proc/mdstat
```
