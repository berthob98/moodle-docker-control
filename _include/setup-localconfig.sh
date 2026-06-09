#!/bin/bash

###################################
### first-run localconfig setup
###################################

# Expand leading ~ and normalize a path for display and storage.
_setup_expand_path() {
    local path
    path=$(eval echo "$1")
    if [[ -d "$path" ]]; then
        (cd "$path" && pwd)
    else
        echo "$path"
    fi
}

_setup_print_error() {
    echo -e "\033[1m\033[91m✗ $1\033[39m\033[0m" >&2
}

_setup_print_success() {
    echo -e "\033[1m\033[92m✓ $1\033[39m\033[0m"
}

_setup_print_info() {
    echo -e "\033[1m$1\033[0m"
}

# If path is inside control_dir, return a relative path (for portable config).
_setup_relative_to_control_dir() {
    local control_dir="$1"
    local path="$2"
    local normalized

    control_dir=$(cd "$control_dir" && pwd)

    if command -v realpath >/dev/null 2>&1; then
        normalized=$(realpath -m "$path")
    elif [[ -f "$path" ]]; then
        normalized=$(cd "$(dirname "$path")" && pwd)/$(basename "$path")
    elif [[ -d "${path%/}" ]]; then
        normalized=$(cd "${path%/}" && pwd)/
    else
        local parent="${path%/*}"
        if [[ -d "$parent" ]]; then
            normalized=$(cd "$parent" && pwd)/${path##*/}
        else
            echo "$path"
            return 0
        fi
    fi

    if [[ "$normalized" == "$control_dir/"* ]]; then
        echo "${normalized#"$control_dir"/}"
    else
        echo "$path"
    fi
}

# Ensure the parent directory for wwwroot instance paths exists.
_setup_ensure_wwwroot_parent() {
    local wwwrootbase="$1"
    local parent="${wwwrootbase%/}"

    if [[ -z "$parent" ]]; then
        _setup_print_error "wwwrootbase ist ungültig: $wwwrootbase"
        return 1
    fi

    parent=$(dirname "$parent")
    if [[ -z "$parent" || "$parent" == "." ]]; then
        return 0
    fi

    if [[ -d "$parent" ]]; then
        return 0
    fi

    if ! mkdir -p "$parent" 2>/dev/null; then
        _setup_print_error "Verzeichnis konnte nicht erstellt werden: $parent"
        echo "  Prüfen Sie Schreibrechte oder wählen Sie einen anderen wwwrootbase-Pfad." >&2
        return 1
    fi
    _setup_print_success "Verzeichnis erstellt: $parent"
    return 0
}

# Clone moodle-docker into $1/moodle-docker and create $1/moodle-sites.
# Sets _SETUP_PATHTOBIN and _SETUP_WWWROOTBASE on success.
_setup_bundled_directories() {
    local control_dir="$1"
    local repo_dir="${control_dir}/moodle-docker"
    local sites_dir="${control_dir}/moodle-sites"
    local compose_bin="${repo_dir}/bin/moodle-docker-compose"

    if ! command -v git >/dev/null 2>&1; then
        _setup_print_error "git ist nicht installiert oder nicht im PATH."
        echo "  Installieren Sie git, um moodle-docker automatisch zu laden, oder geben Sie einen bestehenden pathtobin an." >&2
        return 1
    fi

    if [[ ! -d "$control_dir" || ! -w "$control_dir" ]]; then
        _setup_print_error "Keine Schreibrechte im Tool-Verzeichnis: $control_dir"
        return 1
    fi

    if [[ -d "$repo_dir/.git" ]]; then
        _setup_print_info "moodle-docker ist bereits vorhanden: $repo_dir"
    elif [[ -e "$repo_dir" ]]; then
        _setup_print_error "Pfad existiert, ist aber kein moodle-docker Git-Repository: $repo_dir"
        echo "  Entfernen oder umbenennen Sie das Verzeichnis und starten Sie das Setup erneut." >&2
        return 1
    else
        _setup_print_info "Klone moodle-docker nach $repo_dir ..."
        if ! git clone https://github.com/moodlehq/moodle-docker.git "$repo_dir" 2>&1; then
            _setup_print_error "git clone fehlgeschlagen."
            echo "  Mögliche Ursachen: keine Netzwerkverbindung, fehlende Berechtigung, oder git-Fehler (siehe Ausgabe oben)." >&2
            return 1
        fi
        _setup_print_success "moodle-docker geklont."
    fi

    if [[ ! -f "$compose_bin" ]]; then
        _setup_print_error "moodle-docker-compose nicht gefunden: $compose_bin"
        echo "  Das Repository scheint unvollständig zu sein." >&2
        return 1
    fi

    if [[ ! -x "$compose_bin" ]]; then
        chmod +x "$compose_bin" 2>/dev/null || true
    fi

    if [[ -d "$sites_dir" ]]; then
        _setup_print_info "moodle-sites ist bereits vorhanden: $sites_dir"
    elif ! mkdir -p "$sites_dir" 2>/dev/null; then
        _setup_print_error "moodle-sites konnte nicht erstellt werden: $sites_dir"
        echo "  Prüfen Sie Schreibrechte im Tool-Verzeichnis." >&2
        return 1
    else
        _setup_print_success "moodle-sites erstellt: $sites_dir"
    fi

    _SETUP_PATHTOBIN="$compose_bin"
    _SETUP_WWWROOTBASE="${sites_dir}/moodle-docker-"
    return 0
}

# Write _config/_localconfig.sh from dist template.
_setup_write_localconfig() {
    local control_dir="$1"
    local pathtobin_val="$2"
    local wwwrootbase_val="$3"
    local dist="${control_dir}/_config/_localconfig.dist.sh"
    local target="${control_dir}/_config/_localconfig.sh"
    local line

    if [[ ! -f "$dist" ]]; then
        _setup_print_error "Vorlage nicht gefunden: $dist"
        return 1
    fi

    if [[ ! -d "${control_dir}/_config" ]]; then
        _setup_print_error "Config-Verzeichnis fehlt: ${control_dir}/_config"
        return 1
    fi

    if [[ -e "$target" ]]; then
        _setup_print_error "Datei existiert bereits: $target"
        return 1
    fi

    {
        while IFS= read -r line || [[ -n "$line" ]]; do
            case "$line" in
                pathtobin=*)
                    printf 'pathtobin=%q\n' "$pathtobin_val"
                    ;;
                wwwrootbase=*)
                    printf 'wwwrootbase=%q\n' "$wwwrootbase_val"
                    ;;
                *)
                    printf '%s\n' "$line"
                    ;;
            esac
        done < "$dist"
    } > "${target}.tmp" || {
        _setup_print_error "Konfigurationsdatei konnte nicht geschrieben werden."
        rm -f "${target}.tmp"
        return 1
    }

    if ! mv "${target}.tmp" "$target" 2>/dev/null; then
        _setup_print_error "Konfigurationsdatei konnte nicht nach $target verschoben werden."
        rm -f "${target}.tmp"
        echo "  Prüfen Sie Schreibrechte in ${control_dir}/_config/." >&2
        return 1
    fi

    _setup_print_success "Konfiguration gespeichert: $target"
    return 0
}

