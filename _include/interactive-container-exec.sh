#!/bin/bash

###################################
### container-exec mode (shared session core)
###################################

# shellcheck source=interactive-actions.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/interactive-actions.sh"

interactive_container_exec_mode() {
    interactive_load_session_dependencies
    interactive_run_container_exec_session
}
