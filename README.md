# antigravity-nasdd

Automated CI/CD image build & rolling deployment of **Google Antigravity CLI (`agy`)** for QNAP NAS (`nasdd`).

## Features
- **Automated upstream tracking**: GitHub Actions polls the official `linux_amd64` release manifest every 2 hours, verifies `SHA-512`, runs a container smoke test, and publishes immutable version tags + `:latest` to GHCR.
- **Zero-exposure push CD**: Uses `tailscale/github-action@v4` (`tag:ci-deploy`) and a command-restricted SSH deploy key to trigger rolling updates on `nasdd` with automatic healthcheck verification and rollback on failure.
- **Mode 3 operation**: Keeps a persistent `tmux` session running `agy --remote-control` (accessible from `antigravity.google.com`) while allowing concurrent `docker exec -it antigravity agy` terminal sessions.
- **Persistent Google OAuth**: Shared headless session D-Bus + `gnome-keyring` backed by `/share/CACHEDEV4_DATA/DEV/antigravity/data/keyrings`, preserving login across container upgrades.

## Required GitHub Secrets
| Secret | Purpose |
| --- | --- |
| `TS_OAUTH_CLIENT_ID` | Tailscale OAuth Client ID (`Auth Keys: Write`, `tag:ci-deploy`) |
| `TS_OAUTH_SECRET` | Tailscale OAuth Client Secret |
| `NASDD_DEPLOY_SSH_KEY` | Dedicated Ed25519 private key locked to `deploy.sh` on `nasdd` |

## Common Operations on `nasdd`
```bash
# 1. First-time Google OAuth sign-in (only needed once)
/share/CACHEDEV1_DATA/.qpkg/container-station/bin/docker exec -it antigravity agy login --no-browser

# 2. Attach to the live Remote Control TUI session
/share/CACHEDEV1_DATA/.qpkg/container-station/bin/docker exec -it antigravity tmux attach -t remote-control

# 3. Start a separate interactive CLI session
/share/CACHEDEV1_DATA/.qpkg/container-station/bin/docker exec -it antigravity agy

# 4. Run a single headless prompt
/share/CACHEDEV1_DATA/.qpkg/container-station/bin/docker exec antigravity agy -p "Summarize git status"
```
