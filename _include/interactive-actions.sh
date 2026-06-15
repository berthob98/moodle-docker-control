#!/bin/bash

###################################
### identity prompts, action menus, and session orchestration
###################################

interactive_print_configuration_summary() {
    print_header "Zusammenfassung der Konfiguration"

    echo "Moodle-Version:   $version"
    echo "Cluster:          $cluster"
    if [[ -n "${custom_root_prefix:-}" ]]; then
        echo "Root prefix:      $custom_root_prefix"
    fi
    echo "PHP-Version:      $php"
    echo "Datenbank:        $database"
    echo "Browser:          $browser"
    echo "Instance name:    ${instancename:-?}"
    echo "Instance path:    ${instancepath:-?}"
    echo
    interactive_print_instance_state
    echo
}

interactive_prompt_wwwroot_keys() {
    print_header "WWW root — Identifikation"

    prompt_from_array "Moodle-Versionen" version versions ""
    prompt_from_array "Cluster" cluster clusters "plugins"
    prompt_custom_root_prefix

    interactive_assess_wwwroot_state
}

interactive_prompt_container_keys() {
    print_header "Container — Konfiguration"

    prompt_from_array "PHP-Versionen" php phps "$phps_default"
    prompt_from_array "Datenbanken" database databases "$databases_default"
    prompt_from_array "Browser" browser browsers "$browsers_default"

    if ! source_moodle_docker_env; then
        print_error "Fehler beim Setzen der Umgebungsvariablen"
        exit 1
    fi

    interactive_assess_container_state
    existing_containers_at_start=$existing_containers
}

interactive_prompt_init_extras_if_needed() {
    local answer

    if [[ "$do_init" != "true" ]]; then
        interactive_clear_init_extras
        return 0
    fi

    echo
    echo "Sollen Beispieldaten (Kurse und Testnutzer) geladen werden?"
    echo "  (j) Ja   (n) Nein [Standard: n]"
    read -r -p "Auswahl: " answer
    [[ "$answer" =~ ^[jJ]$ ]] && do_init_data=true || do_init_data=false

    echo
    echo "Soll Behat initialisiert werden?"
    echo "  (j) Ja   (n) Nein [Standard: n]"
    read -r -p "Auswahl: " answer
    [[ "$answer" =~ ^[jJ]$ ]] && do_init_behat=true || do_init_behat=false

    echo
    echo "Soll PHPUnit initialisiert werden?"
    echo "  (j) Ja   (n) Nein [Standard: n]"
    read -r -p "Auswahl: " answer
    [[ "$answer" =~ ^[jJ]$ ]] && do_init_phpunit=true || do_init_phpunit=false
}

interactive_prompt_init_extras_only() {
    local answer

    interactive_clear_init_extras
    do_init_extras_only=false

    echo
    echo "Welche Zusatz-Initialisierung soll ausgeführt werden?"
    echo "  (e) Beispieldaten   (b) Behat   (u) PHPUnit   (a) Alle drei"
    echo "  (c) Abbrechen"
    read -r -p "Auswahl: " answer

    case "$answer" in
        e|E) do_init_data=true; do_init_extras_only=true ;;
        b|B) do_init_behat=true; do_init_extras_only=true ;;
        u|U) do_init_phpunit=true; do_init_extras_only=true ;;
        a|A) do_init_data=true; do_init_behat=true; do_init_phpunit=true; do_init_extras_only=true ;;
        c|C) return 1 ;;
        *) print_error "Ungültige Auswahl: $answer"; return 1 ;;
    esac
    return 0
}

interactive_prompt_behat_tags() {
    echo
    read -r -p "Behat-Tags eingeben (z. B. @core): " BEHAT_TAGS
    if [[ -z "${BEHAT_TAGS:-}" ]]; then
        print_error "Behat-Tags sind erforderlich"
        return 1
    fi
    return 0
}

interactive_prompt_xdebug_action() {
    local answer

    echo
    echo "Xdebug:"
    echo "  (i) Installieren (deaktiviert)"
    echo "  (e) Aktivieren"
    echo "  (d) Deaktivieren"
    echo "  (c) Abbrechen"
    read -r -p "Auswahl: " answer

    case "$answer" in
        i|I) do_xdebug=init ;;
        e|E) do_xdebug=enable ;;
        d|D) do_xdebug=disable ;;
        c|C) return 1 ;;
        *) print_error "Ungültige Auswahl: $answer"; return 1 ;;
    esac
    return 0
}

