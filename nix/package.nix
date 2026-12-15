{ pkgs, inputs }:
let
  build = inputs.btrc.lib.buildPackage pkgs;
  # Each program is built from the files it imports, so an edit to the tray does not rebuild the engine.
  sources = inputs.btrc.lib.sources { inherit (pkgs) lib; };
  src = entry: pkgs.lib.fileset.toSource { root = ../src; fileset = sources ../src entry; };
  window = {  # what a program with a window of its own links and runs with
    linkPlan = true;
    buildInputs = [ pkgs.gtk4 pkgs.libadwaita pkgs.wayland pkgs.libx11 ];  # the windows and controls are GTK's
    wrapperArgs = [ "--prefix" "LD_LIBRARY_PATH" ":" "${pkgs.vulkan-loader}/lib" ];  # the window draws through Vulkan, whose loader is opened by name; not every system keeps it with its drivers
  };
  ask = build ({  # the window that asks whether a program may download
    name = "btrdrive-ask";
    src = src "ask/Ask.btrc";
    programs.btrdrive-ask = "ask/Ask.btrc";
  } // window);
  # The tray's pictures: the Drive's mark from an icon theme, and the same with how far along it is.
  iconsTool = build {
    name = "btrdrive-icons";
    src = src "status/Icons.btrc";
    programs.btrdrive-icons = "status/Icons.btrc";
  };
  icons = pkgs.runCommand "btrdrive-tray-icons" {} ''
    ${iconsTool}/bin/btrdrive-icons ${pkgs.papirus-icon-theme}/share/icons/Papirus/64x64/apps/google-drive.svg $out
  '';
  btrdrive = build {
    name = "btrdrive";
    src = src "Main.btrc";
    programs.btrdrive = "Main.btrc";
    runtimeInputs = [ pkgs.curl pkgs.coreutils pkgs.bash pkgs.findutils ];  # every request is one curl process; adoption sums files with sha256sum; the rest of a cut-off upload is piped to curl
    postInstall = "install -Dm644 ${../resources/readers.deny} $out/share/btrdrive/readers.deny";  # the default list of programs that never download
  };
  tray = build {  # the icon in the system tray
    name = "btrdrive-tray";
    src = src "status/Tray.btrc";
    programs.btrdrive-tray = "status/Tray.btrc";
    buildInputs = [ pkgs.dbus ];  # Library.Tray binds libdbus-1
  };
  goalsShare = pkgs.runCommand "btrdrive-goals-share" {} ''
    install -Dm644 ${../goals.toml} $out/goals.toml
    mkdir -p $out/resources/fixtures/goals
    cp -r ${../resources/fixtures/goals}/. $out/resources/fixtures/goals/
  '';
  status = build ({  # the window a click on that icon opens
    name = "btrdrive-status";
    src = src "status/Window.btrc";
    programs.btrdrive-status = "status/Window.btrc";
  } // window // {
    wrapperArgs = window.wrapperArgs ++ [
      "--set-default" "BTRDRIVE_SHARE_DIR" "${goalsShare}"
      "--prefix" "PATH" ":" (pkgs.lib.makeBinPath [ btrdrive pkgs.curl pkgs.util-linux pkgs.gnugrep pkgs.xdg-utils ])  # its buttons run `btrdrive`, OAuth uses curl, and reveal opens folders
    ];
  });
  statusEntry = pkgs.makeDesktopItem {  # not a launcher: it gives the window its name and the Drive's mark
    name = "btrdrive-status";
    desktopName = "BTRDrive";
    exec = "${status}/bin/btrdrive-status";
    icon = "${icons}/synced.svg";
    noDisplay = true;
  };
  # Dolphin context menu plugin: offers "Keep downloaded" and "Do not keep downloaded" only for folders under the mount.
  dolphinMenu = pkgs.stdenv.mkDerivation {
    name = "btrdrive-dolphin-menu";
    src = ../src/menu;
    nativeBuildInputs = [ pkgs.cmake pkgs.ninja pkgs.kdePackages.extra-cmake-modules ];
    buildInputs = [ pkgs.kdePackages.qtbase pkgs.kdePackages.kcoreaddons pkgs.kdePackages.kio ];
    cmakeFlags = [ "-DBTRDRIVE_PROGRAM=${btrdrive}/bin/btrdrive" "-DKDE_INSTALL_PLUGINDIR=lib/qt-6/plugins" ];
    dontWrapQtApps = true;
  };
  # Keep the Nautilus ABI and the btrc policy library separate. Only the
  # module belongs in the directory Nautilus scans for extensions.
  nautilusMenu = pkgs.stdenv.mkDerivation {
    name = "btrdrive-nautilus-menu";
    src = ../src/menu/nautilus;
    nativeBuildInputs = [ inputs.btrc.packages.${pkgs.stdenv.buildPlatform.system}.btrc-build pkgs.pkg-config ];
    buildInputs = [ pkgs.glib pkgs.nautilus ];
    dontConfigure = true;
    buildPhase = ''
      runHook preBuild
      export HOME="$TMPDIR/home" BTRC_CACHE_DIR="$TMPDIR/btrc-cache"
      mkdir -p "$HOME"
      btrc-build build -j 1 btrdrive-menu menu-policy-test
      "$CC" -std=c11 -Wall -Wextra -Werror -fPIC -shared -Wl,-z,defs \
        -DBTRDRIVE_PROGRAM='"${btrdrive}/bin/btrdrive"' MenuProvider.c \
        -Lbuild/lib -Wl,-rpath,"$out/lib" -lbtrdrive-menu \
        $(pkg-config --cflags --libs libnautilus-extension-4 gmodule-2.0) \
        -o libbtrdrive-nautilus.so
      runHook postBuild
    '';
    doCheck = true;
    checkPhase = ''
      runHook preCheck
      build/bin/menu-policy-test
      for symbol in initialize list_types shutdown; do
        nm -D --defined-only libbtrdrive-nautilus.so | grep -q " nautilus_module_$symbol$"
      done
      runHook postCheck
    '';
    installPhase = ''
      runHook preInstall
      install -Dm755 build/lib/libbtrdrive-menu.so "$out/lib/libbtrdrive-menu.so"
      install -Dm755 libbtrdrive-nautilus.so "$out/lib/nautilus/extensions-4/libbtrdrive-nautilus.so"
      runHook postInstall
    '';
  };
  showStatus = pkgs.writeShellScript "btrdrive-show-status" ''
    # One window: a click while it is open does nothing. It is told where the engine is by the tray, not by the session.
    exec ${pkgs.systemd}/bin/systemd-run --user --collect --quiet --unit=btrdrive-status \
      ''${BTRDRIVE_RUNTIME:+--setenv=BTRDRIVE_RUNTIME="$BTRDRIVE_RUNTIME"} ''${BTRDRIVE_MOUNT:+--setenv=BTRDRIVE_MOUNT="$BTRDRIVE_MOUNT"} ${status}/bin/btrdrive-status
  '';
