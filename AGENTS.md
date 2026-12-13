# BTRDrive

Google Drive at a FUSE mount (`~/Drive`) for Linux, in btrc. `src/` holds the programs (`Main.btrc` is `btrdrive`), `nix/` the package and the `services.btrdrive` NixOS module, `tests/` one folder per flake check, `resources/` the shipped readers deny list.

- Build: `nix build .#btrdrive` (or `.#tray`, `.#status`, `.#ask`, `.#fake`).
- Test: `btrc-build unit`, `btrc-build vm` (needs KVM), `btrc-build qa`, `btrc-build lint`. `btrc-build testkit` links btrc's testkit at `tests/testkit` for local work.
- Tests talk to `btrdrive-fake`. Never point a test or a manual run at the live Google Drive API.
- The store keeps state in `user.drive.*` extended attributes; changing those names changes the on-disk format.
- `tests/mutations/default.nix` quotes exact source lines; when an edit changes a quoted line, update the quote.
