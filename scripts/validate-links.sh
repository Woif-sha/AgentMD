#!/usr/bin/env bash
set -euo pipefail

repository_root="${1:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}"
user_profile="${2:-${HOME:?HOME is not set}}"
source "$(dirname -- "${BASH_SOURCE[0]}")/instructions.sh"
markdown_count=0
temp_dir=$(mktemp -d)
trap 'rm -rf -- "$temp_dir"' EXIT

validate_link() {
    local link=$1
    local target=$2
    local actual_target
    local expected_target

    if [[ ! -L "$link" ]]; then
        echo "Expected a symbolic link: $link" >&2
        return 1
    fi

    actual_target=$(readlink -f -- "$link" || true)
    expected_target=$(readlink -f -- "$target")
    if [[ "$actual_target" != "$expected_target" ]]; then
        echo "Unexpected target for $link: $actual_target (expected $expected_target)" >&2
        return 1
    fi

    echo "Valid repository link: $link -> $target"
}

validate_installed_file() {
    local kind=$1
    local link=$2
    local target=$3
    local index=$4
    local actual_target
    local expected_target
    local expected="$temp_dir/expected-$index"

    if [[ ! -e "$link" && ! -L "$link" ]] || [[ -d "$link" ]]; then
        echo "Expected an installed file or symbolic link: $link" >&2
        return 1
    fi

    if [[ "$kind" == instruction ]]; then
        if [[ -L "$link" || ! -f "$link" || $(stat -c %h -- "$link") != 1 ]]; then
            echo "Expected an independent instruction file: $link" >&2
            return 1
        fi
        render_instruction "$link" > "$expected"
        if ! cmp -s -- "$link" "$expected"; then
            echo "Outdated AgentMD instruction: $link" >&2
            return 1
        fi
        echo "Valid independent instruction: $link"
        return
    fi

    expected_target=$(readlink -f -- "$target")
    if [[ -L "$link" ]]; then
        actual_target=$(readlink -f -- "$link" || true)
        if [[ "$actual_target" != "$expected_target" ]]; then
            echo "Unexpected target for $link: $actual_target (expected $expected_target)" >&2
            return 1
        fi
        echo "Valid linked $kind: $link -> $target"
        return
    fi

    if ! cmp -s -- "$link" "$target"; then
        echo "Outdated managed rule copy: $link" >&2
        return 1
    fi
    echo "Valid managed rule copy: $link"
}

validate_destination() {
    local markdown_file=$1
    local line_number=$2
    local destination=$3
    local path_part
    local decoded_path
    local resolved_path

    destination=${destination#<}
    destination=${destination%>}
    if [[ "$destination" == \#* || "$destination" =~ ^[a-z][a-z0-9+.-]*: ]]; then
        return
    fi

    path_part=${destination%%[?#]*}
    if [[ -z "$path_part" ]]; then
        return
    fi

    printf -v decoded_path '%b' "${path_part//%/\\x}"
    if [[ "$decoded_path" == /* ]]; then
        resolved_path=$(readlink -m -- "$decoded_path")
    else
        resolved_path=$(readlink -m -- "$(dirname -- "$markdown_file")/$decoded_path")
    fi

    if [[ ! -e "$resolved_path" ]]; then
        echo "Broken Markdown link in ${markdown_file#"$repository_root"/}:$line_number: $destination" >&2
        return 1
    fi
}

validate_markdown_file() {
    local markdown_file=$1
    local fence_pattern='^[[:space:]]*(```|~~~)'
    local reference_pattern='^[[:space:]]{0,3}\[[^]]+\]:[[:space:]]*(<[^>]+>|[^[:space:]]+)'
    local inline_pattern="!?\\[[^]]*\\]\\((<[^>]+>|[^[:space:])]+)([[:space:]]+[\"'][^\"']*[\"'])?\\)"
    local line
    local remainder
    local destination
    local match
    local line_number=0
    local in_fence=false

    while IFS= read -r line || [[ -n "$line" ]]; do
        ((line_number += 1))
        if [[ "$line" =~ $fence_pattern ]]; then
            if [[ "$in_fence" == true ]]; then in_fence=false; else in_fence=true; fi
            continue
        fi
        if [[ "$in_fence" == true ]]; then continue; fi

        if [[ "$line" =~ $reference_pattern ]]; then
            validate_destination "$markdown_file" "$line_number" "${BASH_REMATCH[1]}"
        fi

        remainder=$line
        while [[ "$remainder" =~ $inline_pattern ]]; do
            destination=${BASH_REMATCH[1]}
            match=${BASH_REMATCH[0]}
            validate_destination "$markdown_file" "$line_number" "$destination"
            remainder=${remainder#*"$match"}
        done
    done < "$markdown_file"
}

repository_root=$(readlink -f -- "$repository_root")
authoritative_file="$repository_root/global/AGENTS.md"
load_instruction_template "$authoritative_file"

validate_link "$repository_root/CLAUDE.md" "$repository_root/AGENTS.md"
validate_link "$repository_root/global/CLAUDE.md" "$authoritative_file"

installed_index=0
validate_installed_file instruction "$user_profile/.codex/AGENTS.md" "$authoritative_file" "$((installed_index += 1))"
validate_installed_file instruction "$user_profile/.claude/CLAUDE.md" "$repository_root/global/CLAUDE.md" "$((installed_index += 1))"

while IFS= read -r -d '' rule_file; do
    rule_name=$(basename -- "$rule_file")
    validate_installed_file rule "$user_profile/.codex/rules/$rule_name" "$rule_file" "$((installed_index += 1))"
    validate_installed_file rule "$user_profile/.claude/rules/$rule_name" "$rule_file" "$((installed_index += 1))"
done < <(find "$repository_root/global/rules" -maxdepth 1 -type f -name '*.md' -print0 | sort -z)

while IFS= read -r -d '' markdown_file; do
    validate_markdown_file "$markdown_file"
    ((markdown_count += 1))
done < <(find "$repository_root" -type f -name '*.md' -print0)

echo "Valid local Markdown links in $markdown_count files"
