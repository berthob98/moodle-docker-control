#!/bin/bash

###################################
### instance wwwroot path helpers
###################################

# Optional prefix between wwwrootbase and versionname (not stored in _localconfig).
# Must not contain path separators.
instance_validate_custom_root_prefix() {
    local prefix="$1"

    if [[ -z "$prefix" ]]; then
        return 0
    fi

    if [[ "$prefix" == */* ]] || [[ "$prefix" == *"\\"* ]]; then
        return 1
    fi

    return 0
}

instance_versionname_from_version() {
    local version="$1"

    if [[ "$version" == 'master' ]]; then
        echo "master"
    else
        echo "stable${version}"
    fi
}

# True when path looks like a Moodle wwwroot (code or docker config present).
instance_wwwroot_has_moodle_code() {
    local path="${1%/}"

    [[ -d "$path" ]] || return 1

    [[ -f "${path}/version.php" ]] \
        || [[ -f "${path}/lib/setup.php" ]] \
        || [[ -d "${path}/public" && -f "${path}/public/index.php" ]] \
        || [[ -f "${path}/config.php" ]]
}

# ${wwwrootbase}${custom_root_prefix}${versionname}_${cluster}
instance_build_wwwroot_path() {
    local wwwrootbase="$1"
    local custom_root_prefix="$2"
    local versionname="$3"
    local cluster="$4"

    printf '%s%s%s_%s' "$wwwrootbase" "$custom_root_prefix" "$versionname" "$cluster"
}

# Number of instance directories under wwwrootbase (0 if moodle-sites/parent missing).
instance_count_wwwroots() {
    local wwwrootbase_local="$1"
    local sites_dir prefix dir
    local count=0

    if [[ -z "$wwwrootbase_local" ]]; then
        echo 0
        return 0
    fi

    if [[ "$wwwrootbase_local" != */ ]]; then
        wwwrootbase_local="${wwwrootbase_local}/"
    fi

    sites_dir=$(dirname "$wwwrootbase_local")
    prefix=$(basename "${wwwrootbase_local%/}")

    if [[ ! -d "$sites_dir" ]]; then
        echo 0
        return 0
    fi

    shopt -s nullglob
    for dir in "${sites_dir}/${prefix}"*; do
        [[ -d "$dir" ]] && ((count++)) || true
    done
    shopt -u nullglob

    echo "$count"
}

# Basename prefix of instance directories (e.g. moodle-docker- from wwwrootbase).
instance_wwwroot_dir_prefix() {
    local base="$wwwrootbase"

    if [[ -z "$base" ]]; then
        return 1
    fi

    if [[ "$base" != */ ]]; then
        base="${base}/"
    fi

    basename "${base%/}"
}

# Moodle version label from versionname (master | stable405 | stablemain).
instance_version_from_versionname() {
    local versionname="$1"

    if [[ "$versionname" == "master" ]]; then
        echo "master"
    elif [[ "$versionname" =~ ^stable(.+)$ ]]; then
        echo "${BASH_REMATCH[1]}"
    else
        echo "$versionname"
    fi
}

# Parse directory suffix into custom_root_prefix, versionname, cluster, and version.
# Suffix form: [{custom_root_prefix}]{versionname}_{cluster}
# Requires clusters[] from _localconfig. Sets INSTANCE_PARSED_* on success.
instance_parse_dir_suffix() {
    local suffix="$1"
    local c before_cluster

    INSTANCE_PARSED_CUSTOM_ROOT_PREFIX=""
    INSTANCE_PARSED_VERSIONNAME=""
    INSTANCE_PARSED_CLUSTER=""
    INSTANCE_PARSED_VERSION=""

    for c in "${clusters[@]}"; do
        if [[ "$suffix" != *_"$c" ]]; then
            continue
        fi

        before_cluster="${suffix%_"$c"}"
        if [[ -z "$before_cluster" ]]; then
            continue
        fi

        INSTANCE_PARSED_CLUSTER="$c"

        if [[ "$before_cluster" =~ ^(master|stable[0-9]+|stablemain)$ ]]; then
            INSTANCE_PARSED_VERSIONNAME="$before_cluster"
            INSTANCE_PARSED_CUSTOM_ROOT_PREFIX=""
        elif [[ "$before_cluster" =~ ^(.+)(master|stable[0-9]+|stablemain)$ ]]; then
            INSTANCE_PARSED_CUSTOM_ROOT_PREFIX="${BASH_REMATCH[1]}"
            INSTANCE_PARSED_VERSIONNAME="${BASH_REMATCH[2]}"
        else
            return 1
        fi

        INSTANCE_PARSED_VERSION="$(instance_version_from_versionname "$INSTANCE_PARSED_VERSIONNAME")"
        return 0
    done

    return 1
}

