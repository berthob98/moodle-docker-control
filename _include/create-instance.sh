#!/bin/bash

###################################
### create Moodle instance wwwroot
###################################

# shellcheck source=instance-paths.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/instance-paths.sh"

MOODLE_GIT_REPO_DEFAULT="${MOODLE_GIT_REPO:-https://github.com/moodle/moodle.git}"

create_instance_usage() {
    cat <<EOF
Usage: ${SCRIPT_NAME} --create_root [-c <cluster>] [-v <version>] [-r <prefix>] [-g <git-url>]

Create a new Moodle instance directory under wwwrootbase:
  1. Clone Moodle from a git repository (default: ${MOODLE_GIT_REPO_DEFAULT})
  2. Copy config.docker-template.php from the moodle-docker repo (via pathtobin)

Path layout: {wwwrootbase}{custom_root_prefix}{versionname}_{cluster}

Options (with --create_root, all optional — missing values are asked interactively):
  -g <git-url>   Git repository URL (default: upstream moodle/moodle)
  -c <cluster>   Instance cluster (configured in _config/_localconfig.sh)
  -v <version>   Moodle version (e.g. 405, main, master)
  -r <prefix>    Custom root prefix between wwwrootbase and versionname (default: empty)
EOF
}

create_instance_resolve_git_repo() {
    local git_repo="$1"

    if [[ -n "$git_repo" ]]; then
        CREATE_INSTANCE_GIT_REPO=$git_repo
        return 0
    fi

    echo
    echo "Standard-Repository: ${MOODLE_GIT_REPO_DEFAULT}"
    read -r -p "Git-Repository URL [leer = Standard]: " git_repo
    if [[ -z "$git_repo" ]]; then
        git_repo=$MOODLE_GIT_REPO_DEFAULT
    fi
    CREATE_INSTANCE_GIT_REPO=$git_repo
}

# Prompt for git repo, version, cluster, and prefix when not passed on the command line.
create_instance_prompt_args() {
    local version="$1"
    local cluster="$2"
    local root_prefix="$3"
    local git_repo="$4"
    local suggested_prefix=""

    if [[ -z "$version" && -z "$cluster" && -z "$root_prefix" && -z "$git_repo" ]]; then
        print_header "Moodle-Instanz erstellen"
    fi

    create_instance_resolve_git_repo "$git_repo"
    suggested_prefix=$(instance_suggested_root_prefix_from_repo "$CREATE_INSTANCE_GIT_REPO" "$MOODLE_GIT_REPO_DEFAULT")

    if [[ -n "$suggested_prefix" ]]; then
        echo "Vorgeschlagener custom root prefix (aus Git-URL): ${suggested_prefix}"
    fi

    if [[ -z "$version" ]]; then
        prompt_from_array "Moodle-Versionen" version versions ""
    fi

    if [[ -z "$cluster" ]]; then
        prompt_from_array "Cluster" cluster clusters "plugins"
    fi

    if [[ -z "$root_prefix" ]]; then
        prompt_custom_root_prefix "$suggested_prefix"
        root_prefix=$custom_root_prefix
    elif ! instance_validate_custom_root_prefix "$root_prefix"; then
        print_error "Ungültiger custom root prefix: Pfadtrenner sind nicht erlaubt."
        exit 1
    fi

    CREATE_INSTANCE_VERSION=$version
    CREATE_INSTANCE_CLUSTER=$cluster
    CREATE_INSTANCE_CUSTOM_ROOT_PREFIX=$root_prefix
}

# Map tool version label to a Moodle git branch on github.com/moodle/moodle.
create_instance_git_branch() {
    local version="$1"

    case "$version" in
        main|master)
            CREATE_INSTANCE_GIT_BRANCH=main
            ;;
        *)
            if [[ "$version" =~ ^[0-9]+$ ]]; then
                CREATE_INSTANCE_GIT_BRANCH="MOODLE_${version}_STABLE"
            else
                CREATE_INSTANCE_GIT_BRANCH=$version
            fi
            ;;
    esac
}

create_instance_paths() {
    local version="$1"
    local cluster="$2"
    local root_prefix="${3:-}"

    CREATE_INSTANCE_VERSIONNAME=$(instance_versionname_from_version "$version")
    CREATE_INSTANCE_PATH=$(instance_build_wwwroot_path "$wwwrootbase" "$root_prefix" "$CREATE_INSTANCE_VERSIONNAME" "$cluster")
    CREATE_INSTANCE_SUFFIX="${root_prefix}${CREATE_INSTANCE_VERSIONNAME}_${cluster}"
}

create_instance_has_moodle_code() {
    instance_wwwroot_has_moodle_code "$CREATE_INSTANCE_PATH"
}

