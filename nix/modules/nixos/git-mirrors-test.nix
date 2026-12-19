# Mirrors a repository of the machine itself, then browses and clones it through cgit: branches,
# tags and default branch follow the source, deleted ones included, and the mirrors stay unreadable
# to other users. A second mirror of the same source keeps one branch and no tag.
{ pkgs, ... }:
{
  name = "git-mirrors";

  nodes.machine = {
    imports = [ ./git-mirrors.nix ];
    gitMirrors = {
      enable = true;
      web = {
        enable = true;
        virtualHost = "localhost";
      };
      repos.example = {
        url = "file:///srv/upstream.git";
        description = "An example";
        section = "Tests";
      };
      repos.partial = {
        url = "file:///srv/upstream.git";
        branches = [ "extra" ];
        tags = false;
      };
    };
    environment.systemPackages = [ pkgs.git ];
  };

  testScript = ''
    mirror = "/var/lib/git-mirrors/example.git"
    # As root, on repositories of another user.
    machine.succeed("git config --global safe.directory '*'")

    def fetch():
        machine.succeed("systemctl start git-mirror-example.service")

    machine.wait_for_unit("multi-user.target")
    machine.succeed(
        "git init -q -b trunk /srv/work"
        " && git -C /srv/work -c user.name=t -c user.email=t@t commit -q --allow-empty -m first"
        " && git -C /srv/work tag v1"
        " && git -C /srv/work branch extra"
        " && git clone -q --bare /srv/work /srv/upstream.git"
        # Owned by the user who fetches, as a remote forge would not care about.
        " && chown -R git-mirror /srv/upstream.git"
    )

    fetch()
    machine.succeed(f"git -C {mirror} rev-parse v1 extra")
    assert machine.succeed(f"git -C {mirror} symbolic-ref HEAD").strip() == "refs/heads/trunk"
    machine.succeed(f"test -s {mirror}/info/web/last-modified")
    # Readable by cgit, not by the others.
    machine.succeed(f"test $(stat -c %a {mirror}) = 750")
    machine.fail(f"sudo -u nobody ls {mirror}")

    # One branch, no tag, and its branch as default: the one of the source is left out.
    partial = "/var/lib/git-mirrors/partial.git"
    machine.succeed("systemctl start git-mirror-partial.service")
    machine.succeed(f"git -C {partial} rev-parse --verify -q refs/heads/extra")
    machine.fail(f"git -C {partial} rev-parse --verify -q refs/heads/trunk")
    machine.fail(f"git -C {partial} rev-parse --verify -q refs/tags/v1")
    assert machine.succeed(f"git -C {partial} symbolic-ref HEAD").strip() == "refs/heads/extra"

    # Deleted at the source, deleted in the mirror; the default branch follows.
    machine.succeed("git -C /srv/upstream.git branch -D extra")
    machine.succeed("git -C /srv/upstream.git branch main trunk && git -C /srv/upstream.git symbolic-ref HEAD refs/heads/main")
    fetch()
    machine.fail(f"git -C {mirror} rev-parse --verify -q refs/heads/extra")
    assert machine.succeed(f"git -C {mirror} symbolic-ref HEAD").strip() == "refs/heads/main"

    machine.wait_for_unit("nginx.service")
    index = machine.succeed("curl -sf http://localhost/")
    assert "example" in index and "An example" in index and "Tests" in index, index
    machine.succeed("curl -sf http://localhost/example/log/")
    machine.succeed("git clone -q http://localhost/example /tmp/clone")
    machine.succeed("git -C /tmp/clone log --oneline | grep -q first")
  '';
}
