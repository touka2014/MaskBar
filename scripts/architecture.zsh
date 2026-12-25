# Validate before using an architecture in a path, triple or command.
validate_arch() {
    case "$1" in
        arm64|x86_64|universal) ;;
        *) print -u2 "Expected arm64, x86_64 or universal"; exit 2 ;;
    esac
}
