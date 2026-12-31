#!/usr/bin/env bash
set -euo pipefail

archive=${1:?Usage: package.sh path/to/dutypark.tar}
jars=(build/libs/*.jar)
[[ ${#jars[@]} == 1 && -f ${jars[0]} ]] || { echo "Expected one boot JAR" >&2; exit 1; }
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
mkdir -p "$stage/build/libs"
cp "${jars[0]}" "$stage/build/libs/dutypark.jar"

# Keep a positive list. In particular, never ship the checkout's .env or data directory.
COPYFILE_DISABLE=1 tar -cf "$archive" Dockerfile .dockerignore docker-compose{.app,.deploy}.yml \
    scripts/deploy/{deploy,bootstrap,receive,cleanup,cleanup_images,cleanup_web}.py \
    data/{nginx.deploy.conf,legacy-oauth.conf,prometheus/prometheus.deploy.yml} \
    -C frontend dist -C "$stage" build
