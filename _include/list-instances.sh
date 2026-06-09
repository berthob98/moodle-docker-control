#!/bin/bash

###################################
### list Moodle instances under wwwrootbase
###################################

# shellcheck source=instance-paths.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/instance-paths.sh"
# shellcheck source=output-format.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/output-format.sh"

# Print a table of instances found under wwwrootbase.
list_moodle_instances() {
    local sites_dir prefix dir dirname_part suffix instance_path
    local rows=()
    local prefix_display version cluster
    local col_prefix=6 col_version=7 col_cluster=7 col_dirname=6 col_path=4
    local w_prefix w_version w_cluster w_dirname w_path
    local row header_line rule_line

    if [[ -z "$wwwrootbase" ]]; then
        echo "Fehler: wwwrootbase ist nicht gesetzt." >&2
        return 1
    fi

    if [[ "$wwwrootbase" != */ ]]; then
        wwwrootbase="${wwwrootbase}/"
    fi

    sites_dir=$(dirname "$wwwrootbase")
    prefix=$(basename "${wwwrootbase%/}")

    if ! instance_collect_wwwroots; then
        echo "Fehler: wwwrootbase ist nicht gesetzt." >&2
        return 1
    fi

    print_section_title "WWW roots"

    if [[ ${#INSTANCE_WWWROOT_DIRS[@]} -eq 0 ]]; then
        if [[ ! -d "$sites_dir" ]]; then
            print_muted "Keine Instanzen gefunden (Verzeichnis fehlt: $sites_dir)."
        else
            print_muted "Keine Instanzen gefunden unter: ${sites_dir}/${prefix}*"
        fi
        return 0
    fi

    for dir in "${INSTANCE_WWWROOT_DIRS[@]}"; do
        instance_path="$dir"
        dirname_part=$(basename "$dir")
        suffix="${dirname_part#"$prefix"}"

        if ! instance_parse_dir_suffix "$suffix"; then
            prefix_display="?"
            version="?"
            cluster="?"
        else
            prefix_display="$(instance_list_prefix_display "$INSTANCE_PARSED_CUSTOM_ROOT_PREFIX")"
            version="$INSTANCE_PARSED_VERSION"
            cluster="$INSTANCE_PARSED_CLUSTER"
        fi

        rows+=("${prefix_display}|${version}|${cluster}|${dirname_part}|${instance_path}")

        (( ${#prefix_display} > col_prefix )) && col_prefix=${#prefix_display}
        (( ${#version} > col_version )) && col_version=${#version}
        (( ${#cluster} > col_cluster )) && col_cluster=${#cluster}
        (( ${#dirname_part} > col_dirname )) && col_dirname=${#dirname_part}
        (( ${#instance_path} > col_path )) && col_path=${#instance_path}
    done

    w_prefix=$((col_prefix > 6 ? col_prefix : 6))
    w_version=$((col_version > 7 ? col_version : 7))
    w_cluster=$((col_cluster > 7 ? col_cluster : 7))
    w_dirname=$((col_dirname > 6 ? col_dirname : 6))
    w_path=$((col_path > 4 ? col_path : 4))

    header_line=$(printf "%-${w_prefix}s  %-${w_version}s  %-${w_cluster}s  %-${w_dirname}s  %-${w_path}s" \
        "PREFIX" "VERSION" "CLUSTER" "DIRNAME" "PATH")
    rule_line=$(printf "%-$((w_prefix + w_version + w_cluster + w_dirname + w_path + 8))s" | tr ' ' '-')

    print_table_header_line "$header_line"
    print_table_rule "$rule_line"

    for row in "${rows[@]}"; do
        IFS='|' read -r prefix_display version cluster dirname_part instance_path <<< "$row"
        if _ui_color_enabled; then
            printf "%-${w_prefix}s  %-${w_version}s  %-${w_cluster}s  " \
                "$prefix_display" "$version" "$cluster"
            if [[ "$version" == "?" ]]; then
                _ui_wrap "33" "$(printf "%-${w_dirname}s" "$dirname_part")"
            else
                _ui_wrap "1" "$(printf "%-${w_dirname}s" "$dirname_part")"
            fi
            printf "  "
            _ui_wrap "2" "$instance_path"
            echo
        else
            printf "%-${w_prefix}s  %-${w_version}s  %-${w_cluster}s  %-${w_dirname}s  %-${w_path}s\n" \
                "$prefix_display" "$version" "$cluster" "$dirname_part" "$instance_path"
        fi
    done

    echo
    print_instance_count "${#rows[@]}" "${sites_dir}/${prefix}*"
    return 0
}