in {
  inherit ask btrdrive dolphinMenu nautilusMenu icons status statusEntry;
  # The tray's program with its pictures, the window a click opens, and the commands its menu runs.
  tray = pkgs.runCommand "btrdrive-tray" { nativeBuildInputs = [ pkgs.makeWrapper ]; } ''
    makeWrapper ${tray}/bin/btrdrive-tray $out/bin/btrdrive-tray \
      --set BTRDRIVE_TRAY_ICONS ${icons} --set-default BTRDRIVE_TRAY_WINDOW ${showStatus} \
      --prefix PATH : ${pkgs.lib.makeBinPath [ btrdrive pkgs.systemd pkgs.util-linux pkgs.gnugrep pkgs.xdg-utils ]}
  '';
  # The question goes to the user's desktop session as the client's own window. With no
  # session to show it in (Game Mode, a console, nobody logged in) this fails, and the
  # engine stops the program's reads at once; `btrdrive readers` lists what was stopped.
  askSession = pkgs.writeShellScriptBin "btrdrive-ask-session" ''
    export XDG_RUNTIME_DIR="/run/user/$(${pkgs.coreutils}/bin/id -u)"
    session="$(${pkgs.systemd}/bin/systemctl --user show-environment 2>/dev/null)" || exit 1
    case "$session" in *XDG_CURRENT_DESKTOP=gamescope*) exit 1 ;; esac
    case "$session" in *WAYLAND_DISPLAY=*|*DISPLAY=*) ;; *) exit 1 ;; esac
    exec ${pkgs.systemd}/bin/systemd-run --user --collect --quiet --setenv=BTRDRIVE_RUNTIME="$BTRDRIVE_RUNTIME" -- ${ask}/bin/btrdrive-ask "$1" "$2"
  '';
  fake = build {  # the Drive API from memory, for tests
    name = "btrdrive-fake";
    src = src "testing/FakeDrive.btrc";
    programs.btrdrive-fake = "testing/FakeDrive.btrc";
  };
}
