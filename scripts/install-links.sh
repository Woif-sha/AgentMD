#!/usr/bin/env bash
set -euo pipefail

repository_root="${1:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}"
user_profile="${2:-${HOME:?HOME is not set}}"
source "$(dirname -- "${BASH_SOURCE[0]}")/instructions.sh"
backup_root="$user_profile/.agentmd-backups/$(date +%Y%m%d-%H%M%S)"
temp_dir=$(mktemp -d)
trap 'rm -rf -- "$temp_dir"' EXIT

backup_file() {
    local file=$1
    local relative_path=${file#"$user_profile"/}
    local backup_path="$backup_root/$relative_path"

    mkdir -p -- "$(dirname -- "$backup_path")"
    cp -L -- "$file" "$backup_path"
    echo "Backed up: $file -> $backup_path"
}

repository_root=$(readlink -f -- "$repository_root")
authoritative_file="$repository_root/global/AGENTS.md"
load_instruction_template "$authoritative_file"

actions=()
links=()
targets=()

plan_entry() {
    local kind=$1
    local link=$2
    local target=$3
    local expected_target
    local actual_target
    local updated="$temp_dir/updated-${#actions[@]}"
    local action

    if [[ ! -f "$target" ]]; then
        echo "Managed source does not exist: $target" >&2
        return 1
    fi
    expected_target=$(readlink -f -- "$target")

    if [[ -L "$link" ]]; then
        actual_target=$(readlink -f -- "$link" || true)
        if [[ "$actual_target" != "$expected_target" ]]; then
            echo "Refusing to replace an unexpected symbolic link: $link -> $actual_target" >&2
            return 1
        fi
    elif [[ -e "$link" && ! -f "$link" ]]; then
        echo "Expected a file or symbolic link: $link" >&2
        return 1
    fi

    if [[ "$kind" == Instruction ]]; then
        action=WriteInstruction
        if [[ ! -e "$link" || -L "$link" ]]; then
            printf '%s' "$template" > "$updated"
        else
            if ! render_instruction "$link" > "$updated"; then
                backup_file "$link"
                return 1
            fi
            if [[ $(stat -c %h -- "$link") == 1 ]] && cmp -s -- "$link" "$updated"; then
                action=UnchangedCopy
            fi
        fi
    elif [[ -L "$link" ]]; then
        action=UnchangedLink
    elif [[ ! -e "$link" ]]; then
        action=CreateLink
    elif cmp -s -- "$link" "$target"; then
        action=UnchangedCopy
    else
        action=UpdateRuleCopy
    fi

    actions+=("$action")
    links+=("$link")
    targets+=("$target")
}

plan_entry Instruction "$user_profile/.codex/AGENTS.md" "$authoritative_file"
plan_entry Instruction "$user_profile/.claude/CLAUDE.md" "$repository_root/global/CLAUDE.md"

while IFS= read -r -d '' rule_file; do
    rule_name=$(basename -- "$rule_file")
    plan_entry Rule "$user_profile/.codex/rules/$rule_name" "$rule_file"
    plan_entry Rule "$user_profile/.claude/rules/$rule_name" "$rule_file"
done < <(find "$repository_root/global/rules" -maxdepth 1 -type f -name '*.md' -print0 | sort -z)

for index in "${!actions[@]}"; do
    action=${actions[$index]}
    link=${links[$index]}
    target=${targets[$index]}

    case "$action" in
        CreateLink)
            mkdir -p -- "$(dirname -- "$link")"
            ln -s -- "$target" "$link"
            echo "Linked: $link -> $target"
            ;;
        WriteInstruction)
            mkdir -p -- "$(dirname -- "$link")"
            updated="$temp_dir/updated-$index"
            if [[ -f "$link" ]]; then
                backup_file "$link"
                if [[ ! -L "$link" ]]; then
                    chmod --reference="$link" "$updated"
                fi
            fi
            mv -T -- "$updated" "$link"
            echo "Installed independent instruction: $link"
            ;;
        UpdateRuleCopy)
            backup_file "$link"
            cp -- "$target" "$link"
            echo "Updated managed rule copy: $link"
            ;;
        UnchangedLink)
            echo "Already linked: $link -> $target"
            ;;
        UnchangedCopy)
            echo "Managed copy is current: $link"
            ;;
    esac
done
