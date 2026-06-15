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

_list_merge_container_rows() {
    local -n _running=$1
    local -n _stopped=$2
    local -n _merged=$3
    local sorted=()

    _merged=("${_running[@]}" "${_stopped[@]}")

    if [[ ${#_merged[@]} -eq 0 ]]; then
        return 0
    fi

    IFS=$'\n' sorted=($(printf '%s\n' "${_merged[@]}" | sort -t'|' -k2,2 -k1,1))
    unset IFS
    _merged=("${sorted[@]}")
}

# Build instance|running|total rows from container row arrays.
_list_build_instance_summary_rows() {
    local -n _running=$1
    local -n _stopped=$2
    local -n _summary=$3
    local row instance running_count total
    local -A running_counts=() seen_instances=()

    _summary=()
    total=${#MOODLE_DOCKER_SERVICES[@]}

    for row in "${_running[@]}" "${_stopped[@]}"; do
        IFS='|' read -r _sort instance _service _container _status <<< "$row"
        seen_instances["$instance"]=1
    done

    for row in "${_running[@]}"; do
        IFS='|' read -r _sort instance _service _container _status <<< "$row"
        running_counts["$instance"]=$(( ${running_counts[$instance]:-0} + 1 ))
    done

    while IFS= read -r instance; do
        [[ -z "$instance" ]] && continue
        running_count=${running_counts[$instance]:-0}
        _summary+=("${instance}|${running_count}|${total}")
    done < <(printf '%s\n' "${!seen_instances[@]}" | sort)
}

# Build instance summary rows for instances with all containers running.
_list_build_fully_running_instance_rows() {
    local -n running_in=$1
    local -n stopped_in=$2
    local -n fully_running_out=$3
    local summary_rows=() row instance running_count total

    fully_running_out=()
    _list_build_instance_summary_rows running_in stopped_in summary_rows

    for row in "${summary_rows[@]}"; do
        IFS='|' read -r instance running_count total <<< "$row"
        if [[ "$running_count" -eq "$total" && "$total" -gt 0 ]]; then
            fully_running_out+=("$row")
        fi
    done
}

# Prompt for a fully running instance (all services up).
prompt_select_running_instance() {
    local -a instances=()
    local running_rows=() stopped_rows=()
    local choice row instance running_count total

    if [[ -z "${instancenamebase:-}" ]]; then
        print_error "instancenamebase ist nicht gesetzt."
        exit 1
    fi

    if ! _list_collect_moodle_containers running_rows stopped_rows; then
        exit 1
    fi

    _list_build_fully_running_instance_rows running_rows stopped_rows instances

    if [[ ${#instances[@]} -eq 0 ]]; then
        print_error "Keine Instanz mit allen laufenden Containern gefunden."
        echo "  Nur Instanzen mit ${#MOODLE_DOCKER_SERVICES[@]}/${#MOODLE_DOCKER_SERVICES[@]} laufenden Containern können ausgewählt werden." >&2
        exit 1
    fi

    echo
    print_info "Laufende Instanz auswählen"
    _list_print_instance_summary_table instances

    while true; do
        read -r -p "Nummer auswählen: " choice
        if [[ -z "$choice" ]]; then
            print_error "Nummer ist erforderlich"
            continue
        fi
        if [[ ! "$choice" =~ ^[0-9]+$ ]] || (( choice < 1 || choice > ${#instances[@]} )); then
            print_error "Ungültige Auswahl: $choice"
            continue
        fi

        IFS='|' read -r instance running_count total <<< "${instances[$((choice - 1))]}"
        selected_instance_name="$instance"
        return 0
    done
}

# Default view: one row per instance with running/total count.
_list_print_instance_summary_table() {
    local -n instance_rows=$1
    local row instance running_count total count_text
    local col_instance=8 col_count=10
    local w_instance w_count
    local header_line rule_line

    print_subsection "Instanzen"

    if [[ ${#instance_rows[@]} -eq 0 ]]; then
        print_muted "  (keine)"
        return 0
    fi

    for row in "${instance_rows[@]}"; do
        IFS='|' read -r instance running_count total <<< "$row"
        count_text="${running_count}/${total}"
        (( ${#instance} > col_instance )) && col_instance=${#instance}
        (( ${#count_text} > col_count )) && col_count=${#count_text}
    done

    w_instance=$((col_instance > 8 ? col_instance : 8))
    w_count=$((col_count > 10 ? col_count : 10))

    header_line=$(printf "%-${w_instance}s  %-${w_count}s" "INSTANCE" "RUNNING")
    rule_line=$(printf "%-$((w_instance + w_count + 2))s" | tr ' ' '-')

    print_table_header_line "$header_line"
    print_table_rule "$rule_line"

    for row in "${instance_rows[@]}"; do
        IFS='|' read -r instance running_count total <<< "$row"
        if _ui_color_enabled; then
            printf "%-${w_instance}s  " "$instance"
            format_running_count "$running_count" "$total"
            echo
        else
            printf "%-${w_instance}s  %-${w_count}s\n" "$instance" "${running_count}/${total}"
        fi
    done

    echo
    print_muted "  ${#instance_rows[@]} Instanz(en)"
}

# Verbose view: one row per container, grouped by instance with blank lines between groups.
_list_print_verbose_container_table() {
    local -n table_rows=$1
    local row instance service container status
    local prev_instance=""
    local col_instance=7 col_service=7 col_container=9 col_status=6
    local w_instance w_service w_container w_status
    local header_line rule_line

    print_subsection "Container"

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
        if [[ -n "$prev_instance" && "$instance" != "$prev_instance" ]]; then
            echo
        fi
        prev_instance="$instance"
        if _ui_color_enabled; then
            printf "%-${w_instance}s  %-${w_service}s  %-${w_container}s  " \
                "$instance" "$service" "$container"
            format_docker_status "$status"
            echo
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

# Print container tables for this tool's naming convention.
list_moodle_containers() {
    local running_rows=() stopped_rows=() merged_rows=() summary_rows=()
    local prefix="${instancenamebase:-?}"
    local verbose="${LIST_CONTAINER_VERBOSE:-0}"

    if [[ -z "${instancenamebase:-}" ]]; then
        echo "Fehler: instancenamebase ist nicht gesetzt." >&2
        return 1
    fi

    if ! _list_collect_moodle_containers running_rows stopped_rows; then
        return 1
    fi

    print_section_title "Docker-Container"
    print_muted "Präfix: ${prefix}* · Dienste: ${MOODLE_DOCKER_SERVICES[*]}"

    if [[ "$verbose" == 1 ]]; then
        _list_merge_container_rows running_rows stopped_rows merged_rows
        _list_print_verbose_container_table merged_rows
    else
        _list_build_instance_summary_rows running_rows stopped_rows summary_rows
        _list_print_instance_summary_table summary_rows
    fi

    echo
    print_summary_counts "${#running_rows[@]}" "${#stopped_rows[@]}"
    return 0
}
