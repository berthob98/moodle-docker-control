#!/bin/bash

###################################
### --start_container mode
###################################

interactive_load_start_container_dependencies() {
    source "$CONTROLDIR/_include/_functions.sh"
    source "$CONTROLDIR/_config/_localconfig.sh"
    source "$CONTROLDIR/_include/resolve-localconfig-paths.sh"
    source "$CONTROLDIR/_include/instance-paths.sh"
    source "$CONTROLDIR/_include/interactive-ui.sh"
    source "$CONTROLDIR/_include/_docker-instance.sh"
    source "$CONTROLDIR/_include/interactive-container-flow.sh"
    source "$CONTROLDIR/_include/interactive-setup-steps.sh"
    # shellcheck source=list-instances.sh
    source "$CONTROLDIR/_include/list-instances.sh"

    MOODLE_DOCKER_DIR=$(dirname "$(dirname "$pathtobin")")
}

interactive_prompt_container_options_from_dirname() {
    local total_services

    if ! instance_collect_wwwroots; then
        print_error "wwwrootbase ist nicht gesetzt."
        exit 1
    fi

    list_moodle_instances || exit $?

    prompt_select_wwwroot_dirname

    print_header "Container-Konfiguration"
    echo "Ausgewählte Instanz (DIRNAME): ${selected_wwwroot_dirname}"
    echo "Moodle-Version:   $version"
    echo "Cluster:          $cluster"
    if [[ -n "$custom_root_prefix" ]]; then
        echo "Root prefix:      $custom_root_prefix"
    fi
    echo

    prompt_from_array "PHP-Versionen" php phps "$phps_default"
    prompt_from_array "Datenbanken" database databases "$databases_default"
    prompt_from_array "Browser" browser browsers "$browsers_default"

    if ! source_moodle_docker_env; then
        print_error "Fehler beim Setzen der Umgebungsvariablen"
        exit 1
    fi
}

interactive_start_container_mode() {
    local total_services confirm

    interactive_load_start_container_dependencies
    interactive_prompt_container_options_from_dirname

    interactive_print_configuration_summary

    total_services=${#MOODLE_DOCKER_SERVICES[@]}
    existing_containers=0
    running_containers=0
    count_instance_containers

    if [[ $running_containers -eq $total_services ]]; then
        skip_setup=true
        container_mode="j"
        do_init_behat=false
        print_info "Alle Container laufen bereits — es wird nichts gestartet."
    else
        skip_setup=false
        container_mode="j"
        do_config=false
        do_env=false
        do_docker_start=true
        do_wait_db=false
        do_init=false
        do_init_behat=false
        existing_containers_at_start=$existing_containers

        echo
        if [[ $existing_containers -eq 0 ]]; then
            echo "Keine Container für diese Instanz gefunden — Stack wird erstellt und gestartet."
        elif [[ $existing_containers -lt $total_services ]]; then
            echo "Einige Container fehlen — fehlende werden erstellt, vorhandene gestartet."
        else
            echo "Container werden gestartet (noch nicht laufende)."
        fi
        echo
        read -r -p "Fortfahren? (j/n): " confirm
        if [[ ! "$confirm" =~ ^[jJ]$ ]]; then
            echo "Abgebrochen."
            exit 0
        fi

        interactive_step_start_docker
    fi

    interactive_print_final_summary
}
