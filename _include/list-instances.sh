#!/bin/bash

###################################
### list Moodle instances under wwwrootbase
###################################

# shellcheck source=instance-paths.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/instance-paths.sh"
# shellcheck source=output-format.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/output-format.sh"

# Build table rows: prefix|version|cluster|dirname|path
_list_build_wwwroot_rows() {
    local -n out_rows=$1
    local dir dirname_part suffix instance_path prefix_display version cluster prefix

    out_rows=()

    if ! prefix=$(instance_wwwroot_dir_prefix); then
        return 1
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

        out_rows+=("${prefix_display}|${version}|${cluster}|${dirname_part}|${instance_path}")
    done

    return 0
}

# Print wwwroot table. Optional index column (#) and PATH column.
_list_print_wwwroot_table() {
    local -n table_rows=$1
    local with_index="${2:-0}"
    local with_path="${3:-1}"
    local row index prefix_display version cluster dirname_part instance_path
    local col_index=1 col_prefix=6 col_version=7 col_cluster=7 col_dirname=6 col_path=4
    local w_index w_prefix w_version w_cluster w_dirname w_path
    local header_line rule_line total_width row_num=0

    if [[ ${#table_rows[@]} -eq 0 ]]; then
        return 0
    fi

    for row in "${table_rows[@]}"; do
        IFS='|' read -r prefix_display version cluster dirname_part instance_path <<< "$row"
        (( ${#prefix_display} > col_prefix )) && col_prefix=${#prefix_display}
        (( ${#version} > col_version )) && col_version=${#version}
        (( ${#cluster} > col_cluster )) && col_cluster=${#cluster}
        (( ${#dirname_part} > col_dirname )) && col_dirname=${#dirname_part}
        if [[ "$with_path" == 1 ]]; then
            (( ${#instance_path} > col_path )) && col_path=${#instance_path}
        fi
    done

    if [[ "$with_index" == 1 ]]; then
        col_index=${#table_rows[@]}
        (( col_index < 1 )) && col_index=1
        w_index=${#col_index}
        (( w_index < 1 )) && w_index=1
    fi

    w_prefix=$((col_prefix > 6 ? col_prefix : 6))
    w_version=$((col_version > 7 ? col_version : 7))
    w_cluster=$((col_cluster > 7 ? col_cluster : 7))
    w_dirname=$((col_dirname > 6 ? col_dirname : 6))
    w_path=$((col_path > 4 ? col_path : 4))

    total_width=$((w_prefix + w_version + w_cluster + w_dirname + 6))
    if [[ "$with_index" == 1 ]]; then
        total_width=$((total_width + w_index + 2))
    fi
    if [[ "$with_path" == 1 ]]; then
        total_width=$((total_width + w_path + 2))
    fi

    if [[ "$with_index" == 1 && "$with_path" == 1 ]]; then
        header_line=$(printf "%${w_index}s  %-${w_prefix}s  %-${w_version}s  %-${w_cluster}s  %-${w_dirname}s  %-${w_path}s" \
            "#" "PREFIX" "VERSION" "CLUSTER" "DIRNAME" "PATH")
    elif [[ "$with_index" == 1 ]]; then
        header_line=$(printf "%${w_index}s  %-${w_prefix}s  %-${w_version}s  %-${w_cluster}s  %-${w_dirname}s" \
            "#" "PREFIX" "VERSION" "CLUSTER" "DIRNAME")
    elif [[ "$with_path" == 1 ]]; then
        header_line=$(printf "%-${w_prefix}s  %-${w_version}s  %-${w_cluster}s  %-${w_dirname}s  %-${w_path}s" \
            "PREFIX" "VERSION" "CLUSTER" "DIRNAME" "PATH")
    else
        header_line=$(printf "%-${w_prefix}s  %-${w_version}s  %-${w_cluster}s  %-${w_dirname}s" \
            "PREFIX" "VERSION" "CLUSTER" "DIRNAME")
    fi

    rule_line=$(printf "%-${total_width}s" | tr ' ' '-')

    print_table_header_line "$header_line"
    print_table_rule "$rule_line"

    for row in "${table_rows[@]}"; do
        IFS='|' read -r prefix_display version cluster dirname_part instance_path <<< "$row"
        ((row_num++))

        if _ui_color_enabled; then
            if [[ "$with_index" == 1 ]]; then
                printf "%${w_index}d  " "$row_num"
            fi
            printf "%-${w_prefix}s  %-${w_version}s  %-${w_cluster}s  " \
                "$prefix_display" "$version" "$cluster"
            if [[ "$version" == "?" ]]; then
                _ui_wrap "33" "$(printf "%-${w_dirname}s" "$dirname_part")"
            else
                _ui_wrap "1" "$(printf "%-${w_dirname}s" "$dirname_part")"
            fi
            if [[ "$with_path" == 1 ]]; then
                printf "  "
                _ui_wrap "2" "$instance_path"
            fi
            echo
        else
            if [[ "$with_index" == 1 && "$with_path" == 1 ]]; then
                printf "%${w_index}d  %-${w_prefix}s  %-${w_version}s  %-${w_cluster}s  %-${w_dirname}s  %-${w_path}s\n" \
                    "$row_num" "$prefix_display" "$version" "$cluster" "$dirname_part" "$instance_path"
            elif [[ "$with_index" == 1 ]]; then
                printf "%${w_index}d  %-${w_prefix}s  %-${w_version}s  %-${w_cluster}s  %-${w_dirname}s\n" \
                    "$row_num" "$prefix_display" "$version" "$cluster" "$dirname_part"
            elif [[ "$with_path" == 1 ]]; then
                printf "%-${w_prefix}s  %-${w_version}s  %-${w_cluster}s  %-${w_dirname}s  %-${w_path}s\n" \
                    "$prefix_display" "$version" "$cluster" "$dirname_part" "$instance_path"
            else
                printf "%-${w_prefix}s  %-${w_version}s  %-${w_cluster}s  %-${w_dirname}s\n" \
                    "$prefix_display" "$version" "$cluster" "$dirname_part"
            fi
        fi
    done

    echo
}

# Print a table of instances found under wwwrootbase.
list_moodle_instances() {
    local sites_dir prefix
    local rows=()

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

    if ! _list_build_wwwroot_rows rows; then
        echo "Fehler: wwwrootbase ist nicht gesetzt." >&2
        return 1
    fi

    _list_print_wwwroot_table rows 0 1
    print_instance_count "${#rows[@]}" "${sites_dir}/${prefix}*"
    return 0
}

# Print a numbered wwwroot table for interactive selection (no PATH column).
print_wwwroot_selection_table() {
    local rows=()

    if ! _list_build_wwwroot_rows rows; then
        print_error "wwwrootbase ist nicht gesetzt."
        exit 1
    fi

    _list_print_wwwroot_table rows 1 0
}
