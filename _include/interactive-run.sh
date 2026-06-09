#!/bin/bash

###################################
### default interactive run mode
###################################

interactive_load_run_dependencies() {
    source "$CONTROLDIR/_include/_functions.sh"
    source "$CONTROLDIR/_config/_localconfig.sh"
    source "$CONTROLDIR/_include/resolve-localconfig-paths.sh"
    source "$CONTROLDIR/_include/instance-paths.sh"
    source "$CONTROLDIR/_include/interactive-ui.sh"
    source "$CONTROLDIR/_include/_docker-instance.sh"
    source "$CONTROLDIR/_include/interactive-container-flow.sh"
    source "$CONTROLDIR/_include/interactive-setup-steps.sh"
    # shellcheck source=create-instance.sh
    source "$CONTROLDIR/_include/create-instance.sh"

    custom_root_prefix=""
    wwwroot_created_in_session=false
    MOODLE_DOCKER_DIR=$(dirname "$(dirname "$pathtobin")")
}

interactive_prompt_instance_options() {
    print_header "Moodle Docker Setup - Interaktive Konfiguration"

    prompt_from_array "Moodle-Versionen" version versions ""
    prompt_from_array "Cluster" cluster clusters "plugins"
    prompt_custom_root_prefix
    prompt_from_array "PHP-Versionen" php phps "$phps_default"
    prompt_from_array "Datenbanken" database databases "$databases_default"
    prompt_from_array "Browser" browser browsers "$browsers_default"

    if ! source_moodle_docker_env; then
        print_error "Fehler beim Setzen der Umgebungsvariablen"
        exit 1
    fi
}

interactive_run_default_mode() {
    interactive_load_run_dependencies
    interactive_prompt_instance_options
    interactive_print_configuration_summary
    interactive_plan_container_actions

    if [[ "$skip_setup" != "true" ]]; then
        interactive_execute_setup_steps
    fi

    interactive_print_final_summary
}
