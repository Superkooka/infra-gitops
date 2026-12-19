# NixOS of the servers

- `og-server`, the single node of the cluster: what `k3s/`, deployed by Flux,
  expects from its host.
- `og-sentinel`, a Raspberry Pi 4 on the local network, independent of the cluster: read-only
  mirrors of the repositories of the forge and of their upstreams, browsable and clonable with cgit
  while og-server is down.

In this directory:

- `system/`: what every server shares: SSH on 2222, firewall and fail2ban, Nix, GitOps by comin
  (`gitops.nix`), the persistence of
  the state across the reset of `/`.
- `hardware/`: the machines under the hosts, only what their components need: drivers,
  firmware, kernel, bootloader of the board. `pittsburgh-custom-hardware.nix`, the tower of
  og-server (B550, Ryzen, GTX 1060), and `pi4-hardware.nix`, the Raspberry Pi 4 of og-sentinel. To
  move a host to another machine, such as a Pi 5, replace the import of its hardware file; the
  architecture (`nixpkgs.hostPlatform`) and the network stay in the host.
- `hosts/og-server/`: its disks (`disko.nix`), boot (`boot.nix`), network, and what it runs for the
  cluster: k3s and the host side of Longhorn (`k3s.nix`), the GPU (`nvidia.nix`), the Docker of
  Pelican Wings (`pelican.nix`), the RAID and its NFS exports (`storage.nix`).
- `hosts/og-sentinel/`: its SD card (`sd-card.nix`) and the list of its mirrors (`mirrors.nix`).
- `modules/nixos/root-reset.nix`: the reset of `/` at each boot, the same as in nix-home.
- `modules/nixos/git-mirrors.nix`: mirrors of git repositories fetched on a schedule, with cgit.

`nix flake check` installs the disk layout of og-server in a virtual machine and boots it
(`hosts/og-server/disko-test.nix`), and mirrors a repository then clones it through cgit
(`modules/nixos/git-mirrors-test.nix`).

## Apply a change

Once installed, each host applies `main` itself: comin (`system/gitops.nix`) polls the repository
every minute, then evaluates, builds and switches to `nixosConfigurations.<hostname>`. A push or a
merge on `main` is the deployment. Only a commit signed by the key of the user or by the forge
(merges of pull requests) is deployed; the public keys are in `users/kooka/git-signing-key.asc`
and `system/forgejo-signing-key.asc`.

The remotes are tried in order: the forge, its mirror on GitHub, and for og-server the mirror of
og-sentinel, so that a change that breaks the forge, which runs on og-server, can still be fixed by
a push to GitHub, or to the forge once it is back, or from og-sentinel while the Internet is down.

To try a change on one host before merging it, push it on `testing-<hostname>`, on top of `main`:
it is activated with `test`, without a boot entry, so a reboot goes back to `main`. Delete the
branch once merged.

On the host:

```sh
comin status          # the commit deployed, the one being built, and if a reboot is needed
journalctl -fu comin  # evaluation, build and switch
```

comin never reboots: a new kernel or initrd waits for a reboot by hand.

A switch by hand, from a machine with Nix, still works, such as to fix a host whose comin is broken;
comin brings the host back to `main` at the next commit:

```sh
NIX_SSHOPTS="-p 2222" nixos-rebuild switch --flake ./nix#og-server \
  --target-host kooka@192.168.0.11 --sudo --ask-sudo-password
```

k3s is pinned on the minor release of the cluster, in `k3s.nix`: bump it one minor at a time, never
back.

## Disks

The NVMe holds an ESP, then a LUKS partition with btrfs: `@root`, reset at each boot from the empty
snapshot `@root-blank`, then one subvolume per state that outlives it: `@nix`, `@home`, `@persist`,
`@log`, and those of the services: `@rancher`, `@longhorn` (without copy-on-write), `@docker`,
`@pelican`. The small state is bind-mounted from `/persist`, listed by each module next to its
service (`environment.persistence`).

