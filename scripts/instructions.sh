# Read whole files so local line endings and missing final newlines survive a sync.
split_instruction() {
    local path=$1
    local start='<!-- AGENTMD_START -->'
    local end='<!-- AGENTMD_END -->'
    local text
    text=$(cat -- "$path" && printf .) || return 1
    text=${text%.}
    if [[ $text != *"$start"*"$end"* || $text == *"$start"*"$start"* || $text == *"$end"*"$end"* ]]; then
        echo "Expected one ordered AgentMD managed block in: $path" >&2
        return 1
    fi

    prefix=${text%%"$start"*}
    suffix=${text#*"$end"}
    block=${text#"$prefix"}
    block=${block%"$suffix"}
}

load_instruction_template() {
    local prefix block suffix
    split_instruction "$1"
    template_block=$block
    template=$block
    if [[ ! $prefix$suffix =~ [^[:space:]] ]]; then
        template=$prefix$block$suffix
    fi
}

render_instruction() {
    local prefix block suffix
    split_instruction "$1" || return 1
    if [[ $prefix$suffix =~ [^[:space:]] ]]; then
        printf '%s' "$prefix" "$template_block" "$suffix"
    else
        printf '%s' "$template"
    fi
}
