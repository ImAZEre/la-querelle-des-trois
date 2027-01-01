#!/usr/bin/env bash
# Lance le jeu depuis les sources, sur la NVIDIA s'il y en a une.
set -euo pipefail
cd "$(dirname "$0")"
# shellcheck source=scripts/nvidia_prime.sh
source ./scripts/nvidia_prime.sh
exec godot --path . "$@"
