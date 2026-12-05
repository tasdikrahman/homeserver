{ config, pkgs, tailscaleHost, ... }:

# Home Assistant setup instructions:
#
# There are no secret files. Home Assistant keeps its own users (it has no
# OIDC support, so it does not use Kanidm), and since 2026.8 its HTTP server
# settings (port, listen address, reverse-proxy trust) are set in the UI and
# stored in /var/lib/home-assistant/.storage/http, not in configuration.yaml.
# That means a fresh install cannot be told about Caddy declaratively, and
# Caddy gets HTTP 400 ("received X-Forwarded-For header from an untrusted
# proxy") until step 2 is done.
#
# 1. After the first deploy, Home Assistant listens on 0.0.0.0:18123 (plain
#    HTTP; SETUP_PORT below). tailscale0 is a trusted interface, so until
#    step 2 the onboarding page is open to every device on the tailnet: do
#    this straight away. Tunnel to it from the laptop and create the owner
#    account:
#
#      ssh -L 18123:127.0.0.1:18123 <user>@<tailscaleHost>
#      # then open http://localhost:18123
#
# 2. In the same tunnelled session: Settings -> System -> Network -> HTTP
#    server (turn on Advanced mode in the user profile if it is hidden):
#      - Listen addresses:        127.0.0.1
#      - Server port:             18123
#      - Trust X-Forwarded-For:   on
#      - Trusted proxies:         127.0.0.1, ::1
#    Saving restarts Home Assistant; confirm the new settings within 5 minutes
#    or it reverts. From then on it is reachable only through Caddy at
#    https://<tailscaleHost>:8123, and the tunnel no longer works.
#    Also set Settings -> System -> Network -> Home Assistant URL (local and
#    internet) to https://<tailscaleHost>:8123 so the companion app and links
#    use the tailnet name.
#
# 3. Matter: Settings -> Devices & services -> Add integration -> Matter,
#    and give it the server URL ws://127.0.0.1:15580/ws (not the default 5580;
#    see matter-server below). Devices are commissioned from the Home
#    Assistant companion app on a phone that is on the home Wi-Fi *and* on
#    Tailscale (the app reaches Home Assistant over the tailnet, the phone
#    reaches the device over Wi-Fi/Bluetooth). A light already paired to
#    another ecosystem (Google Home, Apple Home, Alexa) is added by generating
#    a pairing code there ("share with another app" / multi-admin) and using
#    that code in Home Assistant.
#
#    Thread lights (as opposed to Matter-over-Wi-Fi) also need a Thread
#    border router on the LAN (a recent Apple/Google hub, or a FRITZ!Box that
#    supports it). This box has no Thread radio.
#
# 4. Roborock: Add integration -> Roborock, sign in with the Roborock app
#    account (email code). Control then goes over the LAN to the vacuum; no
#    ports or config needed here.
#
# Backups: /var/lib/home-assistant and /var/lib/matter-server go to restic
# (below). The recorder database (history) is excluded, because a live SQLite
# file copied mid-write is not a consistent snapshot. Home Assistant's own
# automatic backups (Settings -> System -> Backups, written to
# /var/lib/home-assistant/backups) contain a consistent copy of it and are
# picked up by restic. The Matter server's directory holds the fabric
# credentials: lose it and every Matter device has to be factory-reset and
# re-commissioned.

{
  virtualisation.oci-containers.containers.home-assistant = {
    image = "ghcr.io/home-assistant/home-assistant:2026.11.3";
    # Host networking is required, not just convenient here: Home Assistant
    # discovers LAN devices over mDNS/SSDP multicast, which a Podman bridge
    # does not carry.
    extraOptions = [ "--network=host" ];
    volumes = [
      "/var/lib/home-assistant:/config"
      "/etc/localtime:/etc/localtime:ro"
      # Podman strips the host nameserver (100.100.100.100, Tailscale
      # MagicDNS) from the container's /etc/resolv.conf. Needed for cloud
      # integrations such as Roborock's login.
      "/etc/resolv.conf:/etc/resolv.conf:ro"
    ];
    environment = {
      TZ = "Europe/Berlin";
      # Only the port of a fresh install. Bind address and the saved port
      # are UI settings since 2026.8 (step 2 above); upstream's default 8123
      # would clash with Caddy's external port.
      SETUP_PORT = "18123";
    };
    autoStart = true;
  };

  # Matter controller. Home Assistant Container has no add-ons, so the Matter
  # server that Home Assistant OS installs automatically runs here as its own
  # container. This is the matter.js server, the successor to
  # python-matter-server (archived 2026-06), with the same WebSocket API.
  virtualisation.oci-containers.containers.matter-server = {
    image = "ghcr.io/matter-js/matterjs-server:1.6.1";
    # Matter is IPv6 link-local multicast; it must be on the host network,
    # on the same LAN as the devices.
    extraOptions = [ "--network=host" ];
    volumes = [ "/var/lib/matter-server:/data" ];
    environment = {
      STORAGE_PATH = "/data";
      # The WebSocket API has no authentication, and by default binds to all
      # interfaces, which with tailscale0 trusted means the whole tailnet
      # could control every device. Loopback only; Home Assistant is the one
      # client. 15580 follows the 1XXXX internal-port convention.
      LISTEN_ADDRESS = "127.0.0.1";
      PORT = "15580";
    };
    autoStart = true;
  };

  systemd.tmpfiles.rules = [
    # Home Assistant runs as root in its image.
    "d /var/lib/home-assistant 0750 root root -"
    # The matter.js image runs unprivileged as uid/gid 1000.
    "d /var/lib/matter-server 0750 1000 1000 -"
  ];

  networking.firewall = {
    allowedTCPPorts = [ 8123 ];
    # From the LAN, not the tailnet (tailscale0 is already trusted):
    #   5353 mDNS — Matter operational discovery and Home Assistant's
    #        zeroconf; multicast replies are not matched by conntrack.
    #   5540 Matter — devices send subscription reports to the controller.
    allowedUDPPorts = [ 5353 5540 ];
  };

  services.restic.backups.hetzner = {
    paths = [
      "/var/lib/home-assistant"
      "/var/lib/matter-server"
    ];
    exclude = [ "/var/lib/home-assistant/home-assistant_v2.db*" ];
  };
}
