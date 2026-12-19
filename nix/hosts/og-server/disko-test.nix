# Installs disko.nix in a virtual machine, then boots it with the reset of / and the persistence of
# the host: what is written outside of the persisted paths and subvolumes is gone at the next boot,
# and kept in old_roots until it is too old.
{ inputs, pkgs }:
let
  inherit (pkgs) lib;
  key = "secretsecret";
in
inputs.disko.lib.testLib.makeDiskoTest {
  inherit pkgs;
  name = "og-server-disks";
  # The test formats with the key it writes in /tmp/secret.key, in place of asking it.
  disko-config = lib.recursiveUpdate (import ./disko.nix) {
    disko.devices.disk.main.content.partitions.luks.content.passwordFile = "/tmp/secret.key";
  };
  extraSystemConfig = {
    imports = [
      inputs.impermanence.nixosModules.impermanence
      ../../modules/nixos/root-reset.nix
      ../../system/persistence.nix
    ];

    rootReset = {
      enable = true;
      device = "/dev/mapper/cryptroot";
    };

    # lsattr, to check the replicas of Longhorn are made without copy-on-write.
    environment.systemPackages = [ pkgs.e2fsprogs ];

    # Unlocks the disk at boot with the key in the initrd, in place of asking it.
    boot.initrd.secrets."/etc/secret.key" = pkgs.writeText "secret.key" key;
    boot.initrd.luks.devices.cryptroot.keyFile = "/etc/secret.key";
  };
  extraTestScript = ''
    def reboot():
        machine.shutdown()
        machine.start()
        machine.wait_for_unit("multi-user.target")

    def top(command):
        return machine.succeed(
            "mkdir -p /top && mount -o subvolid=5 /dev/mapper/cryptroot /top && "
            + command
            + "; status=$?; umount /top; exit $status"
        )

    kept = [
        "/persist/kept",
        "/home/kept",
        "/var/log/kept",
        "/var/lib/systemd/kept",
        "/var/lib/rancher/kept",
        "/var/lib/longhorn/kept",
        "/var/lib/docker/kept",
        "/var/lib/pelican/kept",
    ]

    machine.wait_for_unit("multi-user.target")
    machine.succeed("cryptsetup isLuks /dev/vda2")
    machine.succeed("lsattr -d /var/lib/longhorn | grep -q C")
    machine_id = machine.succeed("cat /etc/machine-id")
    for path in ["/etc/forgotten"] + kept:
        machine.succeed(f"touch {path}")

    reboot()

    machine.fail("test -e /etc/forgotten")
    for path in kept:
        machine.succeed(f"test -e {path}")
    assert machine.succeed("cat /etc/machine-id") == machine_id, "the machine id changed"
    # Without copy-on-write, as the subvolume they are created in.
    machine.succeed("lsattr /var/lib/longhorn/kept | grep -q C")
    # The roots of the install and of the first boot.
    roots = top("ls /top/old_roots").split()
    assert len(roots) == 2, f"old roots: {roots}"
    top(f"test -e /top/old_roots/{roots[1]}/etc/forgotten")

    # Too old, the root of the install goes at the next boot.
    top(f"touch -d '31 days ago' /top/old_roots/{roots[0]}")
    reboot()
    remaining = top("ls /top/old_roots").split()
    assert roots[0] not in remaining and roots[1] in remaining, f"old roots: {remaining}"
  '';
}
