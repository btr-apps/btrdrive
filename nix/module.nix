# services.btrdrive: Google Drive at a mount point, for one user. The module knows nothing about the system it is
# used in beyond NixOS itself; what a host needs to know comes back in `statePaths`.
{ inputs }:
{ config, lib, pkgs, ... }:
let
  cfg = config.services.btrdrive;
  gnome = config.services.desktopManager.gnome.enable or false;
  home = config.users.users.${cfg.user}.home;
  programs = import ./package.nix { inherit pkgs inputs; };
  btrdrive = "${programs.btrdrive}/bin/btrdrive";
  runtime = "/run/btrdrive";
  credentials = "${home}/.config/btrdrive/credentials.json";
  places = lib.concatStringsSep " " (lib.mapAttrsToList (path: location: "--place ${lib.escapeShellArg "${path}=${location}"}") cfg.placements
    ++ lib.mapAttrsToList (location: device: "--place-device ${lib.escapeShellArg "${location}=${device}"}") cfg.placementDevices);
  deny = pkgs.writeText "btrdrive-readers.deny" (builtins.readFile ../resources/readers.deny + lib.concatMapStrings (name: "${name}\n") cfg.readers.deny);
  engine = lib.concatStringsSep " " ([
    "${btrdrive} engine --store ${lib.escapeShellArg cfg.store} --mount ${lib.escapeShellArg cfg.mountPoint} --runtime ${runtime} --credentials ${lib.escapeShellArg credentials}"
    "--machine ${lib.escapeShellArg config.networking.hostName} --quiet ${toString cfg.quietSeconds} --follow ${toString cfg.followSeconds}"
    "--deny-file ${deny} --budget-files ${toString cfg.readers.budgetFiles} --ask ${programs.askSession}/bin/btrdrive-ask-session"
    "--cache-bytes ${toString cfg.cacheBytes} --free-floor ${toString cfg.freeFloorBytes} --trash-days ${toString cfg.trashDays}"
    places
  ] ++ map (path: "--pin ${lib.escapeShellArg path}") cfg.pinned
    ++ map (name: "--ignore ${lib.escapeShellArg name}") cfg.ignore
    ++ lib.optional (cfg.api != null) "--api ${lib.escapeShellArg cfg.api}");
  # A door that died without unmounting leaves an endpoint that answers "not connected".
  prepare = pkgs.writeShellScript "btrdrive-door-prepare" ''
    if ! ${pkgs.coreutils}/bin/stat ${lib.escapeShellArg cfg.mountPoint} >/dev/null 2>&1; then
      /run/wrappers/bin/umount -l ${lib.escapeShellArg cfg.mountPoint} >/dev/null 2>&1 || true
    fi
  '';
  # System units, not user ones: sleep freezes user.slice first, and a program waiting on a
  # mount whose server is already frozen can never freeze, so a suspend would fail.
  service = description: extra: lib.recursiveUpdate {
    inherit description;
    wantedBy = [ "multi-user.target" ];
    unitConfig.RequiresMountsFor = [ home cfg.store ];
    unitConfig.StartLimitIntervalSec = 0; # keep trying; a unit that gave up would leave the mount missing until someone noticed
    serviceConfig = {
      User = cfg.user;
      RuntimeDirectory = "btrdrive";
      RuntimeDirectoryMode = "0700";
      RuntimeDirectoryPreserve = true;
      Restart = "always";
      RestartSec = 1;
    };
  } extra;
