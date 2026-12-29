#!/bin/bash
# release: publish one version with scripts/ship.sh. hq product runs this only after the maintainer approved it.
set -euo pipefail
version="${HQ_VAR_VERSION:?set the version with --var version=X.Y.Z}"
# --yes: this function has no input, and the approval replaces the question of ship.sh.
./scripts/ship.sh --publish --yes --version "$version" || {
  echo "The release stopped. Next step: read the last lines above; ship.sh tells which steps are done" >&2
  exit 1
}
