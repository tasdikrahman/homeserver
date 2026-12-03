{ pkgs, username, ... }:

{
  systemd.tmpfiles.rules = [
    # Tracks the last commit actually applied via `nixos-rebuild switch`,
    # separate from the git repo's HEAD — see comment in the service script.
    "d /var/lib/nixos-auto-rebuild 0750 root root -"
  ];

  systemd.services.nixos-auto-rebuild = {
    description = "Pull homeserver repo and run nixos-rebuild switch if new commits exist";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      User = "root";
      # A `nixos-rebuild switch` restarts the resolver, so a run that fires
      # mid-switch loses DNS and `git fetch` dies with "Could not resolve
      # host: github.com" (observed 2026-09-28 23:40 during the 26.05
      # upgrade). Retry once a minute rather than parking the unit in
      # `failed` until the next tick — a lingering failed unit is how the
      # real failures here get overlooked.
      Restart = "on-failure";
      RestartSec = "60s";
      # Bound the run for the same reason nixos-upgrade is bounded: a hung
      # switch must not hold the unit active forever, because a timer never
      # re-triggers a unit that is still running.
      TimeoutStartSec = "1h";
    };
    # systemd services don't inherit the NIX_PATH an interactive root shell
    # gets from /etc/set-environment via PAM. Without it, `nixos-rebuild
    # switch` fails with "file 'nixpkgs/nixos' was not found in the Nix
    # search path" — and since the git pull above already fast-forwards
    # before this runs, the failure goes unnoticed: the next run just sees
    # "already up to date" and skips retrying the rebuild forever.
    #
    # HOME is set so `nix-channel` below finds root's ~/.nix-channels;
    # systemd does not set it for a system service.
    environment = {
      HOME = "/root";
      NIX_PATH = "/root/.nix-defexpr/channels:nixpkgs=/nix/var/nix/profiles/per-user/root/channels/nixos:nixos-config=/etc/nixos/configuration.nix:/nix/var/nix/profiles/per-user/root/channels";
    };
    script = ''
      set -euo pipefail
      REPO="/home/${username}/development/src/github.com/${username}/homeserver"
      RUN_AS="/run/current-system/sw/bin/runuser -u ${username} --"
      # Tracks the last commit actually applied via a successful
      # `nixos-rebuild switch`. Deliberately separate from git HEAD: HEAD
      # advances as soon as `git pull` runs, so comparing against HEAD alone
      # means a failed switch (e.g. a NIX_PATH or eval error) gets silently
      # treated as "already up to date" on every later run and never retried.
      STATE_FILE="/var/lib/nixos-auto-rebuild/last-applied-commit"

      $RUN_AS ${pkgs.git}/bin/git -C "$REPO" fetch origin main

      LOCAL=$($RUN_AS ${pkgs.git}/bin/git -C "$REPO" rev-parse HEAD)
      REMOTE=$($RUN_AS ${pkgs.git}/bin/git -C "$REPO" rev-parse origin/main)
      LAST_APPLIED=""
      if [ -f "$STATE_FILE" ]; then
        LAST_APPLIED=$(cat "$STATE_FILE")
      fi

      if [ "$LAST_APPLIED" = "$REMOTE" ]; then
        echo "Already applied ($REMOTE)."
        exit 0
      fi

      echo "Pulling..."
      $RUN_AS ${pkgs.git}/bin/git -C "$REPO" pull --ff-only origin main
      echo "New commits since last applied ($LAST_APPLIED):"
      $RUN_AS ${pkgs.git}/bin/git -C "$REPO" --no-pager log --oneline "$LOCAL..HEAD"

      # Keep root's `nixos` channel on the release the repo names in
      # system.autoUpgrade.channel. That option only feeds the nightly
      # nixos-upgrade (as `-I nixpkgs=<url>`); this service builds against
      # root's channel through NIX_PATH. Before this sync the two drifted: a
      # release bump in git made the nightly run switch to the new release,
      # and the next push switched straight back to the old one. Read from
      # the freshly pulled file rather than baked into this unit, so the
      # commit that bumps the release is also the one that applies it.
      CONF="$REPO/nixos/configuration.nix"
      CHANNEL=$(${pkgs.gnused}/bin/sed -nE 's|^[[:space:]]*channel = "(https://channels\.nixos\.org/[^"]+)";.*$|\1|p' "$CONF")
      if [ -z "$CHANNEL" ] || [ "$(printf '%s\n' "$CHANNEL" | wc -l)" -ne 1 ]; then
        echo "Could not read exactly one system.autoUpgrade.channel URL from $CONF" >&2
        exit 1
      fi
      CURRENT=$(/run/current-system/sw/bin/nix-channel --list | ${pkgs.gawk}/bin/awk '$1 == "nixos" { print $2 }')
      if [ "$CURRENT" != "$CHANNEL" ]; then
        echo "Switching root's nixos channel: ''${CURRENT:-<none>} -> $CHANNEL"
        /run/current-system/sw/bin/nix-channel --add "$CHANNEL" nixos
      fi
      # Update on every run, so a push builds the same channel revision the
      # nightly upgrade does instead of rolling back to whatever revision
      # root's channel last fetched.
      /run/current-system/sw/bin/nix-channel --update nixos

      echo "Running nixos-rebuild switch..."
      /run/current-system/sw/bin/nixos-rebuild switch

      echo "$REMOTE" > "$STATE_FILE"
    '';
  };

  systemd.timers.nixos-auto-rebuild = {
    description = "Check for homeserver repo updates every 5 minutes";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "2min";
      OnUnitActiveSec = "5min";
      Unit = "nixos-auto-rebuild.service";
    };
  };
}
