# void-repo

Signed x86_64 (glibc) Void Linux packages built daily from upstream releases via `xbps-src`.

## Packages

- `netbird`, `netbird-ui` - NetBird client, runit service, and GUI
- `genoma` - Genoma Wayland shell
- `wallpix` - Colour-managed Wayland wallpaper daemon and crop renderer
- `ly` - Ly TUI display manager + runit service
- `helium-loft` - Helium browser fork with spaces and vertical sidebar
- `bitwarden` - Bitwarden desktop password manager (OSS build)
- `font-maple-mono`, `font-maple-mono-nf` - Maple Mono font (standard + Nerd Font)
- `proton-vpn-gtk-app`, `proton-vpn-cli`, `proton-vpn-daemon` - Proton VPN with native Stealth (ProTun). Templates live in [proton-vpn-void](https://github.com/thgilciffart2/proton-vpn-void).

## Usage

Add the repo:

```sh
echo 'repository=https://github.com/thgilciffart2/void-repo/releases/latest/download' | sudo tee /etc/xbps.d/20-void-repo.conf
```

Key fingerprint: `83:88:16:d5:0e:20:88:bd:23:d1:56:8b:68:76:3b:cb`

Install what you need:

```sh
# NetBird
sudo xbps-install -S netbird netbird-ui
sudo ln -s /etc/sv/netbird /var/service/

# Proton VPN (Stealth is enabled by default)
sudo xbps-install -S proton-vpn-gtk-app proton-vpn-cli
sudo ln -s /etc/sv/elogind /var/service/
sudo sv restart NetworkManager

# Genoma + wallpix
sudo xbps-install -S genoma wallpix

# Ly display manager
sudo xbps-install -S ly
sudo ln -s /etc/sv/ly /var/service/

# Helium Loft / Bitwarden / Maple Mono
sudo xbps-install -S helium-loft bitwarden font-maple-mono font-maple-mono-nf
```

`proton-vpn-daemon` is only needed for app split tunneling (`sudo ln -s /etc/sv/proton-vpn-daemon /var/service/`).

## Local-only templates

- `font-sf-pro` - Apple SF Pro fonts (`restricted=yes`, not published to GitHub Releases). Build locally with `xbps-src` and `XBPS_ALLOW_RESTRICTED=yes` in `void-packages/etc/conf`.