The RAID 1 of the two 20 TB disks (`/mnt/md0`) is declared in `storage.nix`, out of disko: no
install formats it.

The disk is unlocked as in nix-home, but by the TPM alone, without a PIN, since the server has
neither screen nor keyboard: Secure Boot keeps a modified system from getting the key. When the TPM
refuses, such as after a firmware update, the boot waits for the recovery key, typed through the
SSH of the initrd:

```sh
ssh -p 2223 root@192.168.0.11 systemd-tty-ask-password-agent
```

## Migrate from Debian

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
# Clients keep trusting the server: its host key moves with it.
sudo cp -a /etc/ssh/ssh_host_ed25519_key /etc/ssh/ssh_host_ed25519_key.pub "$dst/ssh/"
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

### After a firmware update

It can reset the Secure Boot keys of the firmware. The TPM then refuses, and the boot waits for the
recovery key, through the SSH of the initrd. If `sbctl status` no longer tells Secure Boot enabled,
reset the keys in the firmware (setup mode) and reboot: lanzaboote enrolls them again. Then replace
the slot of the TPM:

```sh
dev=/dev/disk/by-partlabel/disk-main-luks
sudo systemd-cryptenroll --wipe-slot=tpm2 --tpm2-device=auto \
  --tpm2-pcrs=7+15:sha256=0000000000000000000000000000000000000000000000000000000000000000 "$dev"
```

### Reset of /

`rootReset`, in `boot.nix`, replaces `@root` by a snapshot of `@root-blank` at each boot. To find
what a service writes on `@root` alone, to persist:

```sh
sudo find / -xdev -type f -newermt '-1 day' -not -path '/proc/*'
```

The previous roots stay 30 days in `old_roots`, to recover a forgotten file:

```sh
sudo mount -o subvolid=5 /dev/mapper/cryptroot /mnt
ls /mnt/old_roots
```

## og-sentinel

A Raspberry Pi 4 on a 64 GB SD card. `/` is in memory, empty at each boot, the same reset as
og-server without the writes of a snapshot on the card. The card holds `/boot`, `/nix`, `/var/log`
and `/persist`, where the mirrors are (`/var/lib/git-mirrors`). No Secure Boot nor TPM on a Pi:
nothing is encrypted, and nothing secret is stored.

The mirrors are fetched hourly, one systemd service each (`systemctl list-timers 'git-mirror-*'`).
To mirror another repository, add it to `hosts/og-sentinel/mirrors.nix`. From the local network:

```sh
xdg-open http://og-sentinel/
git clone http://og-sentinel/infra-gitops
```

### Build its image

The machine that builds needs to run aarch64 binaries: in nix-home, on NixOS,
`boot.binfmt.emulatedSystems = [ "aarch64-linux" ];`. Most of the system comes from the binary
cache of NixOS.

```sh
nix build ./nix#og-sentinel-sd-image
zstd -d --stdout result/sd-image/*.img.zst | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress
```

Before the first boot, on the card, in its second partition (`NIXOS_SD`):

```sh
sudo mount /dev/sdX2 /mnt
# The password asked by sudo.
sudo mkdir -p /mnt/persist/passwords
nix-shell -p mkpasswd --run 'mkpasswd -m yescrypt' | sudo tee /mnt/persist/passwords/kooka > /dev/null
sudo chmod 600 /mnt/persist/passwords/kooka
sudo umount /mnt
```

The first boot grows the partition to the whole card and generates the host key of SSH in
`/persist`. Give it a fixed address in the DHCP of the router.

### Apply a change

As og-server, by comin, from `main` (see [Apply a change](#apply-a-change)): the Pi builds its own
system, from the binary cache for the most part. By hand:

```sh
NIX_SSHOPTS="-p 2222" nixos-rebuild switch --flake ./nix#og-sentinel \
  --target-host kooka@og-sentinel --build-host kooka@og-sentinel --sudo --ask-sudo-password
```
