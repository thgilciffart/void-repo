#!/bin/sh
# publish.sh DIR KEY: adds/updates *.xbps in DIR into DIR/x86_64-repodata,
# signs the repository index, and signs each *.xbps file present in DIR.
# If DIR already contains x86_64-repodata, unchanged packages in the index
# are preserved without needing their .xbps files on disk.
set -e
cd "$1"
xbps-rindex -fa ./*.xbps
xbps-rindex --privkey "$2" --sign --signedby "thgilciffart void-repo" "$PWD"
rm -f ./*.xbps.sig2
xbps-rindex --privkey "$2" --sign-pkg ./*.xbps
