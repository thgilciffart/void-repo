#!/bin/sh
# publish.sh DIR KEY: signs the packages in DIR and their index.
set -e
cd "$1"
xbps-rindex -a ./*.xbps
xbps-rindex --privkey "$2" --sign --signedby "thgilciffart void-repo" "$PWD"
xbps-rindex --privkey "$2" --sign-pkg ./*.xbps
