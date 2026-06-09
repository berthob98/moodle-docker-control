#!/bin/bash

###################################
### docker instance helpers
###################################

MOODLE_DOCKER_SERVICES=(webserver selenium db mailpit exttests)

instance_container_name() {
    echo "${instancename}-${1}-1"
}

# Match tool container names: ${instancenamebase}...-${service}-1
# Sets instance_container_instancename and instance_container_service on success.
instance_parse_container_name() {
    local name="$1"
    local service

    if [[ -z "${instancenamebase:-}" ]] || [[ "$name" != "${instancenamebase}"* ]]; then
        return 1
    fi

    for service in "${MOODLE_DOCKER_SERVICES[@]}"; do
        if [[ "$name" == *"-${service}-1" ]]; then
            instance_container_service="$service"
            instance_container_instancename="${name%-${service}-1}"
            return 0
        fi
    done

    return 1
}

# Numeric sort order for MOODLE_DOCKER_SERVICES (for stable table ordering).
instance_container_service_sort_key() {
    local service="$1"
    local i

    for i in "${!MOODLE_DOCKER_SERVICES[@]}"; do
        if [[ "${MOODLE_DOCKER_SERVICES[$i]}" == "$service" ]]; then
            printf '%02d' "$i"
            return 0
        fi
    done

    printf '%02d' 99
}

container_in_list() {
    local needle=$1
    shift
    local item
    for item in "$@"; do
        [[ "$item" == "$needle" ]] && return 0
    done
    return 1
}

docker_refresh_name_caches() {
    local name status
    DOCKER_ALL_NAMES=()
    DOCKER_RUNNING_NAMES=()
    declare -gA DOCKER_RUNNING_STATUS=()

    if ! command -v docker >/dev/null 2>&1; then
        return 1
    fi

    mapfile -t DOCKER_ALL_NAMES < <(docker ps -a --format '{{.Names}}' 2>/dev/null)
    while IFS=$'\t' read -r name status; do
        [[ -z "$name" ]] && continue
        DOCKER_RUNNING_NAMES+=("$name")
        DOCKER_RUNNING_STATUS[$name]=$status
    done < <(docker ps --format '{{.Names}}\t{{.Status}}' 2>/dev/null)
}

# Iterate instance containers and run an action.
# Usage: for_each_instance_container ACTION [on_success_callback] [on_failure_callback]
# Actions: count, count_running, stop, rm, start, start_existing, status
# Callbacks receive: service container_name [reason]
# Sets globals: instance_container_ok, instance_container_fail, instance_container_skip
for_each_instance_container() {
    local action=$1
    local on_success=${2:-}
    local on_failure=${3:-}
    local service name exists running

    docker_refresh_name_caches

    instance_container_ok=0
    instance_container_fail=0
    instance_container_skip=0

    for service in "${MOODLE_DOCKER_SERVICES[@]}"; do
        name=$(instance_container_name "$service")
        exists=false
        running=false
        container_in_list "$name" "${DOCKER_ALL_NAMES[@]}" && exists=true
        container_in_list "$name" "${DOCKER_RUNNING_NAMES[@]}" && running=true

        case "$action" in
            count)
                if [[ "$exists" == true ]]; then
                    ((existing_containers++))
                    if [[ "$running" == true ]]; then
                        ((running_containers++))
                    fi
                fi
                ;;
            count_running)
                if [[ "$running" == true ]]; then
                    ((running_count++))
                fi
                ;;
            stop)
                if [[ "$running" == true ]]; then
                    if docker stop "$name" >/dev/null 2>&1; then
                        ((instance_container_ok++))
                        [[ -n "$on_success" ]] && "$on_success" "$service" "$name"
                    else
                        ((instance_container_fail++))
                        [[ -n "$on_failure" ]] && "$on_failure" "$service" "$name"
                    fi
                else
                    ((instance_container_skip++))
                fi
                ;;
            rm)
                if [[ "$exists" == true ]]; then
                    if [[ "$running" == true ]]; then
                        docker stop "$name" >/dev/null 2>&1
                    fi
                    if docker rm "$name" >/dev/null 2>&1; then
                        ((instance_container_ok++))
                        [[ -n "$on_success" ]] && "$on_success" "$service" "$name"
                    else
                        ((instance_container_fail++))
                        [[ -n "$on_failure" ]] && "$on_failure" "$service" "$name"
                    fi
                fi
                ;;
            start)
                if [[ "$exists" == true ]]; then
                    if docker start "$name" >/dev/null 2>&1; then
                        ((instance_container_ok++))
                        [[ -n "$on_success" ]] && "$on_success" "$service" "$name"
                    else
                        ((instance_container_fail++))
                        [[ -n "$on_failure" ]] && "$on_failure" "$service" "$name"
                    fi
                else
                    ((instance_container_fail++))
                    [[ -n "$on_failure" ]] && "$on_failure" "$service" "$name" "missing"
                fi
                ;;
            start_existing)
                if [[ "$exists" == true ]]; then
                    if [[ "$running" == true ]]; then
                        ((instance_container_skip++))
                    elif docker start "$name" >/dev/null 2>&1; then
                        ((instance_container_ok++))
                        [[ -n "$on_success" ]] && "$on_success" "$service" "$name"
                    else
                        ((instance_container_fail++))
                        [[ -n "$on_failure" ]] && "$on_failure" "$service" "$name"
                    fi
                else
                    ((instance_container_skip++))
                fi
                ;;
            status)
                if [[ "$running" == true ]]; then
                    ((instance_container_ok++))
                    if [[ -n "$on_success" ]]; then
                        "$on_success" "$service" "$name"
                    else
                        echo -e "${name}\t${DOCKER_RUNNING_STATUS[$name]}"
                    fi
                else
                    ((instance_container_fail++))
                    if [[ -n "$on_failure" ]]; then
                        "$on_failure" "$service" "$name"
                    else
                        echo "$name - nicht laufend"
                    fi
                fi
                ;;
            *)
                return 1
                ;;
        esac
    done
}

count_instance_containers() {
    existing_containers=0
    running_containers=0
    for_each_instance_container count
}

count_running_instance_containers() {
    running_count=0
    for_each_instance_container count_running
}
