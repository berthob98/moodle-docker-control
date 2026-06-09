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

interactive_usage() {
    cat <<EOF
Usage: ${SCRIPT_NAME} [option]

Start or interact with Moodle Docker instances (default).

Options:
  (none)              Start Docker containers or interact with running containers
  --list_root         List Moodle instance directories under wwwrootbase
  --create_root       Clone Moodle into a new instance directory and install config.php
                      Usage: ${SCRIPT_NAME} --create_root [-g <git-url>] [-c <cluster>] [-v <version>] [-r <prefix>]
  --list_container    List running and stopped Moodle Docker containers (two tables)
  --start_container   List wwwroots, pick DIRNAME, configure PHP/DB/browser, start containers
  --status            Show wwwroots (--list_root) and containers (--list_container)
  --config            View and edit values in _config/_localconfig.sh
  --help              Show this help message
EOF
}

_interactive_assert_single_mode() {
    if [[ "$INTERACTIVE_MODE" != "run" ]]; then
        echo "Fehler: Nur eine Option darf angegeben werden." >&2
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
            --config)
                _interactive_assert_single_mode
                INTERACTIVE_MODE=config
                shift
                ;;
            --list_root)
                _interactive_assert_single_mode
                INTERACTIVE_MODE=list_root
                shift
                ;;
            --create_root)
                _interactive_assert_single_mode
                INTERACTIVE_MODE=create_root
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
                            echo "Fehler: Unbekannte Option für --create_root: $1" >&2
                            exit 1
                            ;;
                        *)
                            echo "Fehler: Unerwartetes Argument für --create_root: $1" >&2
                            exit 1
                            ;;
                    esac
                done
                ;;
            --list_container)
                _interactive_assert_single_mode
                INTERACTIVE_MODE=list_container
                shift
                ;;
            --start_container)
                _interactive_assert_single_mode
                INTERACTIVE_MODE=start_container
                shift
                ;;
            --status)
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
                echo >&2
                interactive_usage >&2
                exit 1
                ;;
            *)
                echo "Fehler: Unerwartetes Argument: $1" >&2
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
            config_editor_interactive
            exit $?
            ;;
        list_root)
            source "$CONTROLDIR/_config/_localconfig.sh"
            source "$CONTROLDIR/_include/resolve-localconfig-paths.sh"
            # shellcheck source=list-instances.sh
            source "$CONTROLDIR/_include/list-instances.sh"
            list_moodle_instances
            exit $?
            ;;
        create_root)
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
        list_container)
            source "$CONTROLDIR/_config/_localconfig.sh"
            source "$CONTROLDIR/_include/resolve-localconfig-paths.sh"
            # shellcheck source=list-containers.sh
            source "$CONTROLDIR/_include/list-containers.sh"
            list_moodle_containers
            exit $?
            ;;
        start_container)
            # shellcheck source=interactive-start-container.sh
            source "$CONTROLDIR/_include/interactive-start-container.sh"
            interactive_start_container_mode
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
