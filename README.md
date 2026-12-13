# BTRDrive

Google Drive at a mount point on Linux, written in [btrc](https://github.com/btr-apps/btrc). Every file in the Drive is in place under `~/Drive`; a file's content is downloaded when a program opens it, and pinned folders stay downloaded.

Source: https://github.com/btr-apps/btrdrive

## What ships

- `btrdrive-door`: the FUSE mount. It has no network access and stays mounted across NixOS switches.
- `btrdrive-engine`: sync, uploads and downloads, resumable upload sessions, per-reader download budgets, and a rolling 24-hour brake on mass deletions.
- `btrdrive-status`, `btrdrive-tray`, `btrdrive-ask`: the status window, the tray icon, and the prompt that asks before a program downloads in bulk.
- A KDE Dolphin context menu for pinning and unpinning folders.

## Use it

```nix
{
  inputs.btrdrive = {
    url = "github:btr-apps/btrdrive";
    inputs.nixpkgs.follows = "nixpkgs";
    inputs.btrc.follows = "btrc";
  };

  imports = [ inputs.btrdrive.nixosModules.default ];
  services.btrdrive = {
    enable = true;
    user = "me";
    pinned = [ "Documents" ];
  };
}
```

Then sign in once as that user with a Desktop OAuth client from a Google Cloud project that has the Google Drive API enabled:

```sh
btrdrive auth --client client_secret.json
```

Credentials are stored with mode `0600` in `~/.config/btrdrive`. On hosts with an ephemeral root, persist `services.btrdrive.statePaths`. Module options are in [`nix/module.nix`](nix/module.nix).

| Command | What it does |
| --- | --- |
| `btrdrive status` | Online state, queued transfers, and what is waiting |
| `btrdrive held` | Deletions paused by the delete brake |
| `btrdrive keep` / `btrdrive resume` | Restore the held deletions, or let them through |
| `btrdrive keep-item PATH` / `btrdrive allow-delete-item PATH` | The same for one item |
| `btrdrive pin` / `unpin` / `place` | Keep a folder downloaded, stop keeping it, or store it on another volume |
| `btrdrive readers` | Programs stopped from triggering downloads |
| `btrdrive verify [FOLDER]` | Check the store, or compare downloaded files with Drive checksums |

## Build and test

```sh
btrc-build task unit   # unit-* flake checks
btrc-build task vm     # NixOS VM scenarios (needs KVM)
btrc-build task qa     # status window QA suite
btrc-build task lint   # nix flake check --no-build
```

All tests run against the in-memory `btrdrive-fake`, never against the live Google Drive. The mount, engine, and NixOS module target `x86_64-linux` and `aarch64-linux`; the status window and the store primitives also build on macOS.
