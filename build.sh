#!/bin/sh
# Builds the plugin's .deb in containers; the same commit gives the same bytes.
#   ./build.sh
# BUILD_HOST=user@host builds there over SSH; BUILD_WRAP goes before docker.
# Writes dist/system-tuning-VERSION-1+mos-plugin_all.deb and its .md5.
set -eu
cd "$(dirname "$0")"
node=node:22-bookworm-slim@sha256:c88745c2d38bc82ba20d2bdfdb18423b1d2b8968dbcfc6dbae140044ed14b31e
debian=debian:bookworm-slim
limits="--memory=1500m --memory-swap=1500m"
# MOS reinstalls a plugin at boot only from a folder named by three numbers, and that
# name is the release tag: tag the release exactly as the version here.
version=$(sed -n "s/^ *version: '\([0-9]*\.[0-9]*\.[0-9]*\)',$/\1/p" page/plugin.config.js)
[ -n "$version" ] || { echo "page/plugin.config.js needs a version N.N.N" >&2; exit 1; }
epoch=${SOURCE_DATE_EPOCH:-$(git log -1 --format=%ct)}
# The name is chosen in page/plugin.config.js only; the package and the program take it from there.
name=$(sed -n "s/^ *name: '\([a-z0-9-]*\)',$/\1/p" page/plugin.config.js)
title=$(sed -n "s/^ *displayName: '\([A-Za-z0-9 ]*\)',$/\1/p" page/plugin.config.js)
[ -n "$name" ] && [ -n "$title" ] || { echo "page/plugin.config.js needs a name and a displayName" >&2; exit 1; }
mkdir -p dist
tmp=$(mktemp -d dist/build.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

on() { # a command, here or on the build host
	if [ -n "${BUILD_HOST:-}" ]; then ssh "$BUILD_HOST" "${BUILD_WRAP:-} $1"; else sh -c "${BUILD_WRAP:-} $1"; fi
}

# Each archive is made first: in a pipe a failed tar would go unnoticed.
tar -cf "$tmp/page-src.tar" plugins/system-tuning.json page/package.json page/package-lock.json page/plugin.config.js page/vite.config.js page/index.html page/src --transform='s,^images/system-tuning\.png$,page/public/icon.png,' images/system-tuning.png
on "docker run --rm -i $limits $node sh -euc 'mkdir /w; cd /w; tar x; cd page; npm ci --no-audit --no-fund >&2; npm run build >&2; tar c dist'" <"$tmp/page-src.tar" >"$tmp/page.tar"

deb=$name-$version-1+mos-plugin_all.deb
sed -e "s/^SLUG=.*/SLUG=$name/" -e "s/^TITLE=.*/TITLE='$title'/" bin/tuning >"$tmp/mos-$name"
tar -cf "$tmp/src.tar" LICENSE -C "$tmp" "mos-$name" page.tar
on "docker run --rm -i $limits -e N=$name -e V=$version -e E=$epoch -e D=$deb $debian sh -euc 'mkdir /w; cd /w; tar x
		mkdir -p root/DEBIAN root/usr/bin/plugins root/usr/share/doc/mos-\$N root/var/www/mos-plugins
		cp mos-\$N root/usr/bin/plugins/
		tar -xf page.tar; cp -R dist/\$N root/var/www/mos-plugins/
		cp LICENSE root/usr/share/doc/mos-\$N/copyright
		printf \"%s\\n\" \"Package: mos-\$N\" \"Version: \$V-1+mos-plugin\" \"Architecture: all\" \"Maintainer: luuvasara <dev@localhost>\" \"Description: System settings MOS has no page for, kept over restarts\" >root/DEBIAN/control
		find root -type d -exec chmod 755 {} +
		find root -type f -exec chmod 644 {} +
		chmod 755 root/usr/bin/plugins/mos-\$N
		find root -exec touch -h -d @\$E {} +
		SOURCE_DATE_EPOCH=\$E DPKG_DEB_THREADS_MAX=1 dpkg-deb --root-owner-group -Zxz --build root \$D >&2
		cat \$D'" <"$tmp/src.tar" >"$tmp/$deb"
# only a whole package goes to dist/
mv "$tmp/$deb" "dist/$deb"
(cd dist && md5sum "$deb" | awk '{print $1}' >"$deb.md5" && sha256sum "$deb")
