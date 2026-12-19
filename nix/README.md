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

## SSH host keys

The clients trust an SSH certificate authority, not the key of each host: each host presents its
key in `/persist/etc/ssh/ssh_host_ed25519_key`, with a certificate signed by the CA next to it
(`system/ssh.nix`). A host installed again, or moved to another disk or card, gets a new key and a
new certificate: no client changes. sshd still starts without the certificate, on the key alone,
which clients then do not trust.

The CA is created once, on the desktop; its private key never goes to a server, it is kept in the
password manager (or created on a FIDO2 key, with `-t ed25519-sk`):

```sh
ssh-keygen -t ed25519 -f ~/.ssh/superkooka-host-ca -C "superkooka host CA"
```

The clients, in nix-home, trust its public key for the hosts, on their port 2222 (with a port other
than 22, `known_hosts` matches `[host]:port`):

```nix
programs.ssh.knownHosts.superkooka-hosts = {
  certAuthority = true;
  hostNames = [ "[og-server]:2222" "[og-sentinel]:2222" "[192.168.0.*]:2222" ];
  publicKey = "ssh-ed25519 AAAA… superkooka host CA";
};
```

To sign the public key of a host, with the names and the address it is reached by, from the desktop:

```sh
ssh-keygen -s ~/.ssh/superkooka-host-ca -h -I og-sentinel -n og-sentinel,192.168.0.12 \
  ssh_host_ed25519_key.pub   # writes ssh_host_ed25519_key-cert.pub beside it
```

A certificate has no expiry; to distrust a leaked key, add a `@revoked * <public key>` line to the
`known_hosts` of the clients.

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
# Its host key moves with it.
sudo cp -a /etc/ssh/ssh_host_ed25519_key /etc/ssh/ssh_host_ed25519_key.pub "$dst/ssh/"
```

Then, from the desktop, sign that key with the CA (see [SSH host keys](#ssh-host-keys)), and put
the certificate beside it, which step 4 copies with the key:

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
and `/persist`, where the mirrors are (`/var/lib/git-mirrors`). The builds of Nix are in memory
too (`/nix/var/nix/builds`, a tmpfs of 4 GB of the 8): the card writes only what lands in the
store. No Secure Boot nor TPM on a Pi: nothing is encrypted, and nothing secret is stored.

The mirrors are fetched hourly, one systemd service each (`systemctl list-timers 'git-mirror-*'`).
To mirror another repository, add it to `hosts/og-sentinel/mirrors.nix`. From the local network:

```sh
xdg-open http://og-sentinel/
git clone http://og-sentinel/infra-gitops
```

### Install it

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
configuration of `hardware/pi4-hardware.nix`: at the first boot the ROM runs `recovery.bin` from the
firmware partition, which flashes `pieeprom.upd`, renames itself to `RECOVERY.000` and boots. Nothing
rewrites that partition afterwards, so it happens once, at each install.

**2. Write the card**, named by its id, never `/dev/sdX`, which can be another disk:

```sh
ls -l /dev/disk/by-id/ | grep -i usb
card=/dev/disk/by-id/usb-…   # the card reader
zstd -d --stdout result/sd-image/*.img.zst | sudo dd of="$card" bs=4M conv=fsync status=progress
```

**3. Before the first boot, on the card**, in its second partition (`NIXOS_SD`): the password asked
by sudo, and the host key of SSH with its certificate (see [SSH host keys](#ssh-host-keys)), so that
the first connection is trusted.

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

### Apply a change

As og-server, by comin, from `main` (see [Apply a change](#apply-a-change)): the Pi builds its own
system, from the binary cache for the most part. By hand:

```sh
NIX_SSHOPTS="-p 2222" nixos-rebuild switch --flake ./nix#og-sentinel \
  --target-host kooka@og-sentinel --build-host kooka@og-sentinel --sudo --ask-sudo-password
```
