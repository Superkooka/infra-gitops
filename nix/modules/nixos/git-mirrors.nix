# One service and one timer per repository, so that one failing source leaves the others alone and
# shows in `systemctl --failed`.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.gitMirrors;
  inherit (lib) mkOption types;
  directory = "/var/lib/git-mirrors";
in
{
  options.gitMirrors = {
    enable = lib.mkEnableOption "mirrors of git repositories";

    directory = mkOption {
      type = types.str;
      default = directory;
      readOnly = true;
      description = "Directory of the bare repositories, one `<name>.git` each.";
    };

    group = mkOption {
      type = types.str;
      default = "cgit";
      description = "Group that can read the mirrors.";
    };

    schedule = mkOption {
      type = types.str;
      default = "hourly";
      description = "When each mirror is fetched, as a systemd calendar event.";
    };

    web = {
      enable = lib.mkEnableOption "cgit, to browse the mirrors and clone them over HTTP";
      virtualHost = mkOption {
        type = types.str;
        description = "Virtual host of nginx that serves cgit, also its default one.";
      };
      title = mkOption {
        type = types.str;
        default = config.networking.hostName;
        defaultText = lib.literalExpression "config.networking.hostName";
        description = "Title of the index page.";
      };
      description = mkOption {
        type = types.str;
        default = "Read-only mirrors";
        description = "Description of the index page.";
      };
    };

    repos = mkOption {
      default = { };
      description = "Repositories to mirror, by name.";
      type = types.attrsOf (
        types.submodule {
          options = {
            url = mkOption {
              type = types.str;
              example = "https://github.com/nix-community/disko.git";
              description = "Public URL to fetch from.";
            };
            description = mkOption {
              type = types.str;
              default = "";
              description = "Description shown in the web view.";
            };
            section = mkOption {
              type = types.str;
              default = "";
              description = "Section the repository is listed under in the web view.";
            };
            branches = mkOption {
              type = types.listOf types.str;
              default = [ ];
              example = [ "nixos-unstable" ];
              description = ''
                Branches to mirror, all of them when empty. The first one is the default branch of
                the mirror when the one of the source is left out.
              '';
            };
            tags = mkOption {
              type = types.bool;
              default = true;
              description = "Whether to mirror the tags, with the history they point to.";
            };
          };
        }
      );
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        users.users.git-mirror = {
          isSystemUser = true;
          inherit (cfg) group;
          home = directory;
        };
        users.groups.${cfg.group} = { };

        systemd.services = lib.mapAttrs' (
          name: repo:
          let
            refspecs =
              (
                if repo.branches == [ ] then
                  [ "+refs/heads/*:refs/heads/*" ]
                else
                  map (branch: "+refs/heads/${branch}:refs/heads/${branch}") repo.branches
              )
              ++ lib.optional repo.tags "+refs/tags/*:refs/tags/*";
          in
          lib.nameValuePair "git-mirror-${name}" {
            description = "Mirror of ${repo.url}";
            wants = [ "network-online.target" ];
            after = [ "network-online.target" ];
            path = [
              pkgs.git
              pkgs.gawk
            ];
            script = ''
              # For the textfile collector of node_exporter. Also before the fetch: the metrics are
              # gone with /run after a reboot, and a source that no longer answers must show.
              publish() (
                [ -e info/web/last-modified ] || return 0
                umask 022
                metric=git_mirror_last_success_timestamp_seconds
                {
                  echo "# HELP $metric End of the last successful fetch of the mirror."
                  echo "# TYPE $metric gauge"
                  echo "$metric{mirror=\"${name}\"} $(stat -c %Y info/web/last-modified)"
                } > "$RUNTIME_DIRECTORY/${name}.tmp"
                mv "$RUNTIME_DIRECTORY/${name}.tmp" "$RUNTIME_DIRECTORY/${name}.prom"
              )

              repo=${lib.escapeShellArg "${directory}/${name}.git"}
              url=${lib.escapeShellArg repo.url}

              git init --quiet --bare "$repo"
              cd "$repo"
              publish
              git config remote.origin.url "$url"
              # Branches and tags only: not the refs of pull requests that forges add.
              git config --unset-all remote.origin.fetch || true
              ${lib.concatMapStringsSep "\n" (
                refspec: "git config --add remote.origin.fetch ${lib.escapeShellArg refspec}"
              ) refspecs}

              # Without the tags, not even those that point into the fetched history.
              git fetch --quiet --prune ${if repo.tags then "--prune-tags" else "--no-tags"} origin

              head=$(git ls-remote --symref origin HEAD | awk '$1 == "ref:" { print $2; exit }')
              if [ -n "$head" ] && git show-ref --verify --quiet "$head"; then
                git symbolic-ref HEAD "$head"
              ${lib.optionalString (repo.branches != [ ]) ''
                else
                  git symbolic-ref HEAD ${lib.escapeShellArg "refs/heads/${lib.head repo.branches}"}
              ''}
              fi
              # Shown by cgit in the list of repositories.
              mkdir -p info/web
              git for-each-ref --sort=-committerdate --count=1 --format='%(committerdate:iso8601)' \
                refs/heads > info/web/last-modified
              publish
            '';
            serviceConfig = {
              Type = "oneshot";
              User = "git-mirror";
              Group = cfg.group;
              UMask = "0027";
              RuntimeDirectory = "metrics/git-mirrors";
              RuntimeDirectoryPreserve = true;
              StateDirectory = "git-mirrors";
              StateDirectoryMode = "0750";
              ProtectSystem = "strict";
              ProtectHome = true;
              PrivateTmp = true;
              PrivateDevices = true;
              NoNewPrivileges = true;
              ProtectKernelTunables = true;
              ProtectKernelModules = true;
              ProtectControlGroups = true;
              RestrictAddressFamilies = [
                "AF_INET"
                "AF_INET6"
                "AF_UNIX"
              ];
            };
          }
        ) cfg.repos;

        systemd.timers = lib.mapAttrs' (
          name: _:
          lib.nameValuePair "git-mirror-${name}" {
            wantedBy = [ "timers.target" ];
            timerConfig = {
              OnCalendar = cfg.schedule;
              OnBootSec = "2min";
              RandomizedDelaySec = "10min";
              Persistent = true;
            };
          }
        ) cfg.repos;
      }

      (lib.mkIf cfg.web.enable {
        services.cgit.mirrors = {
          enable = true;
          nginx.virtualHost = cfg.web.virtualHost;
          inherit (cfg) group;
          # Every mirror is public, none needs a git-daemon-export-ok file.
          gitHttpBackend.checkExportOkFiles = false;
          repos = builtins.mapAttrs (name: repo: {
            path = "${directory}/${name}.git";
            desc = repo.description;
            inherit (repo) section;
          }) cfg.repos;
          settings = {
            root-title = cfg.web.title;
            root-desc = cfg.web.description;
            clone-url = "http://$HTTP_HOST/$CGIT_REPO_URL";
            enable-index-links = 1;
            enable-commit-graph = 1;
            enable-log-filecount = 1;
            enable-log-linecount = 1;
            snapshots = "tar.gz zip";
            readme = ":README.md";
            about-filter = "${pkgs.cgit}/lib/cgit/filters/about-formatting.sh";
            source-filter = "${pkgs.cgit}/lib/cgit/filters/syntax-highlighting.py";
            cache-size = 1000;
            cache-root = "/var/cache/cgit";
          };
        };
        # Reached by its address as well as by its name.
        services.nginx.virtualHosts.${cfg.web.virtualHost}.default = true;
        systemd.services.fcgiwrap-cgit-mirrors.serviceConfig.CacheDirectory = "cgit";
      })
    ]
  );
}
