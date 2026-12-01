#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/pulsemetry-terraform-test.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT

export TF_IN_AUTOMATION=true TF_CLI_CONFIG_FILE=/dev/null AWS_EC2_METADATA_DISABLED=true
export TF_PLUGIN_CACHE_DIR="$scratch/plugins"
mkdir -p "$TF_PLUGIN_CACHE_DIR"

terraform fmt -check -recursive terraform/aws
node --import tsx --test terraform/aws/perf/package.test.ts
node --import tsx terraform/aws/perf/package.ts \
  --account 000000000000 --environment-id perf-proj348 \
  --profile profiles/perf/strimzi-fixed-v1.json --asset-bucket pulsemetry-proj348-perf-assets \
  --output-dir "$scratch/perf-bundle"

init_options=(-backend=false -input=false -lockfile=readonly -no-color)
if [[ -n "${PULSEMETRY_TF_PLUGIN_DIR:-}" ]]; then
  init_options+=("-plugin-dir=$PULSEMETRY_TF_PLUGIN_DIR")
fi
for root in cicd dev prod perf; do
  export TF_DATA_DIR="$scratch/$root"
  terraform -chdir="terraform/aws/$root" init "${init_options[@]}"
  terraform -chdir="terraform/aws/$root" validate -no-color
  test_inputs=()
  if [[ "$root" == perf ]]; then
    test_inputs+=("-var=bundle_dir=$scratch/perf-bundle" "-var=asset_bucket=pulsemetry-proj348-perf-assets")
  fi
  terraform -chdir="terraform/aws/$root" test -no-color ${test_inputs[@]+"${test_inputs[@]}"}
done
