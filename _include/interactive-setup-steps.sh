#!/bin/bash

###################################
### setup steps for default interactive mode
###################################

interactive_step_prepare_config() {
    local config_template config_target

    if [[ "$do_config" != "true" ]]; then
        return 0
    fi

    print_header "Schritt 0: Config.php vorbereiten"

    config_template="$MOODLE_DOCKER_DIR/config.docker-template.php"
    config_target="$instancepath/config.php"

    if [[ ! -f "$config_template" ]]; then
        print_error "Config-Template nicht gefunden: $config_template"
        exit 1
    fi

    if [[ ! -d "$instancepath" ]]; then
        print_info "Erstelle Moodle-Verzeichnis: $instancepath"
        mkdir -p "$instancepath"
    fi

    if cp "$config_template" "$config_target"; then
        print_success "Config.php erstellt: $config_target"
    else
        print_error "Fehler beim Erstellen der Config.php"
        exit 1
    fi
}

interactive_step_set_env() {
    if [[ "$do_env" != "true" ]]; then
        return 0
    fi

    print_header "Schritt 1: Umgebungsvariablen setzen"

    if source_moodle_docker_env; then
        print_success "Umgebungsvariablen gesetzt"
    else
        print_error "Fehler beim Setzen der Umgebungsvariablen"
        exit 1
    fi
}

