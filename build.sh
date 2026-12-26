#!/bin/sh
# build.sh PACKAGE…: builds with Void's own tool, as the user `builder`, in a
# checkout of void-packages at the commit written in ./void-packages.
set -e
here=$(cd "$(dirname "$0")" && pwd); vp=${VOID_PACKAGES:-/void-packages}
if [ ! -x "$vp/xbps-src" ]; then
	git init -q "$vp"; cd "$vp"
	git fetch -q --depth 1 https://github.com/void-linux/void-packages "$(cat "$here/void-packages")"
	git checkout -q FETCH_HEAD
	./xbps-src -V >/dev/null 2>&1 || true
	# A namespace of its own needs none of the outer system's rights.
	{ echo XBPS_CHROOT_CMD=${CHROOT_CMD:-uchroot}; echo XBPS_ALLOW_RESTRICTED=no; } >> etc/conf
	./xbps-src binary-bootstrap
fi
cd "$vp"
for d in "$here"/srcpkgs/*; do rm -rf "srcpkgs/${d##*/}"; cp -a "$d" srcpkgs/; done
for p in "$@"; do ./xbps-src -j"$(nproc)" -Q pkg "$p"; done
