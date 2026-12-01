#!/usr/bin/env bash
set -euo pipefail

if (( $# < 4 )) || [[ "$3" != -- ]] || ! [[ "$2" =~ ^[1-9][0-9]{3,4}$ ]] || (( $2 < 1024 || $2 > 65515 )); then
  printf '사용법: %s <로컬 AWS Emulator 이미지> <포트> -- <명령> [인자...]\n' "$0" >&2
  exit 2
fi

image=$1
port=$2
shift 3
umask 077
scratch=$(mktemp -d "${TMPDIR:-/tmp}/pulsemetry-emulator.XXXXXX")
scratch=$(cd "$scratch" && pwd -P)
container=''
cleanup() {
  if [[ -n "$container" ]]; then
    docker stop "$container" >/dev/null 2>&1 || true
  fi
  rm -rf -- "$scratch"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

range="$((port + 1))-$((port + 20))"
container=$(docker run --pull=never --detach --rm --user "$(id -u):$(id -g)" \
  --publish "127.0.0.1:$port:$port" --publish "127.0.0.1:$range:$range" \
  --env "EMULATOR_LISTENER_PORT_RANGE=$range" \
  --env "HOME=$scratch" --volume "$scratch:$scratch" \
  "$image" --bind 0.0.0.0 --port "$port" --auth on --telemetry off)

profile="$scratch/.aws/emulator/$port"
endpoint="https://127.0.0.1:$port"
ready=false
for ((attempt = 0; attempt < 30; attempt++)); do
  if [[ -r "$profile/ca.pem" && -r "$profile/emulator_credentials" ]] &&
    curl --noproxy '*' --silent --fail --max-time 1 --cacert "$profile/ca.pem" "$endpoint/__admin/health" >/dev/null; then
    ready=true
    break
  fi
  sleep 1
done
if [[ "$ready" != true ]]; then
  printf 'AWS Emulator가 루프백 HTTPS 요청에 응답하지 않습니다.\n' >&2
  exit 1
fi

emulator_env=(
  "PATH=$PATH" "HOME=$scratch" "TMPDIR=$scratch"
  "AWS_CONFIG_FILE=$profile/config" "AWS_SHARED_CREDENTIALS_FILE=$profile/emulator_credentials"
  "AWS_ENDPOINT_URL=$endpoint" "AWS_CA_BUNDLE=$profile/ca.pem"
  'AWS_EC2_METADATA_DISABLED=true' 'AWS_DEFAULT_REGION=ap-northeast-2' 'AWS_REGION=ap-northeast-2'
  'AWS_PAGER=' 'AWS_MAX_ATTEMPTS=2'
  "TF_VAR_emulator_endpoint=$endpoint" 'TF_IN_AUTOMATION=true' 'TF_CLI_CONFIG_FILE=/dev/null'
  "TF_DATA_DIR=$scratch/terraform" "PULSEMETRY_EMULATOR_TMP=$scratch"
)
account=$(env -i "${emulator_env[@]}" aws sts get-caller-identity --query Account --output text)
if [[ "$account" != 000000000000 ]]; then
  printf '에뮬레이터 테스트 계정 확인에 실패했습니다.\n' >&2
  exit 1
fi
env -i "${emulator_env[@]}" "$@"
