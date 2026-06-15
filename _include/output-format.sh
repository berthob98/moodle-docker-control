#!/bin/bash

###################################
### terminal output formatting (tables, headings, status)
###################################

_ui_color_enabled() {
    [[ -t 1 ]] && [[ -z "${NO_COLOR:-}" ]] && [[ "${TERM:-}" != "dumb" ]]
}

_ui_wrap() {
    local code="$1"
    local text="$2"

    if _ui_color_enabled; then
        printf '\033[%sm%s\033[0m' "$code" "$text"
    else
        printf '%s' "$text"
    fi
}

print_section_title() {
    echo
    _ui_wrap "1;36" "$1"
    echo
}

print_subsection() {
    echo
    _ui_wrap "1" "$1"
    echo
}

print_table_header_line() {
    if _ui_color_enabled; then
        _ui_wrap "1" "$1"
        echo
    else
        echo "$1"
    fi
}

print_table_rule() {
    local rule="$1"

    if _ui_color_enabled; then
        _ui_wrap "2" "$rule"
        echo
    else
        echo "$rule"
    fi
}

print_muted() {
    _ui_wrap "2" "$1"
    echo
}

# Instance summary: running/total; green when all up, yellow when partially up.
format_running_count() {
    local running="$1"
    local total="$2"
    local text="${running}/${total}"

    if [[ "$running" -eq "$total" && "$total" -gt 0 ]]; then
        _ui_wrap "1;32" "$text"
    elif [[ "$running" -gt 0 ]]; then
        _ui_wrap "33" "$text"
    else
        printf '%s' "$text"
    fi
}

# Docker STATUS column: running vs stopped vs other.
format_docker_status() {
    local status="$1"

    if [[ "$status" == Up* ]]; then
        _ui_wrap "1;32" "$status"
    elif [[ "$status" == Exited* ]]; then
        _ui_wrap "33" "$status"
    elif [[ "$status" == Dead* ]] || [[ "$status" == Removal* ]]; then
        _ui_wrap "1;31" "$status"
    else
        _ui_wrap "2" "$status"
    fi
}

print_summary_counts() {
    local running="$1"
    local stopped="$2"

    if _ui_color_enabled; then
        printf 'Gesamt: '
        _ui_wrap "1;32" "$running laufend"
        printf ', '
        _ui_wrap "33" "$stopped gestoppt"
        echo
    else
        echo "Gesamt: ${running} laufend, ${stopped} gestoppt"
    fi
}

print_instance_count() {
    local count="$1"
    local location="$2"

    if _ui_color_enabled; then
        printf '%s ' "$count"
        _ui_wrap "1" "Instanz(en)"
        printf ' unter %s\n' "$location"
    else
        echo "${count} Instanz(en) unter ${location}"
    fi
}
