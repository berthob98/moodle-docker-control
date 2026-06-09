#!/bin/bash

###################################
### moodle-docker-control directory discovery
###################################

control_dir_marker() {
    [[ -f "$1/_config/_localconfig.dist.sh" ]]
}

# Find repo root from the interactive script directory or common locations.
find_control_dir() {
    local script_dir="${1:-}"
    local search_dir

    if [[ -n "$script_dir" ]]; then
        search_dir=$(cd "$script_dir" 2>/dev/null && pwd)
        if [[ -n "$search_dir" ]] && control_dir_marker "$search_dir"; then
            echo "$search_dir"
            return 0
        fi
    fi

    local common_paths=(
        "$HOME/github/moodle-docker-control"
        "$HOME/moodle-docker-control"
        "/opt/moodle-docker-control"
    )

    for search_dir in "${common_paths[@]}"; do
        if control_dir_marker "$search_dir"; then
            echo "$search_dir"
            return 0
        fi
    done

    search_dir="$(pwd)"
    while [[ "$search_dir" != "/" ]]; do
        if control_dir_marker "$search_dir"; then
            echo "$search_dir"
            return 0
        fi
        search_dir=$(dirname "$search_dir")
    done

    echo ""
    return 1
}

# Resolve CONTROLDIR or exit with an error.
interactive_resolve_control_dir() {
    local bin_dir="$1"

    CONTROLDIR=$(find_control_dir "$(cd "${bin_dir}/.." 2>/dev/null && pwd)")

    if [[ -z "$CONTROLDIR" ]] || ! control_dir_marker "$CONTROLDIR"; then
        echo "Fehler: moodle-docker-control Verzeichnis nicht gefunden (_config/_localconfig.dist.sh fehlt)." >&2
        echo "Führen Sie das Skript aus dem Repository-Verzeichnis aus." >&2
        exit 1
    fi

    CONTROLDIR=$(cd "$CONTROLDIR" && pwd)
}
