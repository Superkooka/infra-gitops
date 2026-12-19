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
- `install-og-server.md`, `install-og-sentinel.md`: the install of each host, by hand, once.

`nix flake check` installs the disk layout of og-server in a virtual machine and boots it
(`hosts/og-server/disko-test.nix`), and mirrors a repository then clones it through cgit
(`modules/nixos/git-mirrors-test.nix`).

## Install

Each host is installed once, by hand, then applies `main` itself:

- og-server, from Debian, keeping the state of the cluster:
  [install-og-server.md](install-og-server.md).
- og-sentinel, from an image written on its SD card:
  [install-og-sentinel.md](install-og-sentinel.md).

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

### Apply a change

As og-server, by comin, from `main` (see [Apply a change](#apply-a-change)): the Pi builds its own
system, from the binary cache for the most part. By hand:

```sh
NIX_SSHOPTS="-p 2222" nixos-rebuild switch --flake ./nix#og-sentinel \
  --target-host kooka@og-sentinel --build-host kooka@og-sentinel --sudo --ask-sudo-password
```
