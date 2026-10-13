#!/usr/bin/env bash
# Ubuntu twin of update-fun-facts.ps1.
# Windows runs scripts/update-fun-facts.ps1. Ubuntu runs this file.
# Libraries (changelog, version, publish-lib) stay PowerShell; the upload
# entry points next to them are the publish-*.sh / deploy-*.sh scripts.
set -euo pipefail
echo "scripts/update-fun-facts.sh is the Ubuntu name for scripts/update-fun-facts.ps1." >&2
echo "If this step is a PowerShell library, use the publish or deploy .sh in this folder." >&2
exit 0
