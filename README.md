# void-repo

Packages for Void Linux (x86_64, glibc) that Void does not have:

| Package | |
|---|---|
| `netbird` | [NetBird](https://netbird.io/), with a runit service |
| `netbird-ui` | its desktop app |
| `genoma` | [Genoma](https://github.com/AkusenArcade/Genoma), a Wayland shell toolkit |

They are built from source on GitHub with Void's own `xbps-src`, signed, and
put into the latest release. New versions are looked for once a day. This is
not a part of Void: do not ask Void about these packages.

## Use

```sh
echo 'repository=https://github.com/thgilciffart/void-repo/releases/latest/download' | sudo tee /etc/xbps.d/20-void-repo.conf
sudo xbps-install -S netbird netbird-ui
sudo ln -s /etc/sv/netbird /var/service/
```

The first time, `xbps-install` asks whether to trust the key. Its fingerprint is
`83:88:16:d5:0e:20:88:bd:23:d1:56:8b:68:76:3b:cb`.

## Change

- `srcpkgs/`: the build files, as in [void-packages](https://github.com/void-linux/void-packages)
- `void-packages`: the commit of it they are built with
- `build.sh`, `update.sh`, `publish.sh`: build, look for new versions, sign

The NetBird template is after [oreo639's](https://github.com/void-linux/void-packages/pull/61274).
Each program has its own licence; the build files are under Void's (BSD-2-Clause).
