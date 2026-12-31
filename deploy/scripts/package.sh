#!/usr/bin/env bash
set -euo pipefail

archive=${1:?Usage: package.sh path/to/dutypark.tar}
jars=(backend/build/libs/*.jar)
[[ ${#jars[@]} == 1 && -f ${jars[0]} ]] || { echo "Expected one boot JAR" >&2; exit 1; }
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
mkdir -p "$stage/build/libs" "$stage/scripts/deploy"
cp "${jars[0]}" "$stage/build/libs/dutypark.jar"

# Keep the host layout stable and include only runtime files from the checkout.
tools=(scripts/deploy/{deploy,bootstrap,receive,cleanup,cleanup_images,cleanup_web}.py)
for tool in "${tools[@]}"; do
    cp "deploy/scripts/${tool##*/}" "$stage/$tool"
done
COPYFILE_DISABLE=1 tar -cf "$archive" -C backend Dockerfile .dockerignore \
    -C "$PWD/deploy" docker-compose{.app,.deploy}.yml \
    -C "$stage" "${tools[@]}" \
    -C "$PWD/deploy" data/{nginx.deploy.conf,legacy-oauth.conf,prometheus/prometheus.deploy.yml} \
    -C "$PWD/frontend" dist -C "$stage" build
