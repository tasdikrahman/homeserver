{ config, pkgs, tailscaleHost, ... }:

let
  landingPage = pkgs.writeTextDir "index.html" ''
    <!DOCTYPE html>
    <html lang="en">
    <head>
      <meta charset="UTF-8">
      <meta name="viewport" content="width=device-width, initial-scale=1.0">
      <title>homeserver</title>
      <style>
        * { box-sizing: border-box; margin: 0; padding: 0; }
        body {
          font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
          background: #0f1117;
          color: #e2e8f0;
          min-height: 100vh;
          display: flex;
          flex-direction: column;
          align-items: center;
          justify-content: center;
          padding: 2rem;
        }
        h1 { font-size: 1.5rem; font-weight: 600; margin-bottom: 2rem; color: #94a3b8; }
        .grid {
          display: grid;
          grid-template-columns: repeat(auto-fit, minmax(180px, 1fr));
          gap: 1rem;
          width: 100%;
          max-width: 700px;
        }
        a {
          display: flex;
          flex-direction: column;
          align-items: center;
          justify-content: center;
          padding: 1.5rem 1rem;
          background: #1e2330;
          border: 1px solid #2d3748;
          border-radius: 12px;
          text-decoration: none;
          color: #e2e8f0;
          transition: background 0.15s, border-color 0.15s;
        }
        a:hover { background: #2d3748; border-color: #4a5568; }
        .icon { font-size: 2rem; margin-bottom: 0.5rem; }
        .name { font-size: 0.95rem; font-weight: 500; }
        .desc { font-size: 0.75rem; color: #64748b; margin-top: 0.25rem; }
      </style>
    </head>
    <body>
      <h1>homeserver</h1>
      <div class="grid">
        <a href="https://${tailscaleHost}:5006">
          <span class="icon">💰</span>
          <span class="name">Actual Budget</span>
          <span class="desc">Finance</span>
        </a>
        <a href="https://${tailscaleHost}:8080">
          <span class="icon">📰</span>
          <span class="name">Miniflux</span>
          <span class="desc">RSS Reader</span>
        </a>
        <a href="https://${tailscaleHost}:8000">
          <span class="icon">📄</span>
          <span class="name">Paperless</span>
          <span class="desc">Documents</span>
        </a>
        <a href="https://${tailscaleHost}:8090">
          <span class="icon">🗂️</span>
          <span class="name">Dropbox Files</span>
          <span class="desc">Folder view</span>
        </a>
        <a href="https://${tailscaleHost}:3002">
          <span class="icon">📝</span>
          <span class="name">SilverBullet</span>
          <span class="desc">Notes</span>
        </a>
        <a href="https://${tailscaleHost}:8123">
          <span class="icon">🏠</span>
          <span class="name">Home Assistant</span>
          <span class="desc">Home automation</span>
        </a>
        <a href="https://${tailscaleHost}:3000">
          <span class="icon">📊</span>
          <span class="name">Grafana</span>
          <span class="desc">Dashboards</span>
        </a>
        <a href="https://${tailscaleHost}:9090">
          <span class="icon">🔥</span>
          <span class="name">Prometheus</span>
          <span class="desc">Metrics</span>
        </a>
        <a href="https://${tailscaleHost}:9093">
          <span class="icon">🔔</span>
          <span class="name">Alertmanager</span>
          <span class="desc">Alerts</span>
        </a>
        <a href="https://${tailscaleHost}:8443">
          <span class="icon">🔐</span>
          <span class="name">Kanidm</span>
          <span class="desc">Identity</span>
        </a>
      </div>
    </body>
    </html>
  '';
in

{
  systemd.tmpfiles.rules = [
    # TLS certs written by tailscale-cert.service, read by caddy and kanidm groups.
    "d /var/lib/caddy/tls 0750 root caddy -"
  ];

  # Provisions a Tailscale-signed TLS cert before Caddy and Kanidm start.
  # Actual Budget requires HTTPS (SharedArrayBuffer won't work over plain HTTP).
  # Kanidm also requires TLS — it reads the same certs via the caddy group.
  systemd.services.tailscale-cert = {
    after = [ "tailscaled.service" "network-online.target" ];
    wants = [ "network-online.target" ];
    before = [ "caddy.service" "kanidm.service" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      # Backstop: this script calls out to systemctl, so it must never be able
      # to block the boot/switch transaction indefinitely. On 2026-09-26 it hung
      # for 2 days holding `nixos-upgrade.service` open (see the --no-block note
      # in the script below); a timeout turns that class of failure into a
      # single failed run that the timer retries, instead of a wedged system.
      TimeoutStartSec = "5min";
      # No RemainAfterExit: this unit is retriggered periodically by
      # tailscale-cert.timer. RemainAfterExit=true previously left it stuck
      # "active (exited)" forever after its first run, and systemd treats a
      # timer's "start" on an already-active unit as a no-op — so renewals
      # silently stopped after the very first run (cert expired 2026-07-21;
      # unit state was frozen since 2026-06-06 despite the timer firing on
      # schedule). Before=caddy/kanidm ordering doesn't need this: Type=oneshot
      # already blocks them until this completes within the same transaction.
    };
    script = ''
      OLD_HASH=""
      if [ -f /var/lib/caddy/tls/cert.pem ]; then
        OLD_HASH=$(${pkgs.coreutils}/bin/sha256sum /var/lib/caddy/tls/cert.pem | cut -d' ' -f1)
      fi

      ${pkgs.tailscale}/bin/tailscale cert \
        --cert-file /var/lib/caddy/tls/cert.pem \
        --key-file /var/lib/caddy/tls/key.pem \
        ${tailscaleHost}
      chown root:caddy /var/lib/caddy/tls/cert.pem /var/lib/caddy/tls/key.pem
      chmod 640 /var/lib/caddy/tls/cert.pem /var/lib/caddy/tls/key.pem

      NEW_HASH=$(${pkgs.coreutils}/bin/sha256sum /var/lib/caddy/tls/cert.pem | cut -d' ' -f1)

      # Caddy and Kanidm don't reliably pick up a renewed cert on their own
      # (confirmed 2026-07-25 — Caddy needed a manual reload; Kanidm loads
      # tls_chain/tls_key once at startup and never re-reads them). Only
      # reload/restart when the cert content actually changed, and only if
      # the service is already running — at boot this unit runs before
      # caddy/kanidm even start (see Before= above), so there's nothing to
      # reload yet; they'll pick up the fresh cert on their own normal start.
      # --no-block is essential, not an optimisation. This unit is pulled into
      # the same systemd transaction as `nixos-rebuild switch` (via
      # sysinit-reactivation.target), and a *blocking* `systemctl reload` waits
      # for a job that cannot be scheduled until that transaction completes —
      # which cannot happen until this script exits. That is a deadlock, and it
      # happened on 2026-09-26: `nixos-upgrade.service` sat in state `running`
      # for 2 days with `caddy.service/reload` and `multi-user.target/start`
      # queued behind it, blocking every channel update until killed by hand.
      # Enqueue the jobs and let systemd run them once the transaction drains.
      if [ "$OLD_HASH" != "$NEW_HASH" ]; then
        echo "Cert changed, reloading dependent services..."
        if /run/current-system/sw/bin/systemctl is-active --quiet caddy.service; then
          /run/current-system/sw/bin/systemctl reload --no-block caddy.service
        fi
        if /run/current-system/sw/bin/systemctl is-active --quiet kanidm.service; then
          /run/current-system/sw/bin/systemctl restart --no-block kanidm.service
        fi
      else
        echo "Cert unchanged, no reload needed."
      fi
    '';
  };

  # Tailscale certs expire after 90 days; renew weekly to stay well ahead.
  systemd.timers.tailscale-cert = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "weekly";
      # Monotonic fallback: on 2026-07-21 the OnCalendar trigger silently
      # stopped re-arming (list-timers showed NEXT/LEFT as "-") after
      # auto-rebuild.service's frequent `nixos-rebuild switch` daemon-reloads,
      # so the weekly renewal never fired again and the shared cert expired.
      # OnUnitActiveSec re-arms relative to this unit's own last activation,
      # so it keeps firing even if the calendar trigger gets stuck.
      OnUnitActiveSec = "1d";
      OnBootSec = "5min";
      # Catch up missed runs if the machine was offline at the scheduled time.
      Persistent = true;
    };
  };

  # Caddy is the TLS terminator for application services on this machine.
  # Each service gets its own external HTTPS port matching its well-known port number.
  # The container binds to an internal port (1XXXX) so Caddy can own the external port (XXXX).
  # To add a new service: bind it internally to 1XXXX, add a virtualHost on XXXX here,
  # and add XXXX to allowedTCPPorts in the relevant service file.
  services.caddy = {
    enable = true;
    virtualHosts."${tailscaleHost}" = {
      extraConfig = ''
        tls /var/lib/caddy/tls/cert.pem /var/lib/caddy/tls/key.pem
        root * ${landingPage}
        file_server
      '';
    };
    virtualHosts."${tailscaleHost}:5006" = {
      extraConfig = ''
        tls /var/lib/caddy/tls/cert.pem /var/lib/caddy/tls/key.pem
        reverse_proxy 127.0.0.1:15006
      '';
    };
    virtualHosts."${tailscaleHost}:9090" = {
      extraConfig = ''
        tls /var/lib/caddy/tls/cert.pem /var/lib/caddy/tls/key.pem
        reverse_proxy localhost:19090
      '';
    };
    virtualHosts."${tailscaleHost}:9093" = {
      extraConfig = ''
        tls /var/lib/caddy/tls/cert.pem /var/lib/caddy/tls/key.pem
        reverse_proxy localhost:19093
      '';
    };
    virtualHosts."${tailscaleHost}:3000" = {
      extraConfig = ''
        tls /var/lib/caddy/tls/cert.pem /var/lib/caddy/tls/key.pem
        reverse_proxy localhost:13000
      '';
    };
    virtualHosts."${tailscaleHost}:8080" = {
      extraConfig = ''
        tls /var/lib/caddy/tls/cert.pem /var/lib/caddy/tls/key.pem
        reverse_proxy localhost:18080
      '';
    };
    virtualHosts."${tailscaleHost}:8000" = {
      extraConfig = ''
        tls /var/lib/caddy/tls/cert.pem /var/lib/caddy/tls/key.pem
        reverse_proxy localhost:18000
      '';
    };
    virtualHosts."${tailscaleHost}:3002" = {
      extraConfig = ''
        tls /var/lib/caddy/tls/cert.pem /var/lib/caddy/tls/key.pem
        reverse_proxy localhost:13002
      '';
    };
    virtualHosts."${tailscaleHost}:8123" = {
      extraConfig = ''
        tls /var/lib/caddy/tls/cert.pem /var/lib/caddy/tls/key.pem
        reverse_proxy 127.0.0.1:18123
      '';
    };
    # Read-only folder view of the laptop's Dropbox, mirrored by Syncthing,
    # served by Caddy itself. file_server never writes, and sends no
    # Content-Disposition header, so PDFs open inline in the browser. Login is
    # Kanidm via oauth2-proxy; it and the read ACL are in dropbox-mirror.nix.
    virtualHosts."${tailscaleHost}:8090" = {
      extraConfig = ''
        tls /var/lib/caddy/tls/cert.pem /var/lib/caddy/tls/key.pem

        # oauth2-proxy's own endpoints: start, callback, sign_out, ping.
        handle /oauth2/* {
          reverse_proxy 127.0.0.1:14180
        }

        handle {
          forward_auth 127.0.0.1:14180 {
            uri /oauth2/auth
            @unauthenticated status 401
            handle_response @unauthenticated {
              redir * /oauth2/start?rd={http.request.uri.path}
            }
          }
          root * /var/lib/dropbox-mirror
          file_server browse {
            # Syncthing's marker, ignore file and 30-day version store.
            # Hidden paths also 404 when requested directly.
            hide .st*
          }
        }
      '';
    };
  };
}
