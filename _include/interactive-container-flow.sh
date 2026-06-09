#!/bin/bash

###################################
### container discovery and user choices (default interactive mode)
###################################

interactive_print_configuration_summary() {
    print_header "Zusammenfassung der Konfiguration"

    echo "Moodle-Version:   $version"
    echo "Cluster:          $cluster"
    if [[ -n "$custom_root_prefix" ]]; then
        echo "Root prefix:      $custom_root_prefix"
    fi
    echo "PHP-Version:      $php"
    echo "Datenbank:        $database"
    echo "Browser:          $browser"
    echo "Instance name:    $instancename"
    echo "Instance path:    $instancepath"
    echo
}

# Sets: skip_setup, exit_only, container_mode, do_config, do_env, do_docker_start,
#       do_wait_db, do_init, do_init_behat, existing_containers_at_start
interactive_plan_container_actions() {
    local total_services=${#MOODLE_DOCKER_SERVICES[@]}
    local stop_containers=""
    local step_selection init_behat continue_anyway
    local missing_containers removed_count failed_remove_count
    local stopped_count failed_stop_count

    skip_setup=false
    exit_only=false
    stop_containers=""
    existing_containers_at_start=$existing_containers

    count_instance_containers

    if [[ $running_containers -gt 0 ]]; then
        echo
        echo "Warnung: $running_containers von $total_services Containern laufen bereits"
        echo "Möchten Sie die laufenden Container stoppen?"
        echo "  (j) Ja - Container stoppen"
        echo "  (n) Nein - Container laufen lassen"
        read -r -p "Auswahl [Standard: n]: " stop_containers
        if [[ "$stop_containers" =~ ^[jJ]$ ]]; then
            print_header "Container werden gestoppt..."
            for_each_instance_container stop _instance_verbose_stopped _instance_verbose_stop_failed
            stopped_count=$instance_container_ok
            failed_stop_count=$instance_container_fail

            if [[ $failed_stop_count -eq 0 ]]; then
                print_success "Alle laufenden Container gestoppt ($stopped_count/$running_containers)"
            else
                print_error "Einige Container konnten nicht gestoppt werden ($stopped_count erfolgreich, $failed_stop_count fehlgeschlagen)"
            fi
            echo
            count_instance_containers
        elif [[ $running_containers -eq $total_services ]]; then
            skip_setup=true
            container_mode="j"
            do_init_behat=false
            echo
            print_info "Alle Container laufen bereits - keine weiteren Änderungen erforderlich."
        fi
    fi

    if [[ "$skip_setup" != "true" ]] && [[ $existing_containers -gt 0 ]]; then
        echo "Gefunden: $existing_containers von $total_services Containern existieren bereits"
        if [[ $existing_containers -eq $total_services ]]; then
            echo "  (j) Vorhandene Container starten (empfohlen)"
        else
            missing_containers=$((total_services - existing_containers))
            echo "  (j) Fehlende Container erstellen ($missing_containers fehlen) und vorhandene starten (empfohlen)"
        fi
        echo "  (r) Container entfernen und Stack neu aufbauen"
        echo "  (n) Vorhandene Container behalten, starten und Initialisierung erneut ausführen"
        echo "  (c) Abbrechen"
        read -r -p "Auswahl [Standard: j]: " container_mode
        if [[ -z "$container_mode" ]]; then
            container_mode="j"
        fi
        if [[ "$container_mode" =~ ^[cC]$ ]]; then
            skip_setup=true
            exit_only=true
            do_init_behat=false
        elif ! [[ "$container_mode" =~ ^[jJnrR]$ ]]; then
            print_error "Ungültige Auswahl: $container_mode"
            exit 1
        fi
    elif [[ "$skip_setup" != "true" ]]; then
        interactive_plan_no_containers_actions
    fi

    if [[ "$skip_setup" != "true" ]] && [[ "$container_mode" =~ ^[rR]$ ]]; then
        print_header "Container werden entfernt..."
        for_each_instance_container rm _instance_verbose_removed _instance_verbose_remove_failed
        removed_count=$instance_container_ok
        failed_remove_count=$instance_container_fail

        if [[ $failed_remove_count -eq 0 ]]; then
            print_success "Alle Container entfernt ($removed_count/$existing_containers_at_start)"
            echo
            echo "Container wurden entfernt. Stack wird neu aufgebaut."
            container_mode="r"
        else
            print_error "Einige Container konnten nicht entfernt werden ($removed_count erfolgreich, $failed_remove_count fehlgeschlagen)"
            echo
            read -r -p "Trotzdem fortfahren? (j/n): " continue_anyway
            if [[ ! "$continue_anyway" =~ ^[jJ]$ ]]; then
                echo "Abgebrochen."
                exit 0
            fi
            container_mode="r"
        fi
        echo
    fi

    if [[ "$skip_setup" != "true" ]]; then
        interactive_resolve_setup_steps
    fi
}

# Sets do_* flags and optional confirmation prompt.
interactive_resolve_setup_steps() {
    local init_behat confirm

    if [[ "$container_mode" =~ ^[jJ]$ ]]; then
        do_config=false
        do_env=false
        do_docker_start=true
        do_wait_db=false
        do_init=false
        do_init_behat=false
    elif [[ "$container_mode" =~ ^[nN]$ ]] && [[ $existing_containers_at_start -eq 0 ]]; then
        do_config=false
        do_env=false
        do_docker_start=true
        do_wait_db=true
        do_init=true
        do_init_behat=false
        interactive_prompt_behat_init_if_needed
    elif [[ "$container_mode" =~ ^[nN]$ ]] || [[ "$container_mode" =~ ^[rR]$ ]]; then
        do_config=false
        do_env=false
        do_docker_start=true
        do_wait_db=true
        do_init=true
        do_init_behat=false
        interactive_prompt_behat_init_if_needed
    fi

    echo
    read -r -p "Fortfahren? (j/n): " confirm
    if [[ ! "$confirm" =~ ^[jJ]$ ]]; then
        echo "Abgebrochen."
        exit 0
    fi
}

# No containers for current instance: offer start if wwwroot exists, else create wwwroot + start.
interactive_plan_no_containers_actions() {
    local choice

    existing_containers_at_start=0
    wwwroot_created_in_session=false

    echo
    if instance_wwwroot_has_moodle_code "$instancepath"; then
        print_info "Keine Container für diese Konfiguration gefunden."
        echo "WWW root vorhanden: $instancepath"
        echo
        echo "  (j) Container erstellen und Moodle vollständig initialisieren (empfohlen)"
        echo "  (s) Nur Container starten (ohne Initialisierung)"
        echo "  (c) Abbrechen"
        read -r -p "Auswahl [Standard: j]: " choice
        if [[ -z "$choice" ]]; then
            choice="j"
        fi
        if [[ "$choice" =~ ^[cC]$ ]]; then
            skip_setup=true
            exit_only=true
            do_init_behat=false
            return 0
        fi
        if [[ "$choice" =~ ^[jJ]$ ]]; then
            container_mode="n"
            return 0
        fi
        if [[ "$choice" =~ ^[sS]$ ]]; then
            container_mode="j"
            return 0
        fi
        print_error "Ungültige Auswahl: $choice"
        exit 1
    fi

    print_info "Keine Container und kein WWW root für diese Konfiguration."
    echo "Erwarteter Pfad: $instancepath"
    echo
    echo "  (j) WWW root erstellen (Git-Clone, config.php) und Container starten (empfohlen)"
    echo "  (c) Abbrechen"
    read -r -p "Auswahl [Standard: j]: " choice
    if [[ -z "$choice" ]]; then
        choice="j"
    fi
    if [[ "$choice" =~ ^[cC]$ ]]; then
        skip_setup=true
        exit_only=true
        do_init_behat=false
        return 0
    fi
    if [[ "$choice" =~ ^[jJ]$ ]]; then
        print_header "WWW root erstellen"
        if ! create_moodle_instance "$version" "$cluster" "$custom_root_prefix" "${MOODLE_GIT_REPO_DEFAULT}"; then
            print_error "WWW root konnte nicht erstellt werden."
            exit 1
        fi
        if ! source_moodle_docker_env; then
            print_error "Fehler beim Setzen der Umgebungsvariablen"
            exit 1
        fi
        wwwroot_created_in_session=true
        container_mode="n"
        return 0
    fi

    print_error "Ungültige Auswahl: $choice"
    exit 1
}

interactive_prompt_behat_init_if_needed() {
    local init_behat

    if [[ "$do_init" == "true" ]]; then
        echo
        echo "Soll Behat initialisiert werden?"
        echo "  (j) Ja - Behat Testing Environment initialisieren"
        echo "  (n) Nein - Behat nicht initialisieren"
        read -r -p "Auswahl [Standard: n]: " init_behat
        if [[ "$init_behat" =~ ^[jJ]$ ]]; then
            do_init_behat=true
        else
            do_init_behat=false
        fi
    else
        do_init_behat=false
    fi
}
