#!/bin/bash

###################################
### instance identity state (wwwroot × containers)
###################################

# wwwroot: missing | present
# container: none | partial | stopped | partial_running | all_running
WWWROOT_STATE=""
CONTAINER_STATE=""
INTERACTIVE_ACTION=""

interactive_reset_session_state() {
    skip_setup=false
    exit_only=false
    INTERACTIVE_ACTION=""
    docker_start_join=false
    do_config=false
    do_env=false
    do_docker_start=false
    do_wait_db=false
    do_init=false
    do_init_data=false
    do_init_behat=false
    do_init_phpunit=false
    do_init_extras_only=false
    do_shell=false
    do_xdebug=""
    do_db_connect=false
    do_behat_run=false
    BEHAT_TAGS=""
    existing_containers_at_start=0
    wwwroot_created_in_session=false
}

interactive_clear_init_extras() {
    do_init_data=false
    do_init_behat=false
    do_init_phpunit=false
}

# Build instancepath from wwwroot keys (before moodle-docker-env is sourced).
interactive_resolve_instancepath_from_keys() {
    local versionname

    if [[ -z "${version:-}" || -z "${cluster:-}" ]]; then
        return 1
    fi

    versionname=$(instance_versionname_from_version "$version")
    instancepath=$(instance_build_wwwroot_path "$wwwrootbase" "${custom_root_prefix:-}" "$versionname" "$cluster")
    return 0
}

interactive_assess_wwwroot_state() {
    if ! interactive_resolve_instancepath_from_keys; then
        WWWROOT_STATE=missing
        return 1
    fi

    if instance_wwwroot_has_moodle_code "$instancepath"; then
        WWWROOT_STATE=present
    else
        WWWROOT_STATE=missing
    fi
}

interactive_assess_container_state() {
    local total_services=${#MOODLE_DOCKER_SERVICES[@]}

    existing_containers=0
    running_containers=0
    count_instance_containers

    if [[ $existing_containers -eq 0 ]]; then
        CONTAINER_STATE=none
    elif [[ $running_containers -eq 0 ]]; then
        if [[ $existing_containers -eq $total_services ]]; then
            CONTAINER_STATE=stopped
        else
            CONTAINER_STATE=partial
        fi
    elif [[ $running_containers -eq $total_services ]]; then
        CONTAINER_STATE=all_running
    else
        CONTAINER_STATE=partial_running
    fi
}

interactive_print_instance_state() {
    echo "WWW root:     ${WWWROOT_STATE} (${instancepath:-?})"
    echo "Container:    ${CONTAINER_STATE} (${instancename:-?})"
    echo "  existieren: ${existing_containers:-0}/${#MOODLE_DOCKER_SERVICES[@]}, laufen: ${running_containers:-0}/${#MOODLE_DOCKER_SERVICES[@]}"
}
