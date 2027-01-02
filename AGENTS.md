# HyprVibe Agent Notes

## Working With the Owner (Sparring Partner)
- The owner directs features and architecture through agents rather than hand-coding. Act as a concise sparring partner, not a blind yes-man.
- Push back early when a request risks regressions, bloat, or breaks an invariant below. Explain tradeoffs and root causes in 1–3 plain-English behavior bullets (skip dense jargon unless asked).
- Default to **diff-scoped reviews** (`git diff main..HEAD`) on the feature or fix just touched. Only run whole-repo audits when explicitly requested.

## Feature & Testing Workflow
- Keep edits surgical to the requested feature. When a change crosses a seam, check every side of that seam (`templates/defaults.toml` ↔ `bin/lib/theme_compile.py` ↔ `Launcher/engine/ConfigCodec.cpp` ↔ `SettingsModel.js`, `XDG_RUNTIME_DIR` fallbacks, Stow ↔ `bin/hyprvibe-doctor`).
- Add one honest behavioral regression test per real bug fixed or risky seam touched—exercise the real function or script, never a stub/mock tautology.
- Keep the repo GitHub-ready: zero secrets, tokens, personal emails, local usernames, or hardcoded `/home/<user>` paths (enforced by `tests/test_static_and_security.py`).
- Make small, meaningful commits describing *what changed and why* rather than batching unrelated refactors into one huge commit.

## Font Architecture Invariants
- Keep core default font packages strictly limited to the canonical set in `packages/{pacman,yay}.txt` (enforced by `tests/test_fonts_and_plugins.py`).
- Keep `packages/exclude.txt` free of aesthetic font names; extra theme fonts live in `~/.local/share/fonts/hyprvibe-extra/` via the standalone opt-in plugin (`plugins/extra-fonts/install.sh`, offered as default-No in Step 7 of `bin/install.sh`), keeping `bin/helpers/update-package-list.sh` clean.
- Host the prebuilt `.tar.zst` + `.sha256` on GitHub Releases (`IAmBatMan295/hyprvibe`, tag `extra-fonts-v1`), never committed to git (`dist/` and `*.tar.zst` are gitignored).
- Nerd icons resolve globally via `60-hyprvibe-nerd-symbols.conf` (`ttf-nerd-fonts-symbols` + `ttf-nerd-fonts-symbols-mono`); prefer unpatched fonts for theme additions.
- Theme `fonts.toml` defaults live in `templates/defaults.toml`, `bin/lib/theme_compile.py`, and `Launcher/engine/ConfigCodec.cpp`; user overrides belong strictly in `~/.config/hyprvibe/theme-overrides/<theme>/fonts.toml`. Role-based `[sizes]` (always emitted into `shell.toml`) plus global `ui.scale` control typography.
- Avoid removing system hard-dep font packages on Arch (`adwaita-fonts`, `ttf-liberation`, `xorg-fonts-encodings`).

## Extra Fonts Pack Lifecycle (End-to-End)
1. **Prune**: Remove unwanted `.ttf`/`.otf` files from `~/.local/share/fonts/hyprvibe-extra/` (keep one canonical cut per style; drop optical-size, `Condensed`/`Expanded`/`SemiWide`, `NF`/`PL`, `DZ`, `Static`+`VF`, and legacy `Pro`/`V143` dupes), then run `fc-cache -f`.
2. **Repack**: Rebuild `dist/hyprvibe-extra-fonts.tar.zst` + `.sha256` from the pruned `~/.local/share/fonts/hyprvibe-extra/`:
   `./plugins/extra-fonts/build-pack.sh --source-dir ~/.local/share/fonts/hyprvibe-extra --out dist/hyprvibe-extra-fonts.tar.zst`