interactive_step_start_docker() {
    local total_services=${#MOODLE_DOCKER_SERVICES[@]}

    if [[ "$do_docker_start" != "true" ]]; then
        return 0
    fi

    if [[ "$container_mode" =~ ^[jJ]$ ]]; then
        interactive_start_docker_join_mode "$total_services"
    else
        interactive_start_docker_full_mode
    fi
}

interactive_start_docker_join_mode() {
    local total_services=$1

    if [[ ! -d "$MOODLE_DOCKER_DIR" ]]; then
        print_error "Moodle-Docker Verzeichnis nicht gefunden: $MOODLE_DOCKER_DIR"
        exit 1
    fi

    if [[ $existing_containers -lt $total_services ]]; then
        print_header "Schritt 2: Fehlende Container erstellen und vorhandene starten"

        if [[ $existing_containers -gt 0 ]]; then
            for_each_instance_container start_existing _instance_verbose_started _instance_verbose_start_failed
        fi

        cd "$MOODLE_DOCKER_DIR"

        if $pathtobin up -d; then
            print_success "Docker Container erstellt und gestartet"
        else
            print_error "Fehler beim Erstellen/Starten der Docker Container"
            exit 1
        fi
    else
        print_header "Schritt 2: Existierende Docker Container starten"

        for_each_instance_container start_existing _instance_verbose_started _instance_verbose_start_failed

        if [[ $instance_container_fail -gt 0 ]]; then
            cd "$MOODLE_DOCKER_DIR"
            if $pathtobin up -d; then
                print_success "Docker Container gestartet"
            else
                print_error "Fehler beim Starten der Docker Container"
                exit 1
            fi
        elif [[ $instance_container_ok -eq $total_services ]]; then
            print_success "Alle Container gestartet ($instance_container_ok/$total_services)"
        elif [[ $instance_container_ok -gt 0 ]]; then
            print_success "Container gestartet ($instance_container_ok/$total_services)"
        else
            print_success "Alle Container laufen bereits ($total_services/$total_services)"
        fi
    fi
}

interactive_start_docker_full_mode() {
    if [[ "$container_mode" =~ ^[rR]$ ]]; then
        print_header "Schritt 2: Docker Container neu aufbauen"
    else
        print_header "Schritt 2: Docker Container starten"
    fi

    if [[ ! -d "$MOODLE_DOCKER_DIR" ]]; then
        print_error "Moodle-Docker Verzeichnis nicht gefunden: $MOODLE_DOCKER_DIR"
        exit 1
    fi

    cd "$MOODLE_DOCKER_DIR"

    if $pathtobin up -d; then
        print_success "Docker Container gestartet"
    else
        print_error "Fehler beim Starten der Docker Container"
        exit 1
    fi
}

interactive_step_wait_for_db() {
    local wait_for_db_script

    if [[ "$do_wait_db" != "true" ]]; then
        return 0
    fi

    print_header "Schritt 3: Auf Datenbank warten"

    wait_for_db_script="$MOODLE_DOCKER_DIR/bin/moodle-docker-wait-for-db"

    if [[ ! -f "$wait_for_db_script" ]]; then
        print_error "Wait-for-db Skript nicht gefunden: $wait_for_db_script"
        exit 1
    fi

    cd "$MOODLE_DOCKER_DIR"

    if bash "$wait_for_db_script"; then
        print_success "Datenbank ist bereit"
    else
        print_error "Fehler beim Warten auf die Datenbank"
        exit 1
    fi
}

interactive_step_init_moodle() {
    local init_flags=(-m)

    if [[ "$do_init" != "true" ]]; then
        return 0
    fi

    print_header "Schritt 4: Moodle Datenbank initialisieren"

    cd "$CONTROLDIR"

    if [[ "$do_init_behat" == "true" ]]; then
        init_flags+=(-b)
    fi

    if ./bin/moodle-docker-init.sh "${init_flags[@]}"; then
        print_success "Moodle Datenbank initialisiert"
        if [[ "$do_init_behat" == "true" ]]; then
            print_success "Behat Testing Environment initialisiert"
        fi
    else
        print_error "Fehler beim Initialisieren der Moodle Datenbank"
        exit 1
    fi
}

interactive_execute_setup_steps() {
    interactive_step_prepare_config
    interactive_step_set_env
    interactive_step_start_docker
    interactive_step_wait_for_db
    interactive_step_init_moodle
}

interactive_print_final_summary() {
    local total_count=${#MOODLE_DOCKER_SERVICES[@]}

    if [[ "$exit_only" == "true" ]]; then
        print_header "Abgebrochen"
    elif [[ "$skip_setup" == "true" ]]; then
        print_header "Container laufen bereits"
    else
        print_header "Setup abgeschlossen!"
    fi

    echo
    print_info "=== Konfiguration ==="
    echo "Instance name:    $instancename"
    echo "Instance path:    $instancepath"
    if [[ -n "${custom_root_prefix:-}" ]]; then
        echo "Root prefix:      $custom_root_prefix"
    fi
    echo "Cluster:          $cluster"
    echo "Moodle Version:   $version"
    echo "PHP Version:      $php"
    echo "Database:         $database"
    echo "Selenium browser: $browser"
    if [[ "$do_init_behat" == "true" ]]; then
        echo "Behat initialized: Yes"
    else
        echo "Behat initialized: No"
    fi
    echo
    print_info "=== URLs und Ports ==="
    echo -e "Webserver URL:    \033[1m\033[93m$webserver_url\033[39m\033[0m"
    echo -e "VNC Port:         \033[1m${bindto}:${vncport}\033[0m"
    echo -e "DB Port:          \033[1m${bindto}:${dbport}\033[0m"
    echo

    print_info "=== Container Status ==="
    if [[ "$container_mode" =~ ^[jJ]$ ]] || [[ "$skip_setup" == "true" ]] || [[ "$exit_only" == "true" ]]; then
        count_running_instance_containers

        if [[ $running_count -eq $total_count ]]; then
            print_success "Alle Container laufen ($running_count/$total_count)"
        else
            print_error "Einige Container laufen nicht ($running_count/$total_count)"
        fi

        echo
        echo "Laufende Container:"
        for_each_instance_container status _instance_verbose_status_running _instance_verbose_status_stopped
    else
        if [[ -n "$pathtobin" ]] && [[ -f "$pathtobin" ]]; then
            if $pathtobin ps | grep -q "Up"; then
                print_success "Alle Container laufen"
                $pathtobin ps
            else
                print_error "Einige Container laufen nicht"
                $pathtobin ps
            fi
        else
            print_error "Docker-Compose Skript nicht gefunden"
        fi
    fi

    echo
    if [[ "$exit_only" == "true" ]]; then
        print_success "Script beendet."
    elif [[ "$skip_setup" == "true" ]]; then
        print_success "Keine Änderungen vorgenommen."
    else
        print_success "Setup erfolgreich abgeschlossen!"
    fi
    echo
}