interactive_ensure_wwwroot_present() {
    local choice

    interactive_assess_wwwroot_state

    if [[ "$WWWROOT_STATE" == present ]]; then
        return 0
    fi

    print_info "Kein WWW root für diese Konfiguration."
    echo "Erwarteter Pfad: $instancepath"
    echo
    echo "  (j) WWW root erstellen (Git-Clone, config.php)"
    echo "  (c) Abbrechen"
    read -r -p "Auswahl [Standard: j]: " choice
    [[ -z "$choice" ]] && choice=j

    if [[ "$choice" =~ ^[cC]$ ]]; then
        exit_only=true
        skip_setup=true
        return 1
    fi
    if [[ ! "$choice" =~ ^[jJ]$ ]]; then
        print_error "Ungültige Auswahl: $choice"
        exit 1
    fi

    print_header "WWW root erstellen"
    if ! create_moodle_instance "$version" "$cluster" "$custom_root_prefix" "${MOODLE_GIT_REPO_DEFAULT}"; then
        print_error "WWW root konnte nicht erstellt werden."
        exit 1
    fi

    wwwroot_created_in_session=true
    interactive_assess_wwwroot_state
    return 0
}

# Actions available when all containers of an instance are running.
interactive_print_running_container_actions() {
    echo "  (s) Container stoppen"
    echo "  (d) Datenbankverbindung anzeigen (psql / mysql)"
    echo "  (x) Xdebug (installieren / aktivieren / deaktivieren)"
    echo "  (h) Shell im Webserver-Container (bash)"
    echo "  (b) Behat-Tests ausführen (Tags)"
    echo "  (i) Zusatz-Initialisierung (Beispieldaten / Behat / PHPUnit)"
    echo "  (q) Beenden"
}

# Pick an action for a fully running instance; sets INTERACTIVE_ACTION.
interactive_pick_running_container_action() {
    local choice

    INTERACTIVE_ACTION=""

    echo
    print_info "Verfügbare Aktionen"
    interactive_print_instance_state
    echo
    interactive_print_running_container_actions
    read -r -p "Auswahl: " choice

    case "$choice" in
        s|S) INTERACTIVE_ACTION=stop ;;
        d|D) INTERACTIVE_ACTION=db_connect ;;
        x|X) INTERACTIVE_ACTION=xdebug ;;
        h|H) INTERACTIVE_ACTION=shell ;;
        b|B) INTERACTIVE_ACTION=behat_run ;;
        i|I) INTERACTIVE_ACTION=init_extras ;;
        q|Q|"") INTERACTIVE_ACTION=quit ;;
        *) print_error "Ungültige Auswahl: $choice"; return 1 ;;
    esac

    return 0
}

