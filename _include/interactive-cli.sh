#!/bin/bash

###################################
### CLI parsing for moodle-docker-interactive.sh
###################################

# Set SCRIPT_NAME before sourcing this file.

INTERACTIVE_MODE=run
CREATE_VERSION=""
CREATE_CLUSTER=""
CREATE_CUSTOM_ROOT_PREFIX=""
CREATE_GIT_REPO=""
LIST_CONTAINER_VERBOSE=0

interactive_usage() {
    cat <<EOF
Usage: ${SCRIPT_NAME} [command]

Start or interact with Moodle Docker instances (default).

Commands:
  (none)           Start Docker containers or interact with running containers
  root-list        List Moodle instance directories under wwwrootbase
  root-create      Clone Moodle into a new instance directory and install config.php
                   Usage: ${SCRIPT_NAME} root-create [-g <git-url>] [-c <cluster>] [-v <version>] [-r <prefix>]
  container-list   List Moodle Docker containers per instance (use -v for per-container detail)
  container-start  Choose a wwwroot, configure PHP/DB/browser, start containers
  container-exec   Choose a running instance and execute a container action
  status           Show wwwroots (root-list) and containers (container-list)
  config           Edit _localconfig.sh, install PATH wrapper, or install completions
  --help           Show this help message
EOF
}

_interactive_assert_single_mode() {
    if [[ "$INTERACTIVE_MODE" != "run" ]]; then
        echo "Fehler: Nur ein Befehl darf angegeben werden." >&2
        exit 1
    fi
}

parse_interactive_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --help|-h)
                interactive_usage
                exit 0
                ;;
            config)
                _interactive_assert_single_mode
                INTERACTIVE_MODE=config
                shift
                ;;
            root-list)
                _interactive_assert_single_mode
                INTERACTIVE_MODE=root_list
                shift
                ;;
            root-create)
                _interactive_assert_single_mode
                INTERACTIVE_MODE=root_create
                shift
                while [[ $# -gt 0 ]]; do
                    case "$1" in
                        -c)
                            if [[ -z "${2:-}" ]]; then
                                echo "Fehler: -c erwartet einen Cluster-Namen." >&2
                                exit 1
                            fi
                            CREATE_CLUSTER=$2
                            shift 2
                            ;;
                        -v)
                            if [[ -z "${2:-}" ]]; then
                                echo "Fehler: -v erwartet eine Versionsangabe." >&2
                                exit 1
                            fi
                            CREATE_VERSION=$2
                            shift 2
                            ;;
                        -r)
                            if [[ -z "${2:-}" ]]; then
                                echo "Fehler: -r erwartet einen custom root prefix." >&2
                                exit 1
                            fi
                            CREATE_CUSTOM_ROOT_PREFIX=$2
                            shift 2
                            ;;
                        -g)
                            if [[ -z "${2:-}" ]]; then
                                echo "Fehler: -g erwartet eine Git-Repository-URL." >&2
                                exit 1
                            fi
                            CREATE_GIT_REPO=$2
                            shift 2
                            ;;
                        -*)
                            echo "Fehler: Unbekannte Option für root-create: $1" >&2
                            exit 1
                            ;;
                        *)
                            echo "Fehler: Unerwartetes Argument für root-create: $1" >&2
                            exit 1
                            ;;
                    esac
                done
                ;;
            container-list)
                _interactive_assert_single_mode
                INTERACTIVE_MODE=container_list
                shift
                while [[ $# -gt 0 ]]; do
                    case "$1" in
                        -v|--verbose)
                            LIST_CONTAINER_VERBOSE=1
                            shift
                            ;;
                        -*)
                            echo "Fehler: Unbekannte Option für container-list: $1" >&2
                            exit 1
                            ;;
                        *)
                            echo "Fehler: Unerwartetes Argument für container-list: $1" >&2
                            exit 1
                            ;;
                    esac
                done
                ;;
            container-start)
                _interactive_assert_single_mode
                INTERACTIVE_MODE=container_start
                shift
                ;;
            container-exec)
                _interactive_assert_single_mode
                INTERACTIVE_MODE=container_exec
                shift
                ;;
            status)
                _interactive_assert_single_mode
                INTERACTIVE_MODE=status
                shift
                ;;
            --)
                shift
                break
                ;;
            -*)
                echo "Fehler: Unbekannte Option: $1" >&2
                echo "  (Nur --help verwendet --; Befehle z. B. root-list, root-create)" >&2
                echo >&2
                interactive_usage >&2
                exit 1
                ;;
            *)
                echo "Fehler: Unbekannter Befehl: $1" >&2
                echo >&2
                interactive_usage >&2
                exit 1
                ;;
        esac
    done
}

# Handle non-default modes; exits the process when done.
interactive_handle_mode() {
    case "$INTERACTIVE_MODE" in
        config)
            source "$CONTROLDIR/_include/interactive-ui.sh"
            # shellcheck source=config-editor.sh
            source "$CONTROLDIR/_include/config-editor.sh"
            config_command_interactive
            exit $?
            ;;
        root_list)
            source "$CONTROLDIR/_config/_localconfig.sh"
            source "$CONTROLDIR/_include/resolve-localconfig-paths.sh"
            # shellcheck source=list-instances.sh
            source "$CONTROLDIR/_include/list-instances.sh"
            list_moodle_instances
            exit $?
            ;;
        root_create)
            source "$CONTROLDIR/_include/_functions.sh"
            source "$CONTROLDIR/_config/_localconfig.sh"
            source "$CONTROLDIR/_include/resolve-localconfig-paths.sh"
            source "$CONTROLDIR/_include/instance-paths.sh"
            source "$CONTROLDIR/_include/interactive-ui.sh"
            # shellcheck source=create-instance.sh
            source "$CONTROLDIR/_include/create-instance.sh"
            create_moodle_instance "$CREATE_VERSION" "$CREATE_CLUSTER" "$CREATE_CUSTOM_ROOT_PREFIX" "$CREATE_GIT_REPO"
            exit $?
            ;;
        container_list)
            source "$CONTROLDIR/_config/_localconfig.sh"
            source "$CONTROLDIR/_include/resolve-localconfig-paths.sh"
            # shellcheck source=list-containers.sh
            source "$CONTROLDIR/_include/list-containers.sh"
            list_moodle_containers
            exit $?
            ;;
        container_start)
            # shellcheck source=interactive-start-container.sh
            source "$CONTROLDIR/_include/interactive-start-container.sh"
            interactive_start_container_mode
            exit $?
            ;;
        container_exec)
            # shellcheck source=interactive-container-exec.sh
            source "$CONTROLDIR/_include/interactive-container-exec.sh"
            interactive_container_exec_mode
            exit $?
            ;;
        status)
            source "$CONTROLDIR/_config/_localconfig.sh"
            source "$CONTROLDIR/_include/resolve-localconfig-paths.sh"
            # shellcheck source=list-instances.sh
            source "$CONTROLDIR/_include/list-instances.sh"
            # shellcheck source=list-containers.sh
            source "$CONTROLDIR/_include/list-containers.sh"
            list_moodle_instances || exit $?
            list_moodle_containers
            exit $?
            ;;
        run)
            return 0
            ;;
    esac
}
