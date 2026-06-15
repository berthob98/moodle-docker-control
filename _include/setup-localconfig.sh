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

_SETUP_PATH_MARKER='# moodle-docker-control: ensure ~/.local/bin on PATH'
_SETUP_COMMAND_NAME=moodle-docker-control

# Default user-local directory for the PATH command wrapper.
_setup_path_install_bin_dir() {
    echo "${HOME}/.local/bin"
}

# Return shell rc files to update (bash and zsh, existing or inferred from $SHELL).
_setup_path_shell_rc_files() {
    local -a files=()

    [[ -f "${HOME}/.bashrc" ]] && files+=("${HOME}/.bashrc")
    [[ -f "${HOME}/.zshrc" ]] && files+=("${HOME}/.zshrc")

    if [[ ${#files[@]} -eq 0 ]]; then
        case "${SHELL##*/}" in
            zsh) files+=("${HOME}/.zshrc") ;;
            *) files+=("${HOME}/.bashrc") ;;
        esac
    fi

    printf '%s\n' "${files[@]}"
}

# Append PATH export to a shell rc file when missing (idempotent).
_setup_path_ensure_in_shell_rc() {
    local rc_file="$1"
    local bin_dir="$2"

    if [[ -z "$rc_file" || -z "$bin_dir" ]]; then
        return 1
    fi

    if [[ -f "$rc_file" ]] && grep -Fq "$_SETUP_PATH_MARKER" "$rc_file" 2>/dev/null; then
        return 0
    fi

    if [[ -f "$rc_file" ]] && grep -Fq "${bin_dir}" "$rc_file" 2>/dev/null; then
        return 0
    fi

    if ! mkdir -p "$(dirname "$rc_file")" 2>/dev/null; then
        _setup_print_error "Shell-Konfiguration konnte nicht vorbereitet werden: $(dirname "$rc_file")"
        return 1
    fi

    {
        echo
        echo "$_SETUP_PATH_MARKER"
        cat <<EOF
case ":\$PATH:" in
    *":${bin_dir}:"*) ;;
    *) export PATH="${bin_dir}:\$PATH" ;;
esac
EOF
    } >> "$rc_file" || {
        _setup_print_error "Shell-Konfiguration konnte nicht geschrieben werden: $rc_file"
        return 1
    }

    _setup_print_success "PATH in $(basename "$rc_file") ergänzt"
    return 0
}

# Write a wrapper that execs the interactive script via an absolute path.
_setup_path_write_command_wrapper() {
    local bin_dir="$1"
    local control_dir="$2"
    local command_name="${3:-$_SETUP_COMMAND_NAME}"
    local wrapper_path="${bin_dir}/${command_name}"
    local control_dir_abs interactive_script_abs

    control_dir_abs=$(cd "$control_dir" && pwd)
    interactive_script_abs="${control_dir_abs}/bin/moodle-docker-interactive.sh"

    if [[ ! -f "$interactive_script_abs" ]]; then
        _setup_print_error "Interaktives Skript nicht gefunden: $interactive_script_abs"
        return 1
    fi

    if ! mkdir -p "$bin_dir" 2>/dev/null; then
        _setup_print_error "Installationsverzeichnis konnte nicht erstellt werden: $bin_dir"
        return 1
    fi

    {
        echo '#!/usr/bin/env bash'
        printf 'exec %q "$@"\n' "$interactive_script_abs"
    } > "${wrapper_path}.tmp"

    if ! chmod +x "${wrapper_path}.tmp" 2>/dev/null || ! mv "${wrapper_path}.tmp" "$wrapper_path" 2>/dev/null; then
        rm -f "${wrapper_path}.tmp"
        _setup_print_error "Befehl konnte nicht installiert werden: $wrapper_path"
        return 1
    fi

    _setup_print_success "Befehl installiert: $wrapper_path"
    return 0
}

