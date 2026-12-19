# Shared model detection; no write to firmware settings.
banana_profile() {
    case "${1,,}:${2,,}" in
        *plus*|*rgds+*) BALATRO_BANANA_W=1024; BALATRO_BANANA_H=768 ;;
        *rgds*|*rg\ ds*) BALATRO_BANANA_W=640; BALATRO_BANANA_H=480 ;;
        *) return 1 ;;
    esac
    export BALATRO_BANANA_W BALATRO_BANANA_H
}
banana_ui_language() {
    local lang
    lang=$(sed -n 's/^[[:space:]]*language[[:space:]]*=[[:space:]]*\([^[:space:]#]*\).*/\1/p' "$1" 2>/dev/null | tail -n 1)
    case "$lang" in ko|ko_KR|ko-KR) printf ko ;; *) printf en ;; esac
}
