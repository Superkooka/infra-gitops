# NixOS of the servers

- `og-server`, the single node of the cluster: what `k3s/`, deployed by Flux,
  expects from its host.
- `og-sentinel`, a Raspberry Pi 4 on the local network, independent of the cluster: read-only
  mirrors of the repositories of the forge and of their upstreams, browsable and clonable with cgit
  while og-server is down.

In this directory:

- `system/`: what every server shares: SSH on 2222, firewall and fail2ban, Nix, GitOps by comin
  (`gitops.nix`), its metrics and logs for the monitoring of the cluster (`monitoring.nix`), the
  persistence of the state across the reset of `/`.
- `hardware/`: the machines under the hosts, only what their components need: drivers,
  firmware, kernel, bootloader of the board. `pittsburgh-custom-hardware.nix`, the tower of
  og-server (B550, Ryzen, GTX 1060), and `pi4-hardware.nix`, the Raspberry Pi 4 of og-sentinel. To
  move a host to another machine, such as a Pi 5, replace the import of its hardware file; the
  architecture (`nixpkgs.hostPlatform`) and the network stay in the host.
- `hosts/og-server/`: its disks (`disko.nix`), boot (`boot.nix`), network, and what it runs for the
  cluster: k3s and the host side of Longhorn (`k3s.nix`), the GPU (`nvidia.nix`), the Docker of
  Pelican Wings (`pelican.nix`), the RAID and its NFS exports (`storage.nix`).
- `hosts/og-sentinel/`: its SD card (`sd-card.nix`) and the list of its mirrors (`mirrors.nix`).
- `modules/nixos/root-reset.nix`: the reset of `/` at each boot.
- `modules/nixos/git-mirrors.nix`: mirrors of git repositories fetched on a schedule, with cgit.
- `install-og-server.md`, `install-og-sentinel.md`: the install of each host, by hand, once.

`nix flake check` installs the disk layout of og-server in a virtual machine and boots it
(`hosts/og-server/disko-test.nix`), mirrors a repository then clones it through cgit
(`modules/nixos/git-mirrors-test.nix`), and follows a metric and a log line from a host to the
cluster (`system/monitoring-test.nix`). It also tests the rules of Prometheus and the configuration
of Alloy kept in `k3s/`. The CI (`.forgejo/workflows/nix.yaml`) runs it at each push, with the
format, statix and the build of og-server; the checks that boot a virtual machine are skipped while
its runner has no KVM.

The commands below need Nix with `nix-command` and `flakes` enabled, on any Linux.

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

A switch by hand, on the host, still works, such as to fix a host whose comin is broken; comin
brings the host back to `main` at the next commit. kooka isn't a trusted user of Nix, which would
be root without the password of sudo: the host builds its system itself, rather than taking a
closure built elsewhere.

```sh
ssh -p 2222 kooka@192.168.0.11
sudo nixos-rebuild switch \
  --flake 'git+https://forge.superkooka.com/Superkooka/infra-gitops?ref=main&dir=nix#og-server'
```

While the forge is down, the same from a clone of the GitHub mirror or of og-sentinel
(`git clone http://og-sentinel/infra-gitops`), with `--flake ./infra-gitops/nix#og-server`. A
change not pushed yet is tried on `testing-<hostname>` instead.

k3s is pinned on the minor release of the cluster, in `k3s.nix`: bump it one minor at a time, never
back.

## SSH host keys

Clients trust an SSH CA rather than each host key: each host presents
`/persist/etc/ssh/ssh_host_ed25519_key-cert.pub`, signed by the CA (`system/ssh.nix`). A
reinstall gets a new key and certificate, with no change on the clients. The private key of the CA,
`~/.ssh/superkooka-host-ca`, stays off the servers.

On the clients, in `known_hosts`:

```
@cert-authority [og-server]:2222,[og-sentinel]:2222,[192.168.0.*]:2222 ssh-ed25519 AAAA… superkooka host CA
```

Sign a host key, with the names it is reached by:

```sh
ssh-keygen -s ~/.ssh/superkooka-host-ca -h -I og-sentinel -n og-sentinel ssh_host_ed25519_key.pub
```

## Disks

The NVMe holds an ESP, then a LUKS partition with btrfs: `@root`, reset at each boot from the empty
snapshot `@root-blank`, then one subvolume per state that outlives it: `@nix`, `@home`, `@persist`,
`@log`, and those of the services: `@rancher`, `@longhorn` (without copy-on-write), `@docker`,
`@pelican`. The small state is bind-mounted from `/persist`, listed by each module next to its
service (`environment.persistence`).

The RAID 1 of the two 20 TB disks (`/mnt/md0`) is declared in `storage.nix`, out of disko: no
install formats it.

The disk is unlocked by the TPM alone, without a PIN, since the server has neither screen nor
keyboard: Secure Boot keeps a modified system from getting the key. When the TPM refuses, such as
after a firmware update, the boot waits for the recovery key, typed through the SSH of the initrd:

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

A Raspberry Pi 4 on a 128 GB SD card. `/` is in memory, empty at each boot, the same reset as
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
ssh -p 2222 kooka@og-sentinel
sudo nixos-rebuild switch \
  --flake 'git+https://forge.superkooka.com/Superkooka/infra-gitops?ref=main&dir=nix#og-sentinel'
```
