# shellcheck shell=sh
# Expose system-installed Canon Control Center calibrated paper/foil profiles
# for interactive shells (including canon-print CLI).
if [ -d /usr/share/canon-cc/profiles ]; then
    case ":${CANON_CC_PROFILE_PATH:-}:" in
        *:/usr/share/canon-cc/profiles:*) ;;
        ::) export CANON_CC_PROFILE_PATH="/usr/share/canon-cc/profiles" ;;
        *) export CANON_CC_PROFILE_PATH="${CANON_CC_PROFILE_PATH}:/usr/share/canon-cc/profiles" ;;
    esac
fi
