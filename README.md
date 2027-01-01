# void-repo

Signed `x86_64` (glibc) Void Linux packages built daily from upstream releases via `xbps-src`.

## Packages

Browse the full package index, versions, install commands, and runit service notes at:

**[thgilciffart2.github.io/void-repo](https://thgilciffart2.github.io/void-repo/)** ([`packages.json`](https://thgilciffart2.github.io/void-repo/packages.json))

## Usage

Add the repository:

```sh
echo 'repository=https://github.com/thgilciffart2/void-repo/releases/latest/download' | sudo tee /etc/xbps.d/20-void-repo.conf
```

Signing key fingerprint:

```
83:88:16:d5:0e:20:88:bd:23:d1:56:8b:68:76:3b:cb
```

Sync and install packages:

```sh
sudo xbps-install -S <package>
```

Local-only templates marked `restricted=yes` (e.g. `font-sf-pro`) are not published to GitHub Releases and must be built locally with `xbps-src` and `XBPS_ALLOW_RESTRICTED=yes`.
