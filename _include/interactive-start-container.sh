#!/bin/bash

###################################
### container-start mode (shared session core)
###################################

# shellcheck source=interactive-actions.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/interactive-actions.sh"

interactive_start_container_mode() {
    interactive_load_session_dependencies
    interactive_run_dirname_session
}
