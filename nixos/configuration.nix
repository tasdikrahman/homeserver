# Edit this configuration file to define what should be installed on
# your system.  Help is available in the configuration.nix(5) man page
# and in the NixOS manual (accessible by running ‘nixos-help’).

{ config, pkgs, hostname, username, sshPublicKey, ... }:

let
  local = import ./local.nix;
in

{
  _module.args.tailscaleHost    = local.tailscaleHost;
  _module.args.hostname         = local.hostname;
  _module.args.username         = local.username;
  _module.args.sshPublicKey     = local.sshPublicKey;
  _module.args.resticRepository = local.resticRepository;
  # Optional: dropbox-mirror.nix stays off until local.nix sets it.
  _module.args.syncthingLaptopId = local.syncthingLaptopId or null;

  imports =
    [ ./hardware-configuration.nix
      ./containers.nix
      ./services/caddy.nix
      ./services/kanidm.nix
      ./services/actual-budget.nix
      ./services/prometheus.nix
      ./services/alertmanager.nix
      ./services/grafana.nix
      ./services/miniflux.nix
      ./services/paperless.nix
      ./services/paperless-import.nix
      ./services/dropbox-mirror.nix
      ./services/silverbullet.nix
      ./services/home-assistant.nix
      ./services/restic.nix
      ./services/auto-rebuild.nix
    ];

  # Bootloader.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  # Stop TTY from blanking
  boot.kernelParams = [ "consoleblank=0" ];

  # TPM2 auto-unlock of the LUKS root, so watchdog/panic reboots and power
  # cuts come back unattended instead of waiting at the passphrase prompt.
  # The key itself is enrolled by hand on the server (systemd-cryptenroll
  # --tpm2-pcrs=7, see CLAUDE.md "Disk encryption / TPM unlock"); this only
  # tells the initrd to try the TPM. The passphrase slot stays as fallback.
  # Accepted tradeoff: without Secure Boot, PCR 7 does not stop someone who
  # has the whole machine from unsealing the key — it protects a disk that
  # leaves the box on its own, not a stolen box.
  # tpm2-device needs the systemd initrd, which also pulls in the TPM modules
  # (this box has a discrete TPM on tpm_tis) via boot.initrd.systemd.tpm2.
  # Since 26.11 it is the only initrd NixOS has, and setting
  # boot.initrd.systemd.enable is an eval error, so nothing turns it on here.
  boot.initrd.luks.devices."luks-60dbdc80-d43a-44bb-a557-3db5c79e0762".crypttabExtraOpts = [ "tpm2-device=auto" ];
  # Block editing kernel params at the boot menu (e.g. init=/bin/sh), which
  # would otherwise hand a root shell to anyone at the console once the TPM
  # has unlocked the disk.
  boot.loader.systemd-boot.editor = false;

  # Disable sleep/suspend/hibernate entirely
  systemd.targets.sleep.enable = false;
  systemd.targets.suspend.enable = false;
  systemd.targets.hibernate.enable = false;
  systemd.targets.hybrid-sleep.enable = false;

  networking.hostName = hostname;
  # networking.wireless.enable = true;  # Enables wireless support via wpa_supplicant.

  # Configure network proxy if necessary
  # networking.proxy.default = "http://user:password@proxy:port/";
  # networking.proxy.noProxy = "127.0.0.1,localhost,internal.domain";

  # Enable networking
  networking.networkmanager.enable = true;


  # Firewall: deny all inbound traffic by default, only allow SSH.
  # Add ports here as you expose more services (e.g. 80, 443 for HTTP/S).
  networking.firewall = {
    enable = true;
    trustedInterfaces = [ "tailscale0" ];
  };

  # Set your time zone.
  time.timeZone = "Europe/Berlin";

  # Select internationalisation properties.
  i18n.defaultLocale = "en_GB.UTF-8";

  i18n.extraLocaleSettings = {
    LC_ADDRESS = "de_DE.UTF-8";
    LC_IDENTIFICATION = "de_DE.UTF-8";
    LC_MEASUREMENT = "de_DE.UTF-8";
    LC_MONETARY = "de_DE.UTF-8";
    LC_NAME = "de_DE.UTF-8";
    LC_NUMERIC = "de_DE.UTF-8";
    LC_PAPER = "de_DE.UTF-8";
    LC_TELEPHONE = "de_DE.UTF-8";
    LC_TIME = "de_DE.UTF-8";
  };

  # Enable the X11 windowing system.
  services.xserver.enable = true;

  # Enable the GNOME Desktop Environment.
  services.displayManager.gdm.enable = true;
  services.desktopManager.gnome.enable = true;

  # Configure keymap in X11
  services.xserver.xkb = {
    layout = "gb";
    variant = "";
  };

  # Configure console keymap
  console.keyMap = "uk";

  # Printing disabled — not needed on a headless/home server, reduces attack surface.
  services.printing.enable = false;

  # Enable sound with pipewire.
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    # If you want to use JACK applications, uncomment this
    #jack.enable = true;

    # use the example session manager (no others are packaged yet so this is enabled by default,
    # no need to redefine it in your config for now)
    #media-session.enable = true;
  };

  # Enable touchpad support (enabled default in most desktopManager).
  # services.xserver.libinput.enable = true;

  # Define a user account. Don’t forget to set a password with ‘passwd’.
  users.users.${username} = {
    isNormalUser = true;
    description = username;
    extraGroups = [ "networkmanager" "wheel" ];
    shell = pkgs.zsh;
    packages = with pkgs; [
    #  thunderbird
    ];
    openssh.authorizedKeys.keys = [ sshPublicKey ];
  };

  # Unlocks the GNOME keyring at login so stored credentials (SSH keys, wifi
  # passwords, etc.) are available immediately without a second passphrase prompt.
  security.pam.services.login.enableGnomeKeyring = true;

  # Install firefox.
  programs.firefox.enable = true;

  programs.tmux.extraConfig = ''
    set -g mouse on
    set -g mode-keys vi
    bind-key -T copy-mode-vi MouseDragEnd1Pane send-keys -X copy-pipe-and-cancel "xclip -selection clipboard"
    bind-key -T copy-mode-vi y send-keys -X copy-pipe-and-cancel "xclip -selection clipboard"
  '';

  # Install ohmyzsh
  programs.zsh = {
    enable = true;
    ohMyZsh = {
      enable = true;
      theme = "afowler";
      plugins = [ "git" "sudo" "autojump" ];
    };
    interactiveShellInit = ''
      source ${pkgs.autojump}/share/autojump/autojump.zsh
    '';
  };

  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;

  # List packages installed in system profile. To search, run:
  # $ nix search wget
  environment.systemPackages = with pkgs; [
    # editors
    vim
    neovim
    gcc          # to compile nvim treesitter
    tree-sitter  # treesitter CLI, required by nvim-treesitter to compile parsers
    luarocks     # lua package manager, required by some nvim plugins

    # Network tools
    curl
    nmap
    dig
    traceroute
    tcpdump
    wget
    openssl

    # Version control
    git

    # file & archive
    rsync
    unzip
    tree

    # terminal quality of life
    tmux
    fzf
    jq
    autojump

    # clipboard
    xclip

    # Misc
    lsof
    strace
    which
    ripgrep

    nil          # nix LSP
    nixpkgs-fmt  # formatter nil_ls uses
    go           # go toolchain
    gopls        # go LSP
    rustup       # rust toolchain manager — run `rustup install stable` after rebuild

    # Identity management CLI — used to manage Kanidm users and OAuth2 clients
    kanidm_1_12

    # Backup tool
    restic
  ];

  # Some programs need SUID wrappers, can be configured further or are
  # started in user sessions.
  # programs.mtr.enable = true;
  # programs.gnupg.agent = {
  #   enable = true;
  #   enableSSHSupport = true;
  # };

  # List services that you want to enable:

  # Enable the OpenSSH daemon.
  # services.openssh.enable = true;

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "25.11"; # Did you read the comment?

  # SSH hardening:
  # - No root login: forces use of a named user account
  # - No password auth: key-only login, immune to brute-force password attacks
  # - MaxAuthTries: limits attempts per connection before disconnect
  # - LoginGraceTime: closes unauthenticated connections after 20s
  # - AllowUsers: whitelist of permitted logins; rejects any other account even if it exists
  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = false;
      MaxAuthTries = 3;
      LoginGraceTime = 20;
      AllowUsers = [ username ];
    };
  };

  # fail2ban: monitors auth logs and temporarily bans IPs that repeatedly fail to authenticate.
  # Protects against distributed brute-force attacks that stay under per-connection limits.
  services.fail2ban = {
    enable = true;
    maxretry = 5;
  };

  # Kernel hardening:
  # - tcp_syncookies: mitigates SYN flood DoS attacks
  # - rp_filter: drops packets with spoofed source IPs (reverse path filtering)
  # - accept_redirects=0: ignores ICMP redirect messages that could alter routing
  # - icmp_echo_ignore_broadcasts: prevents the server being used as a smurf attack amplifier
  #
  # kernel.panic / kernel.panic_on_oops: if the kernel panics or oopses,
  # reboot automatically instead of hanging indefinitely waiting for someone
  # to notice and physically power-cycle it.
  boot.kernel.sysctl = {
    "net.ipv4.tcp_syncookies" = 1;
    "net.ipv4.conf.all.rp_filter" = 1;
    "net.ipv4.conf.all.accept_redirects" = 0;
    "net.ipv6.conf.all.accept_redirects" = 0;
    "net.ipv4.icmp_echo_ignore_broadcasts" = 1;
    "kernel.panic" = 10;
    "kernel.panic_on_oops" = 1;
  };

  # Auto-upgrade: pulls and applies NixOS updates automatically.
  # allowReboot=false means it applies the new config but won't reboot automatically;
  # a manual reboot is needed to activate kernel updates.
  system.autoUpgrade = {
    enable = true;
    allowReboot = false;
    # Pin the channel here rather than leaving it in root's `nix-channel`
    # state on the machine. Previously the release lived *only* on the box
    # and nothing in git recorded it, so when nixos-25.11 went EOL on
    # 2026-06-30 the nightly upgrade kept "succeeding" while rebuilding a
    # byte-identical store path for three months, with no security updates
    # and no signal anywhere. Bumping a release is now a one-line diff.
    # 26.11 is supported until 2027-06-30 — bump to 27.05 before then.
    # Keep this a single-line string literal: auto-rebuild.nix reads the URL
    # from this line with sed and points root's `nixos` channel at it, so
    # both rebuild paths build the same release.
    channel = "https://channels.nixos.org/nixos-26.11";
  };

  # Backstop for the nightly upgrade: without a timeout a wedged
  # `switch-to-configuration` leaves this unit `activating` forever, and a
  # timer will not re-trigger a unit that is still running — so one hang
  # silently stops *all* future channel updates. Observed 2026-09-26: hung
  # 2 days on a deadlocked caddy reload, no alert, no failure, nothing in
  # `systemctl --failed`. A timeout converts it into a normal failed run.
  systemd.services.nixos-upgrade.serviceConfig.TimeoutStartSec = "1h";

  # Require password for sudo even for wheel group members.
  # Prevents an unattended session from being escalated to root silently.
  security.sudo.wheelNeedsPassword = true;

  # Give sshd higher CPU scheduling priority and protect it from the OOM killer.
  # This ensures SSH remains accessible even when the server is under heavy load
  # or running out of memory — so you can always log in and kill runaway processes.
  # Nice=-10: lower value = higher priority (-20 is highest, 19 is lowest)
  # OOMScoreAdjust=-900: makes the kernel very unlikely to kill sshd when memory is low
  systemd.services.sshd.serviceConfig = {
    Nice = -10;
    OOMScoreAdjust = -900;
  };

  # Enable modern nix CLI (nix build, nix shell, nix eval, etc.) and flakes.
  # Both are still technically experimental but widely used and stable in practice.
  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  # enable tailscale
  services.tailscale.enable = true;

  # Cap journal disk usage and drop entries older than a month to prevent storage fill-up.
  # (services.journald.extraConfig was removed in 26.11.)
  services.journald.settings.Journal = {
    SystemMaxUse = "500M";
    MaxRetentionSec = "1month";
  };

  # Garbage-collect old Nix store generations weekly, and cap the number of
  # bootable generations kept in the systemd-boot menu. auto-rebuild.nix runs
  # `nixos-rebuild switch` on every new commit (up to every 5 min), and each
  # switch keeps its old generation + store paths around forever otherwise —
  # preventive hygiene so /nix/store and the small vfat /boot partition don't
  # eventually fill up (not what caused the 2026-08-03 freeze — disk usage
  # was 35%/69% at the time — but worth closing off regardless).
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };
  boot.loader.systemd-boot.configurationLimit = 10;

  # zram swap: a compressed in-RAM swap device. There's no disk swap
  # (swapDevices = [] in hardware-configuration.nix), so under memory
  # pressure the kernel previously had nowhere to go but OOM-kill or hang.
  zramSwap.enable = true;

  # Hardware watchdog: if systemd (PID1) itself deadlocks or the kernel
  # stops scheduling entirely, the chipset watchdog force-reboots the box
  # instead of it sitting there unresponsive until someone hits the power
  # button. Added after a 2026-08-03 incident where the box froze completely
  # (SSH, Tailscale, all services down) with zero trace in the kernel or
  # journal logs — no OOM, no panic, no error — meaning nothing short of a
  # hardware-level watchdog could have caught it.
  # This is an Intel ThinkCentre M710q (i5-7600T). Its watchdog drivers
  # (intel_oc_wdt, iTCO_wdt) load on their own; `wdctl` showed /dev/watchdog0
  # = intel_oc_wdt with a 30s timeout on 2026-12-04. Until then this loaded
  # sp5100_tco, the AMD driver, because the box was wrongly recorded as a
  # Ryzen M75q; that line never did anything here.
  # Renamed from systemd.watchdog.{runtimeTime,rebootTime}, which 25.11 still
  # accepts as a deprecated alias but warns about on every rebuild. Using the
  # new names on both channels keeps the 26.05 bump from turning those warnings
  # into eval errors — which, with auto-rebuild switching every 5 minutes,
  # would mean a failed switch on every tick.
  systemd.settings.Manager.RuntimeWatchdogSec = "30s";
  systemd.settings.Manager.RebootWatchdogSec = "30s";
}
