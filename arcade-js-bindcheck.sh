#!/bin/bash
# Check and reorder USB joysticks based on physical path
# Execution: as root
# Example: ./usb-joystick-order.sh -run 6.1.4 6.1.2 6.1.3

# --- Default Settings ---
MAX_WAIT=5
POSTFIX="event-joystick"
USB_DRIVER_PATH="/sys/bus/usb/drivers/usb"
USB_DEV_PATH="/sys/bus/usb/devices"
INPUT_PATH="/dev/input/by-path"
DEFAULT_ID_LIST=""
# ------------------------

usage() {
    echo "Usage: $0 -run|-check|-list [id_list]"
    echo "       If [id_list] is omitted, DEFAULT_ID_LIST from settings will be used."
    exit 1
}

log() {
    echo "[$(date +'%H:%M:%S')] $*"
}

# Finds the real ID (e.g., 2-6.1.4) for an identifier like 6.1.4
find_real_id() {
    local partial="$1"
    local dev
    dev=$(ls -1 "$USB_DEV_PATH" 2>/dev/null | grep -E "^[0-9]+-${partial}$" | head -n1)
    if [[ -z "$dev" ]]; then
        echo "NOTFOUND"
    else
        echo "$dev"
    fi
}

# Finds the full symlink in /dev/input/by-path for an ID like 6.1.4
find_input_link() {
    local partial="$1"
    local link
    link=$(ls -1 "$INPUT_PATH" 2>/dev/null | grep "usb-0:${partial}:.*-${POSTFIX}$" | head -n1)
    if [[ -z "$link" ]]; then
        echo "NOTFOUND"
    else
        echo "$link"
    fi
}

# Returns the sorted list of joysticks (symlink -> event)
list_joysticks() {
    ls -1 "$INPUT_PATH" 2>/dev/null | grep "${POSTFIX}$" | sort
}

# Verifies if the current order matches the expected list
check_order() {
    local -n desired="$1"
    local prev_num=-1
    local id link target base num

    echo "Current order (link -> event):"

    for id in "${desired[@]}"; do
        link=$(find_input_link "$id")
        if [[ "$link" == "NOTFOUND" ]]; then
            log "WARNING: $id not found in /dev/input/by-path/"
            echo "  $id -> NOTFOUND"
            return 1
        fi

        target=$(readlink -f "$INPUT_PATH/$link" 2>/dev/null || true)
        if [[ -z "$target" ]]; then
            log "ERROR: unable to resolve symlink $INPUT_PATH/$link"
            echo "  $link -> UNKNOWN"
            return 1
        fi

        base=$(basename "$target")
        if [[ ! "$base" =~ ^event([0-9]+)$ ]]; then
            log "ERROR: unexpected target for $link : $target"
            echo "  $link -> INVALID($target)"
            return 1
        fi
        num=${BASH_REMATCH[1]}
        echo "  $link -> $base"

        if (( prev_num != -1 && num <= prev_num )); then
            # not ascending: wrong order
            return 1
        fi
        prev_num=$num
    done

    # if we are here, everything is in ascending order
    return 0
}

# Waits for a link (or pattern) to appear or disappear
wait_for_device() {
    local id="$1"
    local state="$2"  # "gone" or "present"
    local elapsed=0
    while (( elapsed < MAX_WAIT )); do
        if [[ "$state" == "gone" ]]; then
            ! find_input_link "$id" | grep -qv NOTFOUND && return 0
        else
            find_input_link "$id" | grep -qv NOTFOUND && return 0
        fi
        sleep 1
        ((elapsed++))
    done
    return 1
}

unbind_device() {
    local id="$1"
    local real
    real=$(find_real_id "$id")
    if [[ "$real" == "NOTFOUND" ]]; then
        log "Unable to unbind: $id not found"
        return 1
    fi
    echo "$real" > "$USB_DRIVER_PATH/unbind"
}

bind_device() {
    local id="$1"
    local real
    real=$(find_real_id "$id")
    if [[ "$real" == "NOTFOUND" ]]; then
        log "Unable to bind: $id not found"
        return 1
    fi
    echo "$real" > "$USB_DRIVER_PATH/bind"
}

### MAIN
[[ $EUID -ne 0 ]] && { echo "You must be root."; exit 1; }

# --- Load Local Settings ---
# Determine directory where the script is located
SCRIPT_DIR=$(dirname "$(readlink -f "$0")")
SETTINGS_FILE="$SCRIPT_DIR/arcade-js-bindcheck.settings"

if [[ -f "$SETTINGS_FILE" ]]; then
    # We use '.' instead of 'source' for POSIX compatibility, though bash supports both
    . "$SETTINGS_FILE"
    # Note: We echo manually because 'log' might use variables we just loaded or logic relies on it
    echo "[INFO] Loaded local settings from $SETTINGS_FILE"
fi
# ---------------------------

ACTION="$1"
shift || true
[[ -z "$ACTION" ]] && usage

case "$ACTION" in
    -list)
        echo "Found joysticks:"
        list_joysticks
        exit 0
        ;;
    -check|-run)
        if [[ $# -ge 1 ]]; then
            # User provided arguments
            IDS=("$@")
        elif [[ -n "$DEFAULT_ID_LIST" ]]; then
            # User provided no arguments, but default list exists
            log "No arguments provided. Using DEFAULT_ID_LIST: $DEFAULT_ID_LIST"
            # Convert space-separated string to array
            IDS=($DEFAULT_ID_LIST)
        else
            log "ERROR: No ID list provided and DEFAULT_ID_LIST is empty."
            usage
        fi
        ;;
    *)
        usage
        ;;
esac

# Current check
if [[ "$ACTION" == "-check" ]]; then
    if check_order IDS; then
        log "Order is correct."
        exit 0
    else
        log "Incorrect order."
        exit 1
    fi
fi

# Filter IDs actually present
FOUND_IDS=()
for id in "${IDS[@]}"; do
    link=$(find_input_link "$id")
    if [[ "$link" == "NOTFOUND" ]]; then
        log "WARNING: $id not found, it will be ignored."
    else
        FOUND_IDS+=("$id")
    fi
done

if [[ ${#FOUND_IDS[@]} -eq 0 ]]; then
    log "No valid devices found. Exiting."
    exit 1
fi

# Replace IDS with filtered list
IDS=("${FOUND_IDS[@]}")

# -run Mode
log "Checking initial order..."
if check_order IDS; then
    log "Order already correct. No action taken."
    exit 0
else
    log "Incorrect order, reordering in progress..."
fi

# Unbind all devices
for id in "${IDS[@]}"; do
    log "Unbinding $id..."
    unbind_device "$id"
done

# Wait for them to disappear
for id in "${IDS[@]}"; do
    log "Waiting for $id to disappear..."
    if ! wait_for_device "$id" "gone"; then
        log "WARNING: $id did not disappear within $MAX_WAIT seconds"
    fi
done

# Bind in desired order
for id in "${IDS[@]}"; do
    log "Binding $id..."
    bind_device "$id"
    log "Waiting for $id to reappear..."
    if ! wait_for_device "$id" "present"; then
        log "WARNING: $id did not reappear within $MAX_WAIT seconds"
    fi
done

# Final verification
log "Verifying final order..."
if check_order IDS; then
    log "Order correct after reordering."
    exit 0
else
    log "ERROR: order still incorrect after reordering."
    exit 2
fi
