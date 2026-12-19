#!/bin/sh
set -eu
PORTS=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
exec /bin/bash "$PORTS/BalatroDual/launch.sh"
