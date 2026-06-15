#!/bin/bash

###################################
### edit _config/_localconfig.sh
###################################

CONFIG_EDITOR_FILE=""

# Parse assignment lines from the config file into parallel arrays.
config_editor_load_keys() {
    local line key value
    CONFIG_EDITOR_KEYS=()
    CONFIG_EDITOR_VALUES=()
    CONFIG_EDITOR_TYPES=()

    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ "$line" =~ ^([a-zA-Z_][a-zA-Z0-9_]*)=(.+)$ ]]; then
            key="${BASH_REMATCH[1]}"
            value="${BASH_REMATCH[2]}"
            CONFIG_EDITOR_KEYS+=("$key")
            CONFIG_EDITOR_VALUES+=("$value")
            if [[ "$value" == \(*\) ]]; then
                CONFIG_EDITOR_TYPES+=("array")
            else
                CONFIG_EDITOR_TYPES+=("string")
            fi
        fi
    done < "$CONFIG_EDITOR_FILE"
}

config_editor_key_index() {
    local needle=$1
    local i

    for i in "${!CONFIG_EDITOR_KEYS[@]}"; do
        if [[ "${CONFIG_EDITOR_KEYS[$i]}" == "$needle" ]]; then
            echo "$i"
            return 0
        fi
    done
    return 1
}

# Human-readable value for table output.
config_editor_display_value() {
    local value="$1"
    local type="$2"

    if [[ "$type" == "array" ]]; then
        value="${value#(}"
        value="${value%)}"
        echo "$value"
    else
        value="${value#\'}"
        value="${value%\'}"
        value="${value#\"}"
        value="${value%\"}"
        echo "$value"
    fi
}

