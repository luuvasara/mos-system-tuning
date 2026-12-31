#!/bin/sh
# Runs the checks and tests in containers:  ./test.sh
# No test touches a real ZFS: all of them use a made-up /proc, /sys and /boot.
# BUILD_HOST=user@host runs it there over SSH; BUILD_WRAP goes before docker, ex. "flock -w 3600 /tmp/build.lock".
set -eu
cd "$(dirname "$0")"
node=node:22-bookworm-slim@sha256:c88745c2d38bc82ba20d2bdfdb18423b1d2b8968dbcfc6dbae140044ed14b31e
debian=debian:bookworm-slim
limits="--memory=1500m --memory-swap=1500m"
on() { # a command, here or on the build host
	if [ -n "${BUILD_HOST:-}" ]; then ssh "$BUILD_HOST" "${BUILD_WRAP:-} $1"; else sh -c "${BUILD_WRAP:-} $1"; fi
}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

image=mos-system-tuning-test
printf 'FROM %s\nRUN apt-get update -qq && apt-get install -qq -y --no-install-recommends jq kmod shellcheck\n' "$debian" >"$tmp/Dockerfile"
on "docker build -q $limits -t $image -" <"$tmp/Dockerfile" >/dev/null

# Each archive is made first: in a pipe a failed tar would go unnoticed.
tar -cf "$tmp/src.tar" bin test functions maintainer.json plugins page/plugin.config.js build.sh test.sh
on "docker run --rm -i $limits $image sh -euc 'mkdir /w; cd /w; tar x
		shellcheck -S warning bin/tuning functions build.sh test.sh test/run.sh
		for f in maintainer.json plugins/*.json; do jq -e . \$f >/dev/null; done
		bash test/run.sh'" <"$tmp/src.tar"

# The page's own logic.
tar -cf "$tmp/page.tar" plugins page/package.json page/plugin.config.js page/vite.config.js page/src page/test
on "docker run --rm -i $limits $node sh -euc 'mkdir /w; cd /w; tar x; node --test page/test/*.test.js'" <"$tmp/page.tar"
