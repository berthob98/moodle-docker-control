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
    echo "  ${SCRIPT_NAME:-moodle-docker-interactive.sh} root-create"
    echo
    read -r -p "Trotzdem fortfahren? (j/n): " continue_without_wwwroots
    if [[ ! "$continue_without_wwwroots" =~ ^[jJyY]$ ]]; then
        echo "Abgebrochen."
        exit 0
    fi
    echo
    return 0
}

# After instance_collect_wwwroots: show a table and let the user pick by number.
prompt_select_wwwroot_dirname() {
    local dir dirname_part prefix suffix choice

    if [[ ${#INSTANCE_WWWROOT_DIRS[@]} -eq 0 ]]; then
        print_error "Keine Moodle-Instanzen (wwwroots) gefunden."
        echo "Legen Sie zuerst eine Instanz an mit: ${SCRIPT_NAME:-moodle-docker-interactive.sh} root-create"
        exit 1
    fi

    if ! prefix=$(instance_wwwroot_dir_prefix); then
        print_error "wwwrootbase ist nicht gesetzt."
        exit 1
    fi

    echo
    print_info "WWW root auswählen"
    print_wwwroot_selection_table

    while true; do
        read -r -p "Nummer auswählen: " choice
        if [[ -z "$choice" ]]; then
            print_error "Nummer ist erforderlich"
            continue
        fi
        if [[ ! "$choice" =~ ^[0-9]+$ ]] || (( choice < 1 || choice > ${#INSTANCE_WWWROOT_DIRS[@]} )); then
            print_error "Ungültige Auswahl: $choice"
            continue
        fi

        dir="${INSTANCE_WWWROOT_DIRS[$((choice - 1))]}"
        dirname_part=$(basename "$dir")
        suffix="${dirname_part#"$prefix"}"
        if ! instance_parse_dir_suffix "$suffix"; then
            print_error "DIRNAME konnte nicht ausgewertet werden: $dirname_part"
            exit 1
        fi

        custom_root_prefix="$INSTANCE_PARSED_CUSTOM_ROOT_PREFIX"
        version="$INSTANCE_PARSED_VERSION"
        cluster="$INSTANCE_PARSED_CLUSTER"
        selected_wwwroot_dirname="$dirname_part"
        return 0
    done
}

source_moodle_docker_env() {
    local root_prefix_args=()
    local browser_val="${browser:-$browsers_default}"

    cd "$CONTROLDIR" || exit 1

    if [[ -n "${custom_root_prefix:-}" ]]; then
        root_prefix_args=(-r "$custom_root_prefix")
    fi

    # shellcheck disable=SC1091
    if ! source "$CONTROLDIR/bin/moodle-docker-env.sh" -c "$cluster" -v "$version" -p "$php" -d "$database" -s "$browser_val" "${root_prefix_args[@]}"; then
        return 1
    fi
    webserver_url="http://${bindto}:${webport}/"
    return 0
}

# Re-export compose env and verify wwwroot before docker compose / init (do_env may be false).
interactive_ensure_compose_environment() {
    if [[ -z "${version:-}" || -z "${cluster:-}" ]]; then
        print_error "Instanz-Konfiguration unvollständig (version/cluster fehlt)."
        exit 1
    fi

    if ! source_moodle_docker_env; then
        print_error "Fehler beim Setzen der Umgebungsvariablen"
        exit 1
    fi

    if [[ -z "${MOODLE_DOCKER_WWWROOT:-}" ]]; then
        print_error "MOODLE_DOCKER_WWWROOT ist nicht gesetzt."
        exit 1
    fi

    if [[ ! -d "$MOODLE_DOCKER_WWWROOT" ]]; then
        print_error "WWW root Verzeichnis fehlt: $MOODLE_DOCKER_WWWROOT"
        echo "  Prüfen Sie wwwrootbase in _config/_localconfig.sh oder legen Sie die Instanz mit root-create an." >&2
        exit 1
    fi

    return 0
}

# Read one environment variable from the running webserver container.
_instance_webserver_env() {
    local var="$1"
    local webserver

    webserver=$(instance_container_name webserver)
    docker exec "$webserver" printenv "$var" 2>/dev/null
}

# Print a copy-paste shell command to connect to the instance database.
interactive_print_db_connect_command() {
    local webserver dbtype dbuser dbpass dbname db_host db_port password_q cmd

    interactive_ensure_compose_environment

    webserver=$(instance_container_name webserver)
    docker_refresh_name_caches
    if ! container_in_list "$webserver" "${DOCKER_RUNNING_NAMES[@]}"; then
        print_error "Webserver-Container läuft nicht: $webserver"
        return 1
    fi

    dbtype=$(_instance_webserver_env MOODLE_DOCKER_DBTYPE)
    dbuser=$(_instance_webserver_env MOODLE_DOCKER_DBUSER)
    dbpass=$(_instance_webserver_env MOODLE_DOCKER_DBPASS)
    dbname=$(_instance_webserver_env MOODLE_DOCKER_DBNAME)

    if [[ -z "$dbtype" || -z "$dbuser" || -z "$dbpass" || -z "$dbname" ]]; then
        print_error "Datenbank-Konfiguration im Webserver-Container nicht vollständig."
        return 1
    fi

    if [[ -z "${MOODLE_DOCKER_DB_PORT:-}" ]]; then
        print_error "MOODLE_DOCKER_DB_PORT ist nicht gesetzt."
        return 1
    fi

    db_host="${MOODLE_DOCKER_DB_PORT%:*}"
    db_port="${MOODLE_DOCKER_DB_PORT#*:}"
    password_q=$(printf '%q' "$dbpass")

    case "$dbtype" in
        pgsql)
            cmd="PGPASSWORD=${password_q} psql -h ${db_host} -p ${db_port} -U ${dbuser} -d ${dbname}"
            ;;
        mysql|mariadb)
            cmd="mysql -h ${db_host} -P ${db_port} -u ${dbuser} -p${password_q} ${dbname}"
            ;;
        *)
            print_error "Kein Verbindungsbefehl für DB-Typ: ${dbtype}"
            echo "  Host: ${db_host}:${db_port}"
            echo "  User: ${dbuser}"
            echo "  DB:   ${dbname}"
            return 1
            ;;
    esac

    echo
    print_info "Datenbankverbindung (${dbtype})"
    echo "  Host: ${db_host}:${db_port}"
    echo "  User: ${dbuser}"
    echo "  DB:   ${dbname}"
    echo
    print_info "Befehl zum Kopieren:"
    echo "$cmd"
    return 0
}

# Run Behat tests in the webserver container with the given tags (BEHAT_TAGS).
interactive_run_behat_tests() {
    local webserver public_prefix behat_script exec_args tags

    interactive_ensure_compose_environment

    tags="${BEHAT_TAGS:-}"
    if [[ -z "$tags" ]]; then
        print_error "Behat-Tags fehlen."
        return 1
    fi

    webserver=$(instance_container_name webserver)
    docker_refresh_name_caches
    if ! container_in_list "$webserver" "${DOCKER_RUNNING_NAMES[@]}"; then
        print_error "Webserver-Container läuft nicht: $webserver"
        return 1
    fi

    detect_moodle_public_prefix
    public_prefix="${PUBLICPREFIX:-}"
    behat_script="${public_prefix}admin/tool/behat/cli/run.php"

    echo
    print_info "Behat-Tests ausführen"
    echo "  Container: $webserver"
    echo "  Tags:      $tags"
    echo
    print_info "Befehl:"
    echo "docker exec -it $webserver php $behat_script --tags=${tags}"
    echo

    exec_args=(-i)
    if [[ -t 0 && -t 1 ]]; then
        exec_args=(-it)
    fi

    docker exec "${exec_args[@]}" "$webserver" php "$behat_script" --tags="$tags"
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