# Populate INSTANCE_WWWROOT_DIRS with absolute paths (sorted). Returns 1 if wwwrootbase unset.
instance_collect_wwwroots() {
    local sites_dir prefix dir
    local wwwrootbase_local="$wwwrootbase"

    INSTANCE_WWWROOT_DIRS=()

    if [[ -z "$wwwrootbase_local" ]]; then
        return 1
    fi

    if [[ "$wwwrootbase_local" != */ ]]; then
        wwwrootbase_local="${wwwrootbase_local}/"
    fi

    sites_dir=$(dirname "$wwwrootbase_local")
    prefix=$(basename "${wwwrootbase_local%/}")

    if [[ ! -d "$sites_dir" ]]; then
        return 0
    fi

    shopt -s nullglob
    for dir in "${sites_dir}/${prefix}"*; do
        [[ -d "$dir" ]] || continue
        INSTANCE_WWWROOT_DIRS+=("$(cd "$dir" && pwd)")
    done
    shopt -u nullglob

    if [[ ${#INSTANCE_WWWROOT_DIRS[@]} -gt 0 ]]; then
        IFS=$'\n' INSTANCE_WWWROOT_DIRS=($(printf '%s\n' "${INSTANCE_WWWROOT_DIRS[@]}" | sort))
        unset IFS
    fi

    return 0
}

# Value for the PREFIX column in root-list.
instance_list_prefix_display() {
    local custom_root_prefix="$1"

    if [[ -n "$custom_root_prefix" ]]; then
        echo "$custom_root_prefix"
    else
        echo "-"
    fi
}

# Extract organisation/user segment from a git remote URL (.../<org>/<repo>.git).
instance_git_org_from_url() {
    local url="$1"
    local normalized path org repo

    if [[ -z "$url" ]]; then
        return 1
    fi

    normalized="${url%.git}"
    normalized="${normalized%/}"

    if [[ "$normalized" =~ @[^:]+:(.+)$ ]]; then
        path="${BASH_REMATCH[1]}"
    elif [[ "$normalized" == *://* ]]; then
        normalized="${normalized#*://}"
        path="${normalized#*/}"
    else
        path="$normalized"
    fi

    path="${path#/}"
    repo=$(basename "$path")
    org=$(basename "$(dirname "$path")")

    if [[ -z "$repo" || -z "$org" || "$org" == "." || "$org" == "$repo" ]]; then
        return 1
    fi

    printf '%s' "$org"
    return 0
}

# Parse compose instance name into version, cluster, database, php, and optional custom_root_prefix.
instance_parse_instancename() {
    local name="$1"
    local body remainder php_compact p db

    custom_root_prefix=""
    version=""
    cluster=""
    database=""
    php=""

    if [[ -z "${instancenamebase:-}" ]] || [[ "$name" != "${instancenamebase}"* ]]; then
        return 1
    fi

    body="${name#"${instancenamebase}"}"
    if [[ ! "$body" =~ ^(.+)_php([0-9]+)$ ]]; then
        return 1
    fi

    remainder="${BASH_REMATCH[1]}"
    php_compact="${BASH_REMATCH[2]}"

    for p in "${phps[@]}"; do
        if [[ "${p//.}" == "$php_compact" ]]; then
            php="$p"
            break
        fi
    done
    [[ -n "$php" ]] || return 1

    for db in "${databases[@]}"; do
        if [[ "$remainder" == *_"$db" ]]; then
            database="$db"
            remainder="${remainder%_"$db"}"
            break
        fi
    done
    [[ -n "$database" ]] || return 1

    if ! instance_parse_dir_suffix "$remainder"; then
        return 1
    fi

    custom_root_prefix="$INSTANCE_PARSED_CUSTOM_ROOT_PREFIX"
    version="$INSTANCE_PARSED_VERSION"
    cluster="$INSTANCE_PARSED_CLUSTER"
    return 0
}

# Sets version, cluster, database, php, and custom_root_prefix for a compose instance name.
instance_resolve_session_from_instancename() {
    local target_instancename="$1"
    local dir dirname_part prefix suffix

    if ! instance_parse_instancename "$target_instancename"; then
        return 1
    fi

    if [[ -n "$custom_root_prefix" ]]; then
        return 0
    fi

    if ! instance_collect_wwwroots; then
        return 0
    fi

    if ! prefix=$(instance_wwwroot_dir_prefix); then
        return 0
    fi

    for dir in "${INSTANCE_WWWROOT_DIRS[@]}"; do
        dirname_part=$(basename "$dir")
        suffix="${dirname_part#"$prefix"}"
        if ! instance_parse_dir_suffix "$suffix"; then
            continue
        fi
        if [[ "$INSTANCE_PARSED_VERSION" == "$version" && "$INSTANCE_PARSED_CLUSTER" == "$cluster" ]]; then
            custom_root_prefix="$INSTANCE_PARSED_CUSTOM_ROOT_PREFIX"
            return 0
        fi
    done

    return 0
}

# Suggest {org}- as custom_root_prefix when a non-default git remote is used.
instance_suggested_root_prefix_from_repo() {
    local repo="$1"
    local default_repo="$2"
    local org

    if [[ -z "$repo" || "$repo" == "$default_repo" ]]; then
        echo ""
        return 0
    fi

    if ! org=$(instance_git_org_from_url "$repo"); then
        echo ""
        return 0
    fi

    printf '%s-' "${org}"
}

# Prompt for optional custom_root_prefix (requires interactive-ui helpers for errors).
# Optional argument: default value to prefill (e.g. org- from a custom git remote).
prompt_custom_root_prefix() {
    local default_prefix="${1:-}"
    local input
    local prompt_text="Custom root prefix (optional, leer = keiner)"

    echo
    if [[ -n "$default_prefix" ]]; then
        prompt_text="Custom root prefix [Standard: ${default_prefix}]"
    fi

    read -r -p "${prompt_text}: " input
    if [[ -z "$input" && -n "$default_prefix" ]]; then
        input=$default_prefix
    fi

    if ! instance_validate_custom_root_prefix "$input"; then
        print_error "Ungültiger custom root prefix: Pfadtrenner sind nicht erlaubt."
        exit 1
    fi
    custom_root_prefix=$input
}
