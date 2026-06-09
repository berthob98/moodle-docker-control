#!/bin/bash

###################################
### resolve pathtobin / wwwrootbase
###################################
# Source this immediately after _config/_localconfig.sh.
# Re-applies resolution when paths are relative (e.g. after moodle-docker-env.sh
# sources _localconfig.sh again).

_LOCALCONFIG_CONTROL_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

if [[ -n "${pathtobin:-}" && "$pathtobin" != /* ]]; then
    pathtobin="${_LOCALCONFIG_CONTROL_DIR}/${pathtobin}"
fi

if [[ -n "${wwwrootbase:-}" && "$wwwrootbase" != /* ]]; then
    wwwrootbase="${_LOCALCONFIG_CONTROL_DIR}/${wwwrootbase}"
fi

_LOCALCONFIG_PATHS_RESOLVED=1
unset _LOCALCONFIG_CONTROL_DIR
