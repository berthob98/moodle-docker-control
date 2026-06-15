#!/bin/bash

###################################
### default interactive run mode
###################################

# shellcheck source=interactive-actions.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/interactive-actions.sh"

interactive_run_default_mode() {
    interactive_load_session_dependencies
    interactive_run_default_session
}
