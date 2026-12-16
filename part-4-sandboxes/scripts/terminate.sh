#!/usr/bin/env bash
# terminate.sh: delete the playground at once. The root CA stays.
set -euo pipefail
# shellcheck source=lib.sh
# shellcheck source-path=SCRIPTDIR
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

cd "${PG_ROOT}"

section "🐳" "Docker Compose: delete the containers and the volumes"
docker compose down -v --timeout 0

section "🧹" "Files: delete runtime/ and the demo folder"
rm -rf "${PG_RUNTIME}"
demo_home_rm

section "✅" "Terminated in ${SECONDS} s. The root CA stays"
