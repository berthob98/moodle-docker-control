#!/bin/bash

###################################
### list Moodle Docker containers (tool naming convention)
###################################

# shellcheck source=_docker-instance.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_docker-instance.sh"
# shellcheck source=output-format.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/output-format.sh"

_list_container_sort_rows() {
    local -n _rows=$1
    local sorted=()

    if [[ ${#_rows[@]} -eq 0 ]]; then
        return 0
    fi

    IFS=$'\n' sorted=($(printf '%s\n' "${_rows[@]}" | sort -t'|' -k1,1 -k2,2))
    unset IFS
    _rows=("${sorted[@]}")
}

# Print one table. Rows: sortkey|instance|service|container|status
_list_print_container_table() {
    local title="$1"
    local -n table_rows=$2
    local row instance service container status
    local col_instance=7 col_service=7 col_container=9 col_status=6
    local w_instance w_service w_container w_status
    local header_line rule_line status_fmt

    print_subsection "$title"

    if [[ ${#table_rows[@]} -eq 0 ]]; then
        print_muted "  (keine)"
        return 0
    fi

    for row in "${table_rows[@]}"; do
        IFS='|' read -r _sort instance service container status <<< "$row"
        (( ${#instance} > col_instance )) && col_instance=${#instance}
        (( ${#service} > col_service )) && col_service=${#service}
        (( ${#container} > col_container )) && col_container=${#container}
        (( ${#status} > col_status )) && col_status=${#status}
    done

    w_instance=$((col_instance > 7 ? col_instance : 7))
    w_service=$((col_service > 7 ? col_service : 7))
    w_container=$((col_container > 9 ? col_container : 9))
    w_status=$((col_status > 6 ? col_status : 6))

    header_line=$(printf "%-${w_instance}s  %-${w_service}s  %-${w_container}s  %-${w_status}s" \
        "INSTANCE" "SERVICE" "CONTAINER" "STATUS")
    rule_line=$(printf "%-$((w_instance + w_service + w_container + w_status + 6))s" | tr ' ' '-')

    print_table_header_line "$header_line"
    print_table_rule "$rule_line"

    for row in "${table_rows[@]}"; do
        IFS='|' read -r _sort instance service container status <<< "$row"
        status_fmt=$(format_docker_status "$status")
        if _ui_color_enabled; then
            printf "%-${w_instance}s  %-${w_service}s  %-${w_container}s  " \
                "$instance" "$service" "$container"
            printf '%b\n' "$status_fmt"
        else
            printf "%-${w_instance}s  %-${w_service}s  %-${w_container}s  %-${w_status}s\n" \
                "$instance" "$service" "$container" "$status"
        fi
    done

    echo
    print_muted "  ${#table_rows[@]} Container"
}

# Collect running and stopped containers into row arrays (sortkey|instance|service|container|status).
_list_collect_moodle_containers() {
    local name status sort_key
    local -n out_running=$1
    local -n out_stopped=$2

    out_running=()
    out_stopped=()

    if ! command -v docker >/dev/null 2>&1; then
        echo "Fehler: docker ist nicht installiert oder nicht im PATH." >&2
        return 1
    fi

    if ! docker info >/dev/null 2>&1; then
        echo "Fehler: Docker-Daemon ist nicht erreichbar." >&2
        return 1
    fi

    while IFS=$'\t' read -r name status; do
        [[ -z "$name" ]] && continue
        if ! instance_parse_container_name "$name"; then
            continue
        fi

        sort_key="$(instance_container_service_sort_key "$instance_container_service")"
        if [[ "$status" == Up* ]]; then
            out_running+=("${sort_key}|${instance_container_instancename}|${instance_container_service}|${name}|${status}")
        else
            out_stopped+=("${sort_key}|${instance_container_instancename}|${instance_container_service}|${name}|${status}")
        fi
    done < <(docker ps -a --format '{{.Names}}\t{{.Status}}' 2>/dev/null)

    _list_container_sort_rows out_running
    _list_container_sort_rows out_stopped
    return 0
}

# Print running and stopped container tables for this tool's naming convention.
list_moodle_containers() {
    local running_rows=() stopped_rows=()
    local prefix="${instancenamebase:-?}"

    if [[ -z "${instancenamebase:-}" ]]; then
        echo "Fehler: instancenamebase ist nicht gesetzt." >&2
        return 1
    fi

    if ! _list_collect_moodle_containers running_rows stopped_rows; then
        return 1
    fi

    print_section_title "Docker-Container"
    print_muted "Präfix: ${prefix}* · Dienste: ${MOODLE_DOCKER_SERVICES[*]}"

    _list_print_container_table "Laufende Container" running_rows
    _list_print_container_table "Gestoppte Container" stopped_rows

    echo
    print_summary_counts "${#running_rows[@]}" "${#stopped_rows[@]}"
    return 0
}
