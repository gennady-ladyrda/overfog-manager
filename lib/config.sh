#!/bin/sh

config_profile() {
    jq -e --arg name "$2" --arg country "$3" '
        .outbounds as $outbounds
        | [$outbounds[] | select(.tag == "overfog")] as $roots
        | select(($roots | length) == 1)
        | $roots[0] as $root
        | {name: $name, country: $country, outbound: $root}
        | if $root.type == "urltest" then
            .members = [
                $root.outbounds[] as $tag
                | $outbounds[] | select(.tag == $tag)
            ]
          else . end
    ' "$1"
}

generate_candidate() {
    base_config="$1"
    profile="$2"
    output="$3"

    jq -e --slurpfile profile "$profile" '
        $profile[0] as $new
        | [.outbounds[] | select(.tag == "overfog")] as $roots
        | select(($roots | length) == 1)
        | (if $roots[0].type == "urltest" then
            [$roots[0].outbounds[] | select(startswith("overfog-urltest-"))]
          else [] end) as $old_members
        | .outbounds |= (
            map(select(.tag as $tag | ($old_members | index($tag)) == null))
            | map(if .tag == "overfog" then $new.outbound else . end)
            | . as $retained
            | ($new.members // []) as $members
            | if any($members[]; .tag as $tag | any($retained[]; .tag == $tag))
              then error("group member tag collides with an existing outbound")
              else . + $members end
          )
        | .log = ((.log // {}) | if .level == null then .level = "info" else . end)
    ' "$base_config" > "$output"
}