# Install moodle-docker-control on PATH (wrapper + shell rc updates).
_setup_run_path_install() {
    local control_dir="$1"
    local bin_dir_input="${2:-}"
    local bin_dir rc_file rc_failed=false

    echo
    _setup_print_info "=== Befehl auf PATH installieren ==="
    echo
    echo "Installiert \"$_SETUP_COMMAND_NAME\" als Wrapper und ergänzt PATH in ~/.bashrc und/oder ~/.zshrc."
    echo "  Standard-Ziel: $(_setup_path_install_bin_dir)/$_SETUP_COMMAND_NAME"
    echo

    if [[ -z "$bin_dir_input" ]]; then
        read -r -p "Zielverzeichnis [$(_setup_path_install_bin_dir)]: " bin_dir_input
    fi

    if [[ -z "$bin_dir_input" ]]; then
        bin_dir=$(_setup_path_install_bin_dir)
    else
        bin_dir=$(_setup_expand_path "$bin_dir_input")
    fi

    if ! _setup_path_write_command_wrapper "$bin_dir" "$control_dir"; then
        return 1
    fi

    while IFS= read -r rc_file; do
        [[ -z "$rc_file" ]] && continue
        if ! _setup_path_ensure_in_shell_rc "$rc_file" "$bin_dir"; then
            rc_failed=true
        fi
    done < <(_setup_path_shell_rc_files)

    if [[ "$rc_failed" == true ]]; then
        echo "  Fügen Sie manuell hinzu: export PATH=\"${bin_dir}:\$PATH\"" >&2
        return 1
    fi

    echo
    echo "Starten Sie die Shell neu oder führen Sie aus:"
    while IFS= read -r rc_file; do
        [[ -z "$rc_file" ]] && continue
        echo "  source $(printf '%q' "$rc_file")"
    done < <(_setup_path_shell_rc_files)
    echo
    echo "Danach: $_SETUP_COMMAND_NAME"
    echo
    return 0
}

# Offer to install moodle-docker-control on PATH during first-run setup.
_setup_offer_path_install() {
    local control_dir="$1"
    local answer

    echo
    _setup_print_info "=== Befehl installieren (optional) ==="
    echo
    echo "Sie können den interaktiven Befehl als \"$_SETUP_COMMAND_NAME\" installieren,"
    echo "damit Sie das Tool von überall aufrufen können (unabhängig vom Installationsort)."
    echo
    echo "  Ziel: $(_setup_path_install_bin_dir)/$_SETUP_COMMAND_NAME"
    echo "  PATH wird bei Bedarf in ~/.bashrc und/oder ~/.zshrc ergänzt."
    echo

    read -r -p "Befehl installieren? [j/N]: " answer
    case "$answer" in
        j|J|y|Y|ja|Ja|yes|Yes)
            _setup_run_path_install "$control_dir"
            ;;
        *)
            echo "Installation übersprungen."
            return 0
            ;;
    esac
}

_SETUP_COMPLETION_MARKER='# moodle-docker-control: zsh completions fpath'

# Default user-local directory for bash tab completion.
_setup_completion_bash_dir_default() {
    echo "${HOME}/.local/share/bash-completion/completions"
}

# Default user-local directory for zsh tab completion.
_setup_completion_zsh_dir_default() {
    echo "${HOME}/.local/share/zsh/site-functions"
}

# Write a completion file from a template with the control directory substituted.
_setup_completion_install_file() {
    local template="$1"
    local dest="$2"
    local control_dir="$3"
    local control_dir_abs content dest_dir

    if [[ ! -f "$template" ]]; then
        _setup_print_error "Completion-Vorlage nicht gefunden: $template"
        return 1
    fi

    control_dir_abs=$(cd "$control_dir" && pwd)
    dest_dir=$(dirname "$dest")

    if ! mkdir -p "$dest_dir" 2>/dev/null; then
        _setup_print_error "Completion-Verzeichnis konnte nicht erstellt werden: $dest_dir"
        return 1
    fi

    content=$(<"$template")
    content="${content//__MDC_CONTROL_DIR__/$control_dir_abs}"

    printf '%s\n' "$content" > "${dest}.tmp" || {
        _setup_print_error "Completion-Datei konnte nicht geschrieben werden: $dest"
        rm -f "${dest}.tmp"
        return 1
    }

    if ! mv "${dest}.tmp" "$dest" 2>/dev/null; then
        rm -f "${dest}.tmp"
        _setup_print_error "Completion-Datei konnte nicht installiert werden: $dest"
        return 1
    fi

    _setup_print_success "Completion installiert: $dest"
    return 0
}

# Ensure the zsh completion directory is on fpath in a shell rc file (idempotent).
_setup_zsh_ensure_fpath_in_shell_rc() {
    local rc_file="$1"
    local zsh_dir="$2"

    if [[ -z "$rc_file" || -z "$zsh_dir" ]]; then
        return 1
    fi

    if [[ -f "$rc_file" ]] && grep -Fq "$_SETUP_COMPLETION_MARKER" "$rc_file" 2>/dev/null; then
        return 0
    fi

    if [[ -f "$rc_file" ]] && grep -Fq "fpath=(\"${zsh_dir}\"" "$rc_file" 2>/dev/null; then
        return 0
    fi

    if ! mkdir -p "$(dirname "$rc_file")" 2>/dev/null; then
        _setup_print_error "Shell-Konfiguration konnte nicht vorbereitet werden: $(dirname "$rc_file")"
        return 1
    fi

    {
        echo
        echo "$_SETUP_COMPLETION_MARKER"
        printf 'fpath=(%q $fpath)\n' "$zsh_dir"
    } >> "$rc_file" || {
        _setup_print_error "Zsh-fpath konnte nicht in $(basename "$rc_file") ergänzt werden."
        return 1
    }

    _setup_print_success "Zsh-fpath in $(basename "$rc_file") ergänzt"
    return 0
}