in {
  options.services.btrdrive = with lib.types; {
    enable = lib.mkEnableOption "Google Drive at a mount point: every file in place, downloaded when opened, pinned folders kept downloaded";
    user = lib.mkOption { type = str; description = "The user whose Drive it is. The units run as this user, and the sign-in is in this user's ~/.config/btrdrive."; };
    group = lib.mkOption { type = str; default = config.users.users.${cfg.user}.group; defaultText = lib.literalExpression "the user's group"; description = "The group of the store's directory."; };
    mountPoint = lib.mkOption { type = strMatching "/.+"; default = "${home}/Drive"; defaultText = lib.literalExpression "~/Drive"; description = "Where the Drive appears."; };
    store = lib.mkOption { type = strMatching "/.+"; default = "/var/lib/btrdrive/${cfg.user}"; defaultText = lib.literalExpression "/var/lib/btrdrive/<user>"; description = "The real tree behind the mount. Reached only through the mount."; };
    pinned = lib.mkOption { type = listOf str; default = []; description = "Folders kept downloaded, by their path in the Drive. Declare the same ones on every machine."; };
    placements = lib.mkOption { type = attrsOf (strMatching "/.+"); default = {}; description = "Folders stored on another volume, by their path in the Drive, each with the folder on that volume that holds it."; };
    placementDevices = lib.mkOption { type = attrsOf (strMatching "/.+"); default = {}; description = "For a placement's folder on its volume, a device path that exists exactly while the volume is attached."; };
    cacheBytes = lib.mkOption { type = ints.unsigned; default = 0; description = "How much content outside pinned folders may stay downloaded; the least recently opened files are given back beyond it. 0 keeps everything."; };
    freeFloorBytes = lib.mkOption { type = ints.unsigned; default = 10 * 1024 * 1024 * 1024; description = "Give content outside pinned folders back when the store's disk has less than this free."; };
    trashDays = lib.mkOption { type = ints.unsigned; default = 30; description = "Days to keep deleted entries in the store's trash before removing them. 0 keeps them indefinitely."; };
    readers.deny = lib.mkOption { type = listOf str; default = []; description = "Programs that may list the Drive but never cause a download, beside the list the client ships."; };
    readers.budgetFiles = lib.mkOption { type = ints.unsigned; default = 20; description = "Not-downloaded files a program may open per window before someone is asked. 0 never asks."; };
    ignore = lib.mkOption { type = listOf str; default = []; description = "Names of files and folders that stay on this machine and are never sent, beside the client's own list of what programs call their unfinished files."; };
    quietSeconds = lib.mkOption { type = ints.positive; default = 5; description = "How long a changed file must be left alone before it is uploaded."; };
    followSeconds = lib.mkOption { type = ints.positive; default = 60; description = "How often the Drive's change feed is read when nothing announces a change."; };
    push = lib.mkOption { type = bool; default = false; description = "Wait on the account's Pub/Sub topic and read the change feed as soon as the Drive announces a change. Needs `btrdrive auth` and `btrdrive push prepare` once."; };
    tray = lib.mkOption { type = bool; default = false; description = "Show the Drive in the desktop's system tray."; };
    api = lib.mkOption { type = nullOr str; default = null; description = "Another address for the Drive API. Tests point this at the fake."; };
    statePaths = lib.mkOption { type = listOf str; readOnly = true; description = "What has to outlive a reinstall or an erased root: the store and the sign-in."; };
  };

  config = lib.mkIf cfg.enable {
    services.btrdrive.statePaths = [ "/var/lib/btrdrive" "${home}/.config/btrdrive" ];
    services.btrdrive.ignore = [ "*.part" "*.crdownload" "*.kate-swp" ".~lock.*" ".goutputstream-*" ".#*" ];  # other modules add their programs' names
    environment.systemPackages = [ programs.btrdrive ]
      ++ lib.optional cfg.tray programs.statusEntry
      ++ lib.optional (cfg.tray || (config.services.desktopManager.plasma6.enable or false)) programs.dolphinMenu
      ++ lib.optional gnome programs.nautilusMenu;
    environment.pathsToLink = lib.optional (cfg.tray || (config.services.desktopManager.plasma6.enable or false)) "/lib/qt-6/plugins"
      ++ lib.optional gnome "/lib/nautilus/extensions-4";
    environment.sessionVariables = { BTRDRIVE_RUNTIME = runtime; BTRDRIVE_MOUNT = cfg.mountPoint; };
    systemd.tmpfiles.rules = [ "d /var/lib/btrdrive 0755 root root -" "d ${cfg.store} 0700 ${cfg.user} ${cfg.group} -" ];

    # The door: the mount itself. Small, no network. It needs the one capability that
    # mounting and handing opened files to the kernel take, and nothing else.
    systemd.services.btrdrive-door = service "Drive: the mount at ${cfg.mountPoint}" {
      restartIfChanged = false;  # a switch would close every file open under the mount; a new door comes with the next boot
      serviceConfig = {
        ExecStartPre = [ "+${prepare}" "${pkgs.coreutils}/bin/mkdir -p ${lib.escapeShellArg cfg.mountPoint}" ];
        ExecStart = "${btrdrive} door --store ${lib.escapeShellArg cfg.store} --mount ${lib.escapeShellArg cfg.mountPoint} --runtime ${runtime} ${places}";
        AmbientCapabilities = [ "CAP_SYS_ADMIN" ];
        CapabilityBoundingSet = [ "CAP_SYS_ADMIN" ];
        LimitNOFILE = 1048576; # one descriptor for every file the kernel remembers
      };
    };

    # The engine: everything that talks to Google. It may stop and start without the mount going away, and after
    # an update it does: door and engine greet each other with the version they speak and refuse a mismatch.
    systemd.services.btrdrive-engine = service "Drive: sync with Google Drive" {
      stopIfChanged = false;  # restarted at the end of a switch, not stopped for the length of it
      # It does not wait for the network: a boot would wait with it (NetworkManager-wait-online, 7.6 s on
      # the desktop). It starts offline and asks the Drive again every five seconds until it answers.
      after = [ "btrdrive-door.service" ];
      wants = [ "btrdrive-door.service" ];
      unitConfig.ConditionPathExists = credentials; # nothing to do until `btrdrive auth`
      environment.BTRDRIVE_RUNTIME = runtime; # for the window that asks about a program
      serviceConfig = {
        ExecStart = engine;
        Nice = 5;
      };
    };

    # The tray's icon belongs to the desktop session; where there is no tray to show it in it ends quietly.
    systemd.user.services.btrdrive-tray = lib.mkIf cfg.tray {
      description = "Drive: the icon in the system tray";
      wantedBy = [ "graphical-session.target" ];
      partOf = [ "graphical-session.target" ];
      after = [ "graphical-session.target" ];
      unitConfig.ConditionUser = cfg.user;
      environment = { BTRDRIVE_RUNTIME = runtime; BTRDRIVE_MOUNT = cfg.mountPoint; };  # a session that began before the client was installed has neither
      serviceConfig = {
        ExecStart = "${programs.tray}/bin/btrdrive-tray";
        Restart = "on-failure";
        RestartSec = 3;
      };
    };

    systemd.services.btrdrive-push = lib.mkIf cfg.push (service "Drive: wait for the Drive to announce changes" {
      after = [ "btrdrive-engine.service" ];  # nor does this one wait for the network: it tries again every three seconds
      unitConfig.ConditionPathExists = credentials;
      serviceConfig = {
        ExecStart = "${btrdrive} push listen --quiet --runtime ${runtime} --credentials ${lib.escapeShellArg credentials} --machine ${lib.escapeShellArg config.networking.hostName}";
        RestartSec = 30;
      };
    });
  };
}
