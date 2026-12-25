# Source from a build that owns a private staging directory inside task_dist.
# Keep the lock until rollback or cleanup has finished.
source "${${(%):-%x}:A:h}/architecture.zsh"
task_arch="${MASKBAR_ARCH:-$(uname -m)}"
validate_arch "$task_arch"
task_artifacts=(MaskBar.app "MaskBar-macOS-${task_arch}.zip" SHA256SUMS.txt)
task_publishing=0
cleanup_publication() {
    local name
    if (( task_publishing )); then
        for name in "$task_artifacts[@]"; do
            if [[ ! -e "$task_stage/$name" && -e "$task_dist/$name" ]]; then
                /bin/mv "$task_dist/$name" "$task_stage/$name" || return 1
            fi
            if [[ -e "$task_stage/old/$name" ]]; then
                /bin/mv "$task_stage/old/$name" "$task_dist/$name" || return 1
            fi
        done
    fi
    rm -rf -- "$task_stage"
}
trap 'cleanup_publication || print -u2 "Recovery files: $task_stage"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

publish_artifacts() {
    # Explicit exits keep the EXIT trap active when a nested command fails.
    local name
    (cd "$task_stage" && /usr/bin/shasum -a 256 "$task_artifacts[2]" > SHA256SUMS.txt) || exit 1
    mkdir "$task_stage/old" || exit 1
    zmodload zsh/system || exit 1
    [[ ! -L "$task_dist/.maskbar-publish.lock" ]] || exit 1
    : >> "$task_dist/.maskbar-publish.lock" || exit 1
    zsystem flock "$task_dist/.maskbar-publish.lock" || exit 1
    for name in "$task_dist"/MaskBar-macOS-*.zip(N:t); do
        if [[ "$name" != "$task_artifacts[2]" ]]; then
            print -u2 "Use a separate output directory for each architecture."
            exit 1
        fi
    done
    for name in "$task_artifacts[@]"; do
        [[ -e "$task_stage/$name" && ! -L "$task_dist/$name" ]] || exit 1
        [[ "$name" == MaskBar.app || ! -d "$task_dist/$name" ]] || exit 1
    done
    task_publishing=1
    for name in "$task_artifacts[@]"; do
        if [[ -e "$task_dist/$name" ]]; then
            mv "$task_dist/$name" "$task_stage/old/$name" || exit 1
        fi
        mv "$task_stage/$name" "$task_dist/$name" || exit 1
    done
    task_publishing=0
}
