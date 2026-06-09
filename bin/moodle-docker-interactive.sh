#!/bin/bash

###################################
### ensure bash
###################################

if [[ -z "$BASH_VERSION" ]]; then
    exec bash "$0" "$@"
fi

INTERACTIVE_BIN_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SCRIPT_NAME=$(basename "$0")

###################################
### CLI and control directory
###################################

# shellcheck source=../_include/interactive-cli.sh
source "$INTERACTIVE_BIN_DIR/../_include/interactive-cli.sh"
parse_interactive_args "$@"

# shellcheck source=../_include/control-dir.sh
source "$INTERACTIVE_BIN_DIR/../_include/control-dir.sh"
interactive_resolve_control_dir "$INTERACTIVE_BIN_DIR"

# shellcheck source=../_include/setup-localconfig.sh
source "$CONTROLDIR/_include/setup-localconfig.sh"
if ! ensure_localconfig "$CONTROLDIR"; then
    echo "Erstkonfiguration abgebrochen." >&2
    exit 1
fi

interactive_handle_mode

###################################
### default mode: docker setup flow
###################################

# shellcheck source=../_include/interactive-run.sh
source "$CONTROLDIR/_include/interactive-run.sh"
interactive_run_default_mode
