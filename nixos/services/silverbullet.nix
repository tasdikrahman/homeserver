{ config, pkgs, tailscaleHost, ... }:

# SilverBullet setup instructions:
#
# There are no secret files. SilverBullet (2.x and 3.x) runs in multi-space mode, where
# accounts and spaces are created in its own Dashboard rather than through
# environment variables, and everything it stores (notes, users.json,
# authentication.json) lives in /var/lib/silverbullet.
#
# 1. After the first deploy, open https://<tailscaleHost>:3002 straight away
#    and create the administrator account. Until that is done the setup page
#    is open to every device on the tailnet.
#
# 2. Keep that local administrator even after SSO is added — it is the
#    recovery login if the identity provider is unreachable.
#
# SSO (Kanidm) is configured in the Dashboard under Settings -> Authentication
# (called Admin before 3.0),
# not here. The callback path is /.auth/central/oidc/callback, the client
# must use Authorization Code with PKCE, and the provider has to supply a
# verified email — Kanidm accounts on this host have no mail attribute by
# default, so that needs setting first.
#
# Since 3.0, full-text search is built in and indexed on the server
# (Space: Search, Ctrl-Shift-f); semantic search is opt-in under Dashboard
# Settings -> Search and downloads a local model, so mind the memory on this
# box before enabling it. The Silversearch library used under 2.x (indexed in
# each browser, Ctrl-s) still works if it is installed in a space.
#
# 3.0 upgrade notes (2.12.1 -> 3.0.1, 2026-12): space-lua and space-style
# blocks only run from pages under Library/, the CONFIG page is moved to
# Library/Config automatically, the default theme and CSS rules changed (the
# old look is the Classic theme library), and the image no longer runs
# CONTAINER_BOOT.md at startup. The server checks once a day for new releases
# and shows them to admins in the Dashboard; set SB_UPDATE_CHECK=0 to stop it.

{
  virtualisation.oci-containers.containers.silverbullet = {
    # The -slim image leaves out Chromium. The full image bundles it for the
    # experimental Runtime API (driving a headless client over HTTP / the `sb`
    # CLI), which is not used here and is not worth the memory on an 8 GB box.
    # Drop the suffix if that API is ever wanted.
    image = "ghcr.io/silverbulletmd/silverbullet:3.0.1-slim";
    extraOptions = [ "--network=host" ];
    volumes = [
      # The server runs as whoever owns this directory (see tmpfiles below).
      "/var/lib/silverbullet:/data"
      # Podman strips the host nameserver (100.100.100.100, Tailscale MagicDNS)
      # from the container's /etc/resolv.conf. Same fix as the other services;
      # needed here so the server can reach Kanidm's .ts.net name for SSO.
      "/etc/resolv.conf:/etc/resolv.conf:ro"
    ];
    environment = {
      # Listens on 13002 internally, exposed by Caddy as 3002. The upstream
      # default of 3000 is Grafana's port. The image defaults to binding
      # 0.0.0.0, which with host networking would also expose the plain-HTTP
      # port to the whole tailnet — loopback only, Caddy is the way in.
      SB_HOSTNAME = "127.0.0.1";
      SB_PORT     = "13002";
    };
    autoStart = true;
  };

  systemd.tmpfiles.rules = [
    # Notes are plain Markdown files. Owned by uid/gid 1000 so they stay
    # readable and editable from the normal login account on the host.
    "d /var/lib/silverbullet 0750 1000 1000 -"
  ];

  networking.firewall.allowedTCPPorts = [ 3002 ];
}