# Install bash and zsh tab completion for moodle-docker-control.
_setup_run_completion_install() {
    local control_dir="$1"
    local bash_dir_input="${2:-}"
    local zsh_dir_input="${3:-}"
    local bash_dir_default zsh_dir_default
    local bash_dir zsh_dir rc_file rc_failed=false
    local bash_template="${control_dir}/completions/bash/moodle-docker-control"
    local zsh_template="${control_dir}/completions/zsh/_moodle-docker-control"
    local bash_dest zsh_dest

    bash_dir_default=$(_setup_completion_bash_dir_default)
    zsh_dir_default=$(_setup_completion_zsh_dir_default)

    echo
    _setup_print_info "=== Shell-Vervollständigung installieren ==="
    echo
    echo "Installiert Tab-Vervollständigung für \"$_SETUP_COMMAND_NAME\"."
    echo
    echo "  Bash: ${bash_dir_default}/$_SETUP_COMMAND_NAME"
    echo "  Zsh:  ${zsh_dir_default}/_$_SETUP_COMMAND_NAME"
    echo

    if [[ -z "$bash_dir_input" ]]; then
        read -r -p "Bash-Zielverzeichnis [${bash_dir_default}]: " bash_dir_input
    fi
    if [[ -z "$zsh_dir_input" ]]; then
        read -r -p "Zsh-Zielverzeichnis [${zsh_dir_default}]: " zsh_dir_input
    fi

    if [[ -z "$bash_dir_input" ]]; then
        bash_dir="$bash_dir_default"
    else
        bash_dir=$(_setup_expand_path "$bash_dir_input")
    fi

    if [[ -z "$zsh_dir_input" ]]; then
        zsh_dir="$zsh_dir_default"
    else
        zsh_dir=$(_setup_expand_path "$zsh_dir_input")
    fi

    bash_dest="${bash_dir}/${_SETUP_COMMAND_NAME}"
    zsh_dest="${zsh_dir}/_${_SETUP_COMMAND_NAME}"

    if ! _setup_completion_install_file "$bash_template" "$bash_dest" "$control_dir"; then
        return 1
    fi

    if ! _setup_completion_install_file "$zsh_template" "$zsh_dest" "$control_dir"; then
        return 1
    fi

    while IFS= read -r rc_file; do
        [[ -z "$rc_file" ]] && continue
        [[ "$rc_file" != *zshrc ]] && continue
        if ! _setup_zsh_ensure_fpath_in_shell_rc "$rc_file" "$zsh_dir"; then
            rc_failed=true
        fi
    done < <(_setup_path_shell_rc_files)

    echo
    echo "Starten Sie die Shell neu oder laden Sie Ihre Shell-Konfiguration neu."
    echo "Für Bash wird ggf. das Paket bash-completion benötigt."
    if [[ "$rc_failed" == true ]]; then
        echo "  Zsh: fügen Sie manuell hinzu: fpath=(${zsh_dir} \$fpath)" >&2
    fi
    echo
    return 0
}

# Offer to install bash and zsh tab completion during first-run setup.
_setup_offer_completion_install() {
    local control_dir="$1"
    local answer

    echo
    _setup_print_info "=== Shell-Vervollständigung (optional) ==="
    echo
    echo "Tab-Vervollständigung für \"$_SETUP_COMMAND_NAME\" installieren?"
    echo
    echo "  Bash: $(_setup_completion_bash_dir_default)/$_SETUP_COMMAND_NAME"
    echo "  Zsh:  $(_setup_completion_zsh_dir_default)/_$_SETUP_COMMAND_NAME"
    echo

    read -r -p "Completion installieren? [j/N]: " answer
    case "$answer" in
        j|J|y|Y|ja|Ja|yes|Yes)
            _setup_run_completion_install "$control_dir"
            ;;
        *)
            echo "Completion-Installation übersprungen."
            return 0
            ;;
    esac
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

    _setup_offer_path_install "$control_dir"
    _setup_offer_completion_install "$control_dir"
    return 0
}