3. **Round-trip check**: Verify `sha256sum -c` and test `./plugins/extra-fonts/install.sh --archive dist/hyprvibe-extra-fonts.tar.zst` into a temp `USER_HOME`/`HOME`.
4. **Publish release**: Replace or create the release asset on this repo:
   `gh release upload extra-fonts-v1 dist/hyprvibe-extra-fonts.tar.zst dist/hyprvibe-extra-fonts.tar.zst.sha256 --clobber` (use `gh release create extra-fonts-v1 ...` if the tag does not exist yet).
5. **Sync & reload**: If `DepartureMono-Regular.otf` changed, run `./bin/theme-assets-installer.sh --sync` to update SDDM's clock font. If launcher C++ changed, run `./bin/build-launcher.sh`, then restart Quickshell (`pkill -x quickshell; setsid -f quickshell >/dev/null 2>&1`).

## Audit & Maintenance Guardrails (Known False Positives)
- **Keep `mpdris2-git` (do not swap to `mpd-mpris`):** `dotfiles/mpd/.config/mpDris2/mpDris2.conf` (`notify = True` + `cover_regex`) powers Dunst song-change notifications with album art; `mpd-mpris` does not send desktop notifications.
- **Keep `aria2` (`hyprvibe-aria2d` / `aria2.service`):** Actively used for multi-connection LibreWolf downloads; `hyprvibe-aria2d` mitigates LAN exposure (`127.0.0.1:6800` only, `rpc-allow-origin-all=false`, random `0600` token).
- **Keep `file-roller` + `thunar-archive-plugin`:** Required for Thunar right-click "Extract Here" / "Create Archive...".
- **Keep `qt5ct` / `qt6ct`:** Retained intentionally for manual Qt/KDE app theme adjustments despite having no checked-in dotfiles or `QT_QPA_PLATFORMTHEME` env var.
- **`edid-decode` binary ownership:** Provided by `v4l-utils` (already in `packages/required.txt`), not a separate AUR package.
- **`gamemode` split is intentional:** `bin/install-packages.sh` drops `gamemode` + `lib32-gamemode` on CachyOS (conflicts with `ananicy-cpp`; CachyOS uses `game-performance`) and injects both on vanilla Arch so `dotfiles/gaming/.config/gamemode.ini` works out of the box.
- **SDDM fonts are intentionally fixed:** `templates/sddm/theme.conf.tpl` pins Oxanium / Orbitron / Departure Mono and fixed sizes; do not wire theme font pickers back into SDDM unless explicitly asked.
- **GTK3 vs GTK4 shared CSS boundary:** Never put `transform:` or `-gtk-outline-radius` in shared GTK CSS (`templates/themed/gtk.css.tpl`, `bin/lib/theme-targets.sh`, `dotfiles/gtk-3.0/`); GTK3 rejects `transform` and GTK4 rejects `-gtk-outline-radius`. Keep GTK4-only `transform: none` strictly in `dotfiles/gtk-4.0/.config/gtk-4.0/gtk{,-dark}.css`.
- **Intentional stable-stack keeps (avoid churn):** Keep `dunst`, `sddm`, `GRUB` + `mkinitcpio` (Plymouth `glitch` theme), `zsh` + `zinit` + `oh-my-posh`, `gthumb 4.0+`, and KeePassXC-only (no `gnome-keyring`/`kwallet`/`oo7`).
- **Keep CachyOS EEVDF/BORE + `iwd` backend under NetworkManager:** Do not enable `scx_lavd` alongside `ananicy-cpp`. NetworkManager uses `wifi.backend=iwd` via `/etc/NetworkManager/conf.d/99-wifi-backend-iwd.conf`; never enable standalone `iwd.service` alongside `NetworkManager.service`.

## Verification Gate
Run before claiming done:
- `./tests/run.sh` (use `./tests/run.sh --sanitizers` after C++ edits)
- If Launcher C++ changed: `./bin/build-launcher.sh` (and restart Quickshell)
- `./bin/hyprvibe-doctor` (`FAIL=0`)