# Interactive creation of _config/_localconfig.sh when missing.
ensure_localconfig() {
    local control_dir="$1"
    local config_file="${control_dir}/_config/_localconfig.sh"
    local pathtobin_input wwwrootbase_input
    local pathtobin_val wwwrootbase_val
    local use_bundled=false

    if [[ -f "$config_file" ]]; then
        return 0
    fi

    echo
    _setup_print_info "=== Erstkonfiguration ==="
    echo
    echo "Es wurde keine _config/_localconfig.sh gefunden."
    echo
    echo "Geben Sie optional an:"
    echo "  - pathtobin: Pfad zu moodle-docker-compose (im moodle-docker Repository)"
    echo "  - wwwrootbase: Basisverzeichnis für Moodle-Instanzen (mit abschließendem Präfix, z. B. .../moodle-docker-)"
    echo
    echo "Wenn Sie diese Verzeichnisse noch nicht haben, lassen Sie beide Felder leer."
    echo "Dann werden moodle-docker in dieses Tool geklont und moodle-sites/ angelegt."
    echo

    read -r -p "pathtobin [leer = Standard]: " pathtobin_input
    read -r -p "wwwrootbase [leer = Standard]: " wwwrootbase_input

    if [[ -z "$pathtobin_input" && -z "$wwwrootbase_input" ]]; then
        use_bundled=true
    elif [[ -z "$pathtobin_input" || -z "$wwwrootbase_input" ]]; then
        _setup_print_error "Bitte beide Felder ausfüllen oder beide leer lassen für das Standard-Setup."
        return 1
    fi

    if [[ "$use_bundled" == true ]]; then
        if ! _setup_bundled_directories "$control_dir"; then
            return 1
        fi
        pathtobin_val="$_SETUP_PATHTOBIN"
        wwwrootbase_val="$_SETUP_WWWROOTBASE"
    else
        pathtobin_val=$(_setup_expand_path "$pathtobin_input")
        wwwrootbase_val=$(_setup_expand_path "$wwwrootbase_input")

        if [[ ! -f "$pathtobin_val" ]]; then
            _setup_print_error "moodle-docker-compose nicht gefunden: $pathtobin_val"
            return 1
        fi

        if ! _setup_ensure_wwwroot_parent "$wwwrootbase_val"; then
            return 1
        fi
    fi

    pathtobin_val=$(_setup_relative_to_control_dir "$control_dir" "$pathtobin_val")
    wwwrootbase_val=$(_setup_relative_to_control_dir "$control_dir" "$wwwrootbase_val")

    if ! _setup_write_localconfig "$control_dir" "$pathtobin_val" "$wwwrootbase_val"; then
        return 1
    fi

    echo
    echo "pathtobin:   $pathtobin_val (relativ zum Tool-Verzeichnis, falls unterhalb)"
    echo "wwwrootbase: $wwwrootbase_val (relativ zum Tool-Verzeichnis, falls unterhalb)"
    echo
    return 0
}