# Set INTERACTIVE_ACTION from user choice based on current state.
interactive_pick_action() {
    local choice

    INTERACTIVE_ACTION=""

    echo
    print_info "Verfügbare Aktionen"
    interactive_print_instance_state
    echo

    case "$CONTAINER_STATE" in
        all_running)
            interactive_print_running_container_actions
            read -r -p "Auswahl: " choice
            case "$choice" in
                s|S) INTERACTIVE_ACTION=stop ;;
                d|D) INTERACTIVE_ACTION=db_connect ;;
                x|X) INTERACTIVE_ACTION=xdebug ;;
                h|H) INTERACTIVE_ACTION=shell ;;
                b|B) INTERACTIVE_ACTION=behat_run ;;
                i|I) INTERACTIVE_ACTION=init_extras ;;
                q|Q|"") INTERACTIVE_ACTION=quit ;;
                *) print_error "Ungültige Auswahl: $choice"; return 1 ;;
            esac
            ;;
        none)
            if [[ "$WWWROOT_STATE" != present ]]; then
                echo "  (w) WWW root erstellen"
                echo "  (q) Beenden"
                read -r -p "Auswahl [Standard: w]: " choice
                [[ -z "$choice" ]] && choice=w
                case "$choice" in
                    w|W) INTERACTIVE_ACTION=wwwroot_create ;;
                    q|Q|c|C) INTERACTIVE_ACTION=quit ;;
                    *) print_error "Ungültige Auswahl: $choice"; return 1 ;;
                esac
            else
                echo "  (f) Container erstellen und Moodle vollständig initialisieren (empfohlen)"
                echo "  (s) Nur Container starten"
                echo "  (q) Beenden"
                read -r -p "Auswahl [Standard: f]: " choice
                [[ -z "$choice" ]] && choice=f
                case "$choice" in
                    f|F|j|J) INTERACTIVE_ACTION=full_setup ;;
                    s|S) INTERACTIVE_ACTION=start ;;
                    q|Q|c|C) INTERACTIVE_ACTION=quit ;;
                    *) print_error "Ungültige Auswahl: $choice"; return 1 ;;
                esac
            fi
            ;;
        stopped|partial|partial_running)
            echo "  (s) Container starten (empfohlen)"
            echo "  (f) Container starten und Initialisierung erneut ausführen"
            echo "  (r) Container entfernen und Stack neu aufbauen"
            echo "  (q) Beenden"
            read -r -p "Auswahl [Standard: s]: " choice
            [[ -z "$choice" ]] && choice=s
            case "$choice" in
                s|S|j|J) INTERACTIVE_ACTION=start ;;
                f|F|n|N) INTERACTIVE_ACTION=full_setup ;;
                r|R) INTERACTIVE_ACTION=rebuild ;;
                q|Q|c|C) INTERACTIVE_ACTION=quit ;;
                *) print_error "Ungültige Auswahl: $choice"; return 1 ;;
            esac
            ;;
    esac

    return 0
}

interactive_confirm_proceed() {
    local confirm

    echo
    read -r -p "Fortfahren? (j/n): " confirm
    [[ "$confirm" =~ ^[jJ]$ ]]
}

interactive_plan_from_action() {
    skip_setup=false
    exit_only=false
    do_docker_start=false
    do_wait_db=false
    do_init=false
    do_shell=false
    do_xdebug=""
    do_init_extras_only=false
    do_db_connect=false
    do_behat_run=false
    docker_start_join=false

    case "$INTERACTIVE_ACTION" in
        quit)
            skip_setup=true
            exit_only=true
            ;;
        wwwroot_create)
            if interactive_ensure_wwwroot_present; then
                interactive_pick_action || return 1
                interactive_plan_from_action
            else
                skip_setup=true
            fi
            ;;
        stop)
            print_header "Container werden gestoppt..."
            for_each_instance_container stop _instance_verbose_stopped _instance_verbose_stop_failed
            interactive_assess_container_state
            skip_setup=true
            ;;
        shell)
            do_shell=true
            ;;
        db_connect)
            do_db_connect=true
            skip_setup=true
            ;;
        behat_run)
            if interactive_prompt_behat_tags; then
                do_behat_run=true
            fi
            skip_setup=true
            ;;
        xdebug)
            interactive_prompt_xdebug_action || skip_setup=true
            ;;
        init_extras)
            interactive_prompt_init_extras_only || skip_setup=true
            ;;
        start)
            do_docker_start=true
            docker_start_join=true
            ;;
        full_setup)
            do_docker_start=true
            docker_start_join=false
            do_wait_db=true
            do_init=true
            interactive_clear_init_extras
            interactive_prompt_init_extras_if_needed
            ;;
        rebuild)
            print_header "Container werden entfernt..."
            for_each_instance_container rm _instance_verbose_removed _instance_verbose_remove_failed
            interactive_assess_container_state
            existing_containers_at_start=$existing_containers
            do_docker_start=true
            docker_start_join=false
            do_wait_db=true
            do_init=true
            interactive_clear_init_extras
            interactive_prompt_init_extras_if_needed
            ;;
        *)
            print_error "Unbekannte Aktion: ${INTERACTIVE_ACTION:-?}"
            exit 1
            ;;
    esac
}

