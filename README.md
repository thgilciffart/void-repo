# void-repo

Signed `x86_64` glibc Void Linux package repository. Browse packages and install notes at **[thgilciffart2.github.io/void-repo](https://thgilciffart2.github.io/void-repo/)**.

```sh
echo 'repository=https://github.com/thgilciffart2/void-repo/releases/latest/download' \
  | sudo tee /etc/xbps.d/20-void-repo.conf
sudo xbps-install -S <package>
```

Signing key fingerprint: `83:88:16:d5:0e:20:88:bd:23:d1:56:8b:68:76:3b:cb`

Templates marked `restricted=yes` (`font-sf-pro`, `cider`) are local-only and must be built with `XBPS_ALLOW_RESTRICTED=yes`.