config_editor_print_table() {
    local i
    local col_key=3 col_type=6 col_value=5
    local w_key w_type w_value display

    for i in "${!CONFIG_EDITOR_KEYS[@]}"; do
        display=$(config_editor_display_value "${CONFIG_EDITOR_VALUES[$i]}" "${CONFIG_EDITOR_TYPES[$i]}")
        (( ${#CONFIG_EDITOR_KEYS[$i]} > col_key )) && col_key=${#CONFIG_EDITOR_KEYS[$i]}
        (( ${#CONFIG_EDITOR_TYPES[$i]} > col_type )) && col_type=${#CONFIG_EDITOR_TYPES[$i]}
        (( ${#display} > col_value )) && col_value=${#display}
    done

    w_key=$((col_key > 3 ? col_key : 3))
    w_type=$((col_type > 5 ? col_type : 5))
    w_value=$((col_value > 5 ? col_value : 5))

    local header_line rule_line
    header_line=$(printf "%-${w_key}s  %-${w_type}s  %-${w_value}s" "KEY" "TYPE" "VALUE")
    rule_line=$(printf "%-$((w_key + w_type + w_value + 4))s" | tr ' ' '-')

    if declare -F print_table_header_line >/dev/null 2>&1; then
        print_table_header_line "$header_line"
        print_table_rule "$rule_line"
    else
        echo "$header_line"
        echo "$rule_line"
    fi

    for i in "${!CONFIG_EDITOR_KEYS[@]}"; do
        display=$(config_editor_display_value "${CONFIG_EDITOR_VALUES[$i]}" "${CONFIG_EDITOR_TYPES[$i]}")
        printf "%-${w_key}s  %-${w_type}s  %-${w_value}s\n" \
            "${CONFIG_EDITOR_KEYS[$i]}" "${CONFIG_EDITOR_TYPES[$i]}" "$display"
    done
    echo
}

config_editor_format_assignment() {
    local key=$1
    local new_value=$2
    local idx type

    idx=$(config_editor_key_index "$key")
    type="${CONFIG_EDITOR_TYPES[$idx]}"

    if [[ "$type" == "array" ]]; then
        local words=()
        read -ra words <<< "$new_value"
        if [[ ${#words[@]} -eq 0 ]]; then
            echo "Fehler: Array-Wert darf nicht leer sein." >&2
            return 1
        fi
        printf '%s=(%s)\n' "$key" "${words[*]}"
    else
        printf '%s=%q\n' "$key" "$new_value"
    fi
}

config_editor_update_key() {
    local key=$1
    local new_value=$2
    local replacement
    local line
    local updated=false

    if ! replacement=$(config_editor_format_assignment "$key" "$new_value"); then
        return 1
    fi

    {
        while IFS= read -r line || [[ -n "$line" ]]; do
            if [[ "$line" =~ ^${key}= ]]; then
                echo "$replacement"
                updated=true
            else
                echo "$line"
            fi
        done < "$CONFIG_EDITOR_FILE"
    } > "${CONFIG_EDITOR_FILE}.tmp" || return 1

    if [[ "$updated" != true ]]; then
        rm -f "${CONFIG_EDITOR_FILE}.tmp"
        echo "Fehler: Schlüssel nicht in Datei gefunden: $key" >&2
        return 1
    fi

    if ! mv "${CONFIG_EDITOR_FILE}.tmp" "$CONFIG_EDITOR_FILE"; then
        echo "Fehler: Konfigurationsdatei konnte nicht gespeichert werden." >&2
        rm -f "${CONFIG_EDITOR_FILE}.tmp"
        return 1
    fi

    return 0
}

config_editor_interactive() {
    local config_key new_value idx

    CONFIG_EDITOR_FILE="${CONTROLDIR}/_config/_localconfig.sh"

    if [[ ! -f "$CONFIG_EDITOR_FILE" ]]; then
        echo "Fehler: Konfigurationsdatei nicht gefunden: $CONFIG_EDITOR_FILE" >&2
        return 1
    fi

    if [[ ! -w "$CONFIG_EDITOR_FILE" ]]; then
        echo "Fehler: Keine Schreibrechte für $CONFIG_EDITOR_FILE" >&2
        return 1
    fi

    echo
    print_section_title "Lokale Konfiguration"
    print_muted "Datei: $CONFIG_EDITOR_FILE"
    echo

    while true; do
        config_editor_load_keys
        config_editor_print_table

        echo "Geben Sie einen Schlüssel zum Ändern ein (leer = beenden):"
        read -r -p "KEY: " config_key

        if [[ -z "$config_key" ]]; then
            echo "Konfiguration beendet."
            break
        fi

        if ! idx=$(config_editor_key_index "$config_key"); then
            print_error "Unbekannter Schlüssel: $config_key"
            echo "Verfügbare Schlüssel: ${CONFIG_EDITOR_KEYS[*]}"
            echo
            continue
        fi

        echo "Aktueller Wert: $(config_editor_display_value "${CONFIG_EDITOR_VALUES[$idx]}" "${CONFIG_EDITOR_TYPES[$idx]}")"
        read -r -p "Neuer Wert: " new_value

        if [[ -z "$new_value" ]]; then
            print_error "Leerer Wert nicht erlaubt."
            echo
            continue
        fi

        if config_editor_update_key "$config_key" "$new_value"; then
            print_success "Aktualisiert: $config_key"
        else
            print_error "Aktualisierung fehlgeschlagen: $config_key"
        fi
        echo
    done

    return 0
}

# Top-level config command: edit values, PATH install, or completion install.
config_command_interactive() {
    local choice

    while true; do
        echo
        print_section_title "Konfiguration"
        echo "  (e) Konfigurationswerte ändern"
        echo "  (p) Befehl auf PATH installieren"
        echo "  (c) Tab-Vervollständigung installieren"
        echo "  (q) Beenden"
        read -r -p "Auswahl: " choice

        case "$choice" in
            e|E)
                config_editor_interactive || return 1
                ;;
            p|P)
                _setup_run_path_install "$CONTROLDIR" || return 1
                ;;
            c|C)
                _setup_run_completion_install "$CONTROLDIR" || return 1
                ;;
            q|Q|"")
                echo "Konfiguration beendet."
                break
                ;;
            *)
                print_error "Ungültige Auswahl: $choice"
                ;;
        esac
    done

    return 0
}