create_instance_clone_moodle() {
    local branch="$1"
    local git_repo="${CREATE_INSTANCE_GIT_REPO:-$MOODLE_GIT_REPO_DEFAULT}"

    if ! command -v git >/dev/null 2>&1; then
        echo "Fehler: git ist nicht installiert oder nicht im PATH." >&2
        echo "  Installieren Sie git, um Moodle-Quellcode zu klonen." >&2
        return 1
    fi

    if create_instance_has_moodle_code; then
        echo "Moodle-Code:   bereits vorhanden (kein erneutes Klonen)"
        CREATE_INSTANCE_CLONED=false
        return 0
    fi

    if [[ -d "$CREATE_INSTANCE_PATH" ]]; then
        if [[ -n "$(ls -A "$CREATE_INSTANCE_PATH" 2>/dev/null)" ]]; then
            echo "Fehler: Zielverzeichnis ist nicht leer und enthält keinen erkennbaren Moodle-Code:" >&2
            echo "  $CREATE_INSTANCE_PATH" >&2
            return 1
        fi
        rmdir "$CREATE_INSTANCE_PATH" 2>/dev/null || {
            echo "Fehler: Leeres Verzeichnis konnte nicht entfernt werden: $CREATE_INSTANCE_PATH" >&2
            return 1
        }
    fi

    echo "Moodle-Code:   klone Branch ${branch} von ${git_repo} ..."
    if ! git clone --branch "$branch" --depth 1 --single-branch "$git_repo" "$CREATE_INSTANCE_PATH" 2>&1; then
        echo "Fehler: git clone fehlgeschlagen (Branch: ${branch})." >&2
        echo "  Prüfen Sie Netzwerk, Branch-Namen und Schreibrechte." >&2
        echo "  Repository: ${git_repo}" >&2
        return 1
    fi

    echo "Moodle-Code:   geklont (Branch ${branch})"
    CREATE_INSTANCE_CLONED=true
    return 0
}

create_instance_install_config() {
    local moodle_docker_dir="$1"
    local config_template="${moodle_docker_dir}/config.docker-template.php"
    local config_target="${CREATE_INSTANCE_PATH}/config.php"

    if [[ ! -f "$config_template" ]]; then
        echo "Fehler: config.docker-template.php nicht gefunden: $config_template" >&2
        echo "  moodle-docker-Verzeichnis (über pathtobin): $(dirname "$(dirname "$pathtobin")")" >&2
        return 1
    fi

    if [[ -f "$config_target" ]] && [[ "${CREATE_INSTANCE_CLONED:-false}" != true ]]; then
        echo "config.php:    existierte bereits (nicht überschrieben)"
        return 0
    fi

    if ! cp "$config_template" "$config_target" 2>/dev/null; then
        echo "Fehler: config.php konnte nicht erstellt werden: $config_target" >&2
        return 1
    fi

    echo "config.php:    aus moodle-docker-Vorlage kopiert"
    echo "               cp config.docker-template.php \$MOODLE_DOCKER_WWWROOT/config.php"
    return 0
}

create_moodle_instance() {
    local version="$1"
    local cluster="$2"
    local root_prefix="${3:-}"
    local git_repo="${4:-}"
    local moodle_docker_dir
    local suggested_prefix=""

    CREATE_INSTANCE_CLONED=false

    if [[ -z "$version" || -z "$cluster" || -z "$git_repo" ]]; then
        if ! declare -f prompt_from_array >/dev/null 2>&1; then
            echo "Fehler: Interaktive Abfrage nicht verfügbar (fehlende Optionen)." >&2
            create_instance_usage >&2
            return 1
        fi
        create_instance_prompt_args "$version" "$cluster" "$root_prefix" "$git_repo"
        version=$CREATE_INSTANCE_VERSION
        cluster=$CREATE_INSTANCE_CLUSTER
        root_prefix=$CREATE_INSTANCE_CUSTOM_ROOT_PREFIX
        git_repo=$CREATE_INSTANCE_GIT_REPO
    else
        CREATE_INSTANCE_GIT_REPO=$git_repo
        if [[ -z "$root_prefix" ]]; then
            suggested_prefix=$(instance_suggested_root_prefix_from_repo "$git_repo" "$MOODLE_GIT_REPO_DEFAULT")
            if [[ -n "$suggested_prefix" ]]; then
                root_prefix=$suggested_prefix
            fi
        fi
    fi

    if ! instance_validate_custom_root_prefix "$root_prefix"; then
        echo "Fehler: Ungültiger custom root prefix (keine Pfadtrenner)." >&2
        return 1
    fi

    if ! array_contains_element "$version" "${versions[@]}"; then
        echo "Fehler: Ungültige Version: $version" >&2
        echo "Verfügbare Versionen: ${versions[*]}" >&2
        return 1
    fi

    if ! array_contains_element "$cluster" "${clusters[@]}"; then
        echo "Fehler: Ungültiger Cluster: $cluster" >&2
        echo "Verfügbare Cluster: ${clusters[*]}" >&2
        return 1
    fi

    create_instance_paths "$version" "$cluster" "$root_prefix"
    create_instance_git_branch "$version"

    if ! _setup_ensure_wwwroot_parent "$wwwrootbase"; then
        return 1
    fi

    moodle_docker_dir=$(dirname "$(dirname "$pathtobin")")
    if [[ "$moodle_docker_dir" != /* ]]; then
        moodle_docker_dir="$(cd "$(dirname "$pathtobin")/.." && pwd)"
    fi

    if [[ ! -d "$moodle_docker_dir" ]]; then
        echo "Fehler: moodle-docker-Verzeichnis nicht gefunden: $moodle_docker_dir" >&2
        echo "  Prüfen Sie pathtobin in _config/_localconfig.sh" >&2
        return 1
    fi

    if ! create_instance_clone_moodle "$CREATE_INSTANCE_GIT_BRANCH"; then
        return 1
    fi

    if ! create_instance_install_config "$moodle_docker_dir"; then
        return 1
    fi

    echo
    echo "Instanz:      ${CREATE_INSTANCE_SUFFIX}"
    if [[ -n "$root_prefix" ]]; then
        echo "Root prefix:  ${root_prefix}"
    fi
    echo "Version:      ${version}"
    echo "Git-Repo:     ${CREATE_INSTANCE_GIT_REPO}"
    echo "Git-Branch:   ${CREATE_INSTANCE_GIT_BRANCH}"
    echo "Cluster:      ${cluster}"
    echo "Pfad:         ${CREATE_INSTANCE_PATH}"
    echo
    return 0
}
