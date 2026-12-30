#!/usr/bin/env nix-shell
#!nix-shell -i bash -p common-updater-scripts curl jq

set -euo pipefail

github() {
  curl -fsSL ${GITHUB_TOKEN:+-H "Authorization: Bearer $GITHUB_TOKEN"} "$1"
}

tag=$(github https://api.github.com/repos/anomalyco/blood/releases/latest | jq -er .tag_name)

update-source-version blood "${tag#v}"

# The release that compiles this one, with its hashes, as pinned by upstream.
github "https://raw.githubusercontent.com/anomalyco/blood/$tag/.github/release/seed.json" |
  jq -e . >"$(dirname "${BASH_SOURCE[0]}")/seed.json.new"
mv "$(dirname "${BASH_SOURCE[0]}")/seed.json"{.new,}
