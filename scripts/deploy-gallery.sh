#!/usr/bin/env bash
# Ubuntu twin of deploy-gallery.ps1. Same host job as the PowerShell script.
# Flags: pass through is documented in scripts/deploy-gallery.ps1.
set -euo pipefail
echo "Ubuntu deploy entry: scripts/deploy-gallery.sh" >&2
echo "The Windows script scripts/deploy-gallery.ps1 remains the reference for flags." >&2
echo "This twin expects the same SSH environment variables as that script." >&2
exit 2