interactive_execute_action() {
    if [[ "$skip_setup" == true && "$do_shell" != true && "$do_db_connect" != true && "$do_behat_run" != true && -z "${do_xdebug:-}" && "$do_init_extras_only" != true ]]; then
        return 0
    fi

    if [[ "$do_docker_start" == true ]]; then
        interactive_confirm_proceed || { echo "Abgebrochen."; exit 0; }
        interactive_execute_setup_steps
        interactive_assess_container_state
        return 0
    fi

    if [[ "$do_db_connect" == true ]]; then
        interactive_print_db_connect_command
        return 0
    fi

    if [[ "$do_behat_run" == true ]]; then
        interactive_run_behat_tests
        return $?
    fi

    interactive_ensure_compose_environment

    if [[ "$do_shell" == true ]]; then
        cd "$CONTROLDIR" && exec ./bin/moodle-docker-bash.sh
    fi

    if [[ -n "${do_xdebug:-}" ]]; then
        cd "$CONTROLDIR" || exit 1
        case "$do_xdebug" in
            init) ./bin/moodle-docker-xdebug.sh -i ;;
            enable) ./bin/moodle-docker-xdebug.sh -e ;;
            disable) ./bin/moodle-docker-xdebug.sh -d ;;
        esac
        do_xdebug=""
    fi

    if [[ "$do_init_extras_only" == true ]]; then
        interactive_step_init_extras_only
    fi
}

interactive_load_session_dependencies() {
    source "$CONTROLDIR/_include/_functions.sh"
    source "$CONTROLDIR/_config/_localconfig.sh"
    source "$CONTROLDIR/_include/resolve-localconfig-paths.sh"
    source "$CONTROLDIR/_include/instance-paths.sh"
    source "$CONTROLDIR/_include/interactive-ui.sh"
    source "$CONTROLDIR/_include/_docker-instance.sh"
    source "$CONTROLDIR/_include/interactive-instance-state.sh"
    source "$CONTROLDIR/_include/interactive-setup-steps.sh"
    # shellcheck source=create-instance.sh
    source "$CONTROLDIR/_include/create-instance.sh"
    # shellcheck source=list-instances.sh
    source "$CONTROLDIR/_include/list-instances.sh"

    custom_root_prefix=""
    MOODLE_DOCKER_DIR=$(dirname "$(dirname "$pathtobin")")
    interactive_reset_session_state
}

# Default mode: wwwroot keys → optional create → container keys → action menu → execute.
interactive_run_default_session() {
    interactive_prompt_wwwroot_keys

    if [[ "$WWWROOT_STATE" == missing ]]; then
        interactive_ensure_wwwroot_present || {
            interactive_print_final_summary
            return 0
        }
    fi

    interactive_prompt_container_keys
    interactive_print_configuration_summary

    if ! interactive_pick_action; then
        exit 1
    fi

    interactive_plan_from_action
    interactive_execute_action
    interactive_print_final_summary
}

# container-start: pick existing wwwroot, then container keys, then action menu.
interactive_run_dirname_session() {
    if ! instance_collect_wwwroots; then
        print_error "wwwrootbase ist nicht gesetzt."
        exit 1
    fi

    prompt_select_wwwroot_dirname
    interactive_assess_wwwroot_state

    interactive_prompt_container_keys
    interactive_print_configuration_summary

    if ! interactive_pick_action; then
        exit 1
    fi

    interactive_plan_from_action
    interactive_execute_action
    interactive_print_final_summary
}

# container-exec: pick a fully running instance, then run a container action.
interactive_run_container_exec_session() {
    # shellcheck source=list-containers.sh
    source "$CONTROLDIR/_include/list-containers.sh"

    if ! prompt_select_running_instance; then
        exit 1
    fi

    if ! instance_resolve_session_from_instancename "$selected_instance_name"; then
        print_error "Instanz-Konfiguration konnte nicht aufgelöst werden: $selected_instance_name"
        exit 1
    fi

    if ! source_moodle_docker_env; then
        print_error "Fehler beim Setzen der Umgebungsvariablen"
        exit 1
    fi

    interactive_assess_wwwroot_state
    interactive_assess_container_state

    if [[ "$CONTAINER_STATE" != all_running ]]; then
        print_error "Nicht alle Container laufen für: $selected_instance_name"
        exit 1
    fi

    print_header "Container-Aktion"
    echo "Instance name: $instancename"
    echo "Instance path: $instancepath"
    echo

    if ! interactive_pick_running_container_action; then
        exit 1
    fi

    interactive_plan_from_action
    interactive_execute_action
    interactive_print_final_summary
}
