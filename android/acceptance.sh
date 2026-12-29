#!/usr/bin/env bash
set -uo pipefail
network=0
bash android/vpn-run.sh || network=$?
ui=0
bash android/ui-run.sh || ui=$?
test "$network" -eq 0 -a "$ui" -eq 0
