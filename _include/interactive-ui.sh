#!/bin/bash

###################################
### interactive UI helpers
###################################

# shellcheck source=output-format.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/output-format.sh"

print_header() {
    echo
    if _ui_color_enabled; then
        echo -e "\033[36m==========================================\033[0m"
        echo -e "\033[1m\033[36m$1\033[0m"
        echo -e "\033[36m==========================================\033[0m"
    else
        echo "=========================================="
        echo "$1"
        echo "=========================================="
    fi
    echo
}

print_success() {
    if _ui_color_enabled; then
        echo -e "\033[1m\033[92m✓ $1\033[39m\033[0m"
    else
        echo "✓ $1"
    fi
}

print_error() {
    if _ui_color_enabled; then
        echo -e "\033[1m\033[91m✗ $1\033[39m\033[0m"
    else
        echo "✗ $1"
    fi
}

print_info() {
    if _ui_color_enabled; then
        echo -e "\033[1m$1\033[0m"
    else
        echo "$1"
    fi
}

# Prompt for a value from a named array variable.
# Usage: prompt_from_array "Label" varname array_name [default]
# Empty default means the field is required.
prompt_from_array() {
    local label="$1"
    local varname="$2"
    local array_name="$3"
    local default="${4:-}"
    local -n choices=$array_name
    local input

    echo
    echo "Verfügbare ${label}: ${choices[*]}"
    if [[ -n "$default" ]]; then
        read -p "${label} eingeben [Standard: $default]: " input
        if [[ -z "$input" ]]; then
            printf -v "$varname" '%s' "$default"
            return 0
        fi
    else
        read -p "${label} eingeben: " input
        if [[ -z "$input" ]]; then
            print_error "${label} ist erforderlich"
            exit 1
        fi
    fi

    if ! array_contains_element "$input" "${choices[@]}"; then
        print_error "Ungültige ${label}: $input"
        echo "Verfügbare ${label}: ${choices[*]}"
        exit 1
    fi
    printf -v "$varname" '%s' "$input"
}

# Warn when no wwwroots exist yet; allow the user to continue or exit.
ensure_wwwroots_exist_or_continue() {
    local count
    local wwwrootbase_normalized="$wwwrootbase"
    local sites_dir dir_prefix

    count=$(instance_count_wwwroots "$wwwrootbase")

    if [[ "$count" -gt 0 ]]; then
        return 0
    fi

    if [[ "$wwwrootbase_normalized" != */ ]]; then
        wwwrootbase_normalized="${wwwrootbase_normalized}/"
    fi

    sites_dir=$(dirname "$wwwrootbase_normalized")
    dir_prefix=$(basename "${wwwrootbase_normalized%/}")

    echo
    print_info "Keine Moodle-Instanzen (wwwroots) gefunden."
    echo
    echo "Instanz-Verzeichnis (wwwrootbase): ${sites_dir}/"
    echo
    echo "Legen Sie zuerst mindestens eine Instanz an mit:"
    echo "  ${SCRIPT_NAME:-moodle-docker-interactive.sh} --create_root"
    echo
    read -r -p "Trotzdem fortfahren? (j/n): " continue_without_wwwroots
    if [[ ! "$continue_without_wwwroots" =~ ^[jJyY]$ ]]; then
        echo "Abgebrochen."
        exit 0
    fi
    echo
    return 0
}

# After list_moodle_instances / instance_collect_wwwroots: prompt for a DIRNAME and set
# version, cluster, and custom_root_prefix from the directory name.
prompt_select_wwwroot_dirname() {
    local input dir dirname_part prefix suffix

    if [[ ${#INSTANCE_WWWROOT_DIRS[@]} -eq 0 ]]; then
        print_error "Keine Moodle-Instanzen (wwwroots) gefunden."
        echo "Legen Sie zuerst eine Instanz an mit: ${SCRIPT_NAME:-moodle-docker-interactive.sh} --create_root"
        exit 1
    fi

    if ! prefix=$(instance_wwwroot_dir_prefix); then
        print_error "wwwrootbase ist nicht gesetzt."
        exit 1
    fi

    echo
    while true; do
        read -r -p "DIRNAME der Instanz eingeben: " input
        if [[ -z "$input" ]]; then
            print_error "DIRNAME ist erforderlich"
            continue
        fi

        for dir in "${INSTANCE_WWWROOT_DIRS[@]}"; do
            dirname_part=$(basename "$dir")
            if [[ "$dirname_part" != "$input" ]]; then
                continue
            fi

            suffix="${dirname_part#"$prefix"}"
            if ! instance_parse_dir_suffix "$suffix"; then
                print_error "DIRNAME konnte nicht ausgewertet werden: $input"
                exit 1
            fi

            custom_root_prefix="$INSTANCE_PARSED_CUSTOM_ROOT_PREFIX"
            version="$INSTANCE_PARSED_VERSION"
            cluster="$INSTANCE_PARSED_CLUSTER"
            selected_wwwroot_dirname="$dirname_part"
            return 0
        done

        print_error "Unbekannter DIRNAME: $input"
        echo "Verfügbare DIRNAMEs:"
        for dir in "${INSTANCE_WWWROOT_DIRS[@]}"; do
            echo "  $(basename "$dir")"
        done
        echo
    done
}

source_moodle_docker_env() {
    local root_prefix_args=()

    cd "$CONTROLDIR" || exit 1

    if [[ -n "${custom_root_prefix:-}" ]]; then
        root_prefix_args=(-r "$custom_root_prefix")
    fi

    # shellcheck disable=SC1091
    if ! source "$CONTROLDIR/bin/moodle-docker-env.sh" -c "$cluster" -v "$version" -p "$php" -d "$database" -s "$browser" "${root_prefix_args[@]}"; then
        return 1
    fi
    webserver_url="http://${bindto}:${webport}/"
    return 0
}

# Verbose callbacks for for_each_instance_container (service, container_name, [reason]).
_instance_verbose_stopped() {
    print_success "Container gestoppt: $2"
}

_instance_verbose_stop_failed() {
    print_error "Fehler beim Stoppen: $2"
}

_instance_verbose_removed() {
    print_success "Container entfernt: $2"
}

_instance_verbose_remove_failed() {
    print_error "Fehler beim Entfernen: $2"
}

_instance_verbose_started() {
    print_success "Container gestartet: $2"
}

_instance_verbose_start_failed() {
    if [[ "${3:-}" == "missing" ]]; then
        print_error "Container nicht gefunden: $2"
    else
        print_error "Fehler beim Starten: $2"
    fi
}

_instance_verbose_status_running() {
    echo -e "$2\t${DOCKER_RUNNING_STATUS[$2]}"
}

_instance_verbose_status_stopped() {
    echo "$2 - nicht laufend"
}
