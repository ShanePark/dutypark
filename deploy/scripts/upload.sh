#!/usr/bin/env bash
set -euo pipefail

export -n SSH_PRIVATE_KEY GH_TOKEN
[[ $GITHUB_SHA =~ ^[0-9a-f]{40}$ ]]

# Expand HOME on the deployment host, never on the Actions runner.
if [[ -z ${DUTYPARK_DEPLOY_ROOT:-} ]]; then
  remote_root='"${HOME:?}/services/dutypark"'
elif [[ $DUTYPARK_DEPLOY_ROOT =~ ^(/[a-zA-Z0-9_-][a-zA-Z0-9_.-]*)+$ ]]; then
  remote_root="'$DUTYPARK_DEPLOY_ROOT'"
else
  echo "::error::Invalid DUTYPARK_DEPLOY_ROOT" >&2
  exit 1
fi

check_main() {
  local head
  head=$(GH_TOKEN="$GH_TOKEN" gh api "repos/$GITHUB_REPOSITORY/git/ref/heads/main" --jq .object.sha)
  [[ $head =~ ^[0-9a-f]{40}$ ]] || { echo "Invalid main head" >&2; exit 1; }
  if [[ $head != "$GITHUB_SHA" ]]; then
    echo "Skipping superseded commit $GITHUB_SHA"
    exit 0
  fi
}
check_main

: "${SSH_PRIVATE_KEY:?Missing SSH_PRIVATE_KEY}"
: "${SSH_KNOWN_HOSTS:?Missing SSH_KNOWN_HOSTS}" "${SSH_IP:?}" "${SSH_PORT:?}" "${SSH_USER:?}"
known_hosts="$RUNNER_TEMP/deploy_known_hosts"
host_alias=dutypark-deploy
printf '%s\n' "$SSH_KNOWN_HOSTS" | awk -v host="$host_alias" '$1 == host' > "$known_hosts"
if ! ssh-keygen -l -f "$known_hosts" >/dev/null; then
  echo "::error::SSH_KNOWN_HOSTS must contain a verified key for $host_alias."
  exit 1
fi

agent_env="$(ssh-agent -s)"
eval "$agent_env"
trap 'ssh-agent -k >/dev/null' EXIT
printf '%s\n' "$SSH_PRIVATE_KEY" | ssh-add -q -
unset SSH_PRIVATE_KEY

target="$SSH_USER@$SSH_IP"
options=(-o StrictHostKeyChecking=yes -o "HostKeyAlias=$host_alias" -o "UserKnownHostsFile=$known_hosts"
         -o GlobalKnownHostsFile=/dev/null -o "Port=$SSH_PORT" -o BatchMode=yes -o ServerAliveInterval=20)
remote() {
  ssh "${options[@]}" -- "$target" "cd $remote_root && $1"
}

if [[ $1 == inspect ]]; then
  # The old single-app installation does not have these scripts yet.
  active=$(remote 'python3 -B -' < scripts/deploy/receive.py)
  [[ $active =~ ^[0-9a-f]{40}$ ]]
  echo "sha=$active" >> "$GITHUB_OUTPUT"
  exit 0
fi
[[ $1 == deploy && $2 =~ ^[0-9a-f]{40}$ ]]

stage=$(remote 'mkdir -p releases && mktemp -d releases/.incoming-XXXXXXXXXX')
[[ $stage =~ ^releases/\.incoming-[[:alnum:]]{10}$ ]]
cleanup() {
  remote "rm -rf -- '$stage'" || true
  ssh-agent -k >/dev/null
}
trap cleanup EXIT
remote "umask 022 && tar -xf - -C '$stage'" < dutypark.tar
check_main
remote "umask 022 && python3 -B '$stage/scripts/deploy/receive.py' '$GITHUB_SHA' '$2'"
check_main
echo "deployed=true" >> "$GITHUB_OUTPUT"
