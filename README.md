# void-repo

Unsigned-upstream x86_64 glibc Void Linux packages built with `xbps-src`, signed, and published to GitHub Releases.

| Package | Description |
|---|---|
| `netbird` | NetBird WireGuard overlay client + runit service |
| `netbird-ui` | NetBird desktop app |
| `genoma` | Genoma Wayland shell toolkit |
| `proton-vpn-gtk-app` | Official Proton VPN GTK4 client (native Stealth via ProTun) |
| `proton-vpn-cli` | Official Proton VPN CLI |
| `python3-proton-vpn-api-core` | Proton VPN core library + `nm-protun-service` NetworkManager plugin |
| `python3-proton-core` | Proton API client library |
| `python3-proton-keyring-linux` | Proton Linux keyring backend |
| `proton-vpn-daemon` | Optional eBPF split-tunneling daemon + runit service |

Proton VPN templates are maintained in [proton-vpn-void](https://github.com/thgilciffart/proton-vpn-void).

## Setup

```sh
echo 'repository=https://github.com/thgilciffart/void-repo/releases/latest/download' | sudo tee /etc/xbps.d/20-void-repo.conf
```

Signing key fingerprint: `83:88:16:d5:0e:20:88:bd:23:d1:56:8b:68:76:3b:cb`.

### NetBird

```sh
sudo xbps-install -S netbird netbird-ui
sudo ln -s /etc/sv/netbird /var/service/
```

### Proton VPN (with Stealth)

```sh
sudo xbps-install -S proton-vpn-gtk-app proton-vpn-cli
sudo ln -s /etc/sv/elogind /var/service/
sudo sv restart NetworkManager
```

To expose the Stealth (`protun-tls`) protocol toggle independently of Proton's staged feature rollout:

```sh
PROTON_VPN_FEATURE_FLAG_ProTunV1=1 protonvpn-app
```

`proton-vpn-daemon` is optional (application split tunneling only; Stealth works without it).

## Layout

- `srcpkgs/`: `xbps-src` templates
- `void-packages`: pinned `void-linux/void-packages` commit
- `build.sh`, `update.sh`, `publish.sh`: build, version bump, sign/index
