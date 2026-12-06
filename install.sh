#!/bin/bash
set -eo pipefail

#  All global variables first, grouped together but not well organized

REPO_OWNER="Mortally4421"
REPO_NAME="Dolphin_Mediainfo_Context_Menu"
BRANCH="main"
REPO_URL="https://github.com/$REPO_OWNER/$REPO_NAME"

BIN_DIR="$HOME/.local/bin"

SRC_DIR=""
NEW_DESKTOP=""

CHANGED=false

PM=""
DISTRO_NAME=""
DISTRO_ID=""


# Base directories (respect XDG_DATA_HOME if set)
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
SERVICE_DIRS=(
    "$DATA_HOME/kio/servicemenus"
    "$DATA_HOME/kio/servicemenu"
    "$HOME/.local/share/kio/servicemenus"
    "$HOME/.local/share/kio/servicemenu"
)

LEGACY_DIR="$DATA_HOME/kservices5/ServiceMenus"

BACKUP_ROOT="$DATA_HOME/mediainfo_menu.sh-backups"
# Timestamped folder for this run's backups
BACKUP_DIR="$BACKUP_ROOT/$(date +%Y%m%d-%H%M%S)"

LOG_DIR="$DATA_HOME/mediainfo-menu-logs"


# With -y/--yes, all confirmation prompts will automatically return "yes" including backup prompts. Mistral really wanted me to make sure it has your consent
ASSUME_YES=false
UNINSTALL=false
NO_CLEANUP=false
DELETE_BACKUPS=false
DELETE_LOGS=false
for arg in "$@"; do
    case "$arg" in
        -y|--yes) ASSUME_YES=true ;;
        --uninstall) UNINSTALL=true ;;
        --no-cleanup) NO_CLEANUP=true ;;
        --delete-backups) DELETE_BACKUPS=true ;;
        --delete-logs) DELETE_LOGS=true ;;
        -h|--help)
            echo "Usage: $0 [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  -y, --yes          Skip all confirmation prompts"
            echo "  --uninstall        Remove installed files"
            echo "  --no-cleanup       Skip cleanup of temporary files (for debugging)"
            echo "  --delete-backups   Delete old backup folders"
            echo "  --delete-logs      Delete validator log files"
            echo "  -h, --help         Show this help message"
            exit 0
            ;;
        *)
            echo "Unknown option: $arg"
            echo "Use -h or --help for usage information"
            exit 1
            ;;
    esac
done

#  Putting all functions at start of script for easier readability

# Ask a yes/no question. Returns success for yes. With --yes, always yes.
confirm() {
    if [ "$ASSUME_YES" = true ]; then
        return 0
    fi
    if [ ! -r /dev/tty ]; then
        return 1
    fi
    local reply
    read -r -p "$1 [y/N] " reply < /dev/tty
    [[ "$reply" =~ ^[Yy]$ ]]
}

#  cleans temp file directories safely and respecting --no-cleanup then exits with code 0 or 1
cleanup_and_exit() {
    local exit_code=$1
    local message=$2
    if [ -n "$message" ]; then
        echo "$message" >&2
    fi
    #  cleans temp directory for repo files
    if [ -n "$SRC_DIR" ] && [ -d "$SRC_DIR" ] && [ "$NO_CLEANUP" = false ]; then
        if ! rm -rf "$SRC_DIR" 2>/dev/null; then
        echo "Warning: Failed to clean up temporary directory $SRC_DIR" >&2
        fi
    fi
    #  cleans temp directory for .desktop file
    if [ -n "$NEW_DESKTOP" ] && [ -f "$NEW_DESKTOP" ] && [ "$NO_CLEANUP" = false ]; then
        if ! rm -f "$NEW_DESKTOP" 2>/dev/null; then
        echo "Warning: Failed to clean up temporary directory $NEW_DESKTOP" >&2
        fi
    fi
    exit $exit_code
}

delete_backups() {
    if [ ! -d "$BACKUP_ROOT" ]; then
        echo "No backups found."
        return 0
    fi

    local dirs=()
    while IFS= read -r -d '' dir; do
        dirs+=("$dir")
    done < <(find "$BACKUP_ROOT" -mindepth 1 -maxdepth 1 -type d \
        -name '[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]-[0-9][0-9][0-9][0-9][0-9][0-9]' -print0)

    if [ "${#dirs[@]}" -eq 0 ]; then
        echo "No backup folders found in $BACKUP_ROOT"
        return 0
    fi

    echo "Found ${#dirs[@]} backup folder(s) in $BACKUP_ROOT:"
    printf '  %s\n' "${dirs[@]}"

    if ! confirm "Delete these backup folders?"; then
        echo "No backups deleted."
        return 0
    fi

    for dir in "${dirs[@]}"; do
        rm -rf -- "$dir"
    done
    rmdir "$BACKUP_ROOT" 2>/dev/null || true

    echo "Deleted ${#dirs[@]} backup folder(s)."
}

delete_logs() {
    if [ ! -d "$LOG_DIR" ]; then
        echo "No log folder found."
        return 0
    fi

    local logs=()
    while IFS= read -r -d '' log; do
        logs+=("$log")
    done < <(find "$LOG_DIR" -mindepth 1 -maxdepth 1 -type f \
        -name 'desktop-validate-[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]-[0-9][0-9][0-9][0-9][0-9][0-9].log' -print0)

    if [ "${#logs[@]}" -eq 0 ]; then
        echo "No validator logs found in $LOG_DIR"
        return 0
    fi

    echo "Found ${#logs[@]} validator log(s) in $LOG_DIR:"
    printf '  %s\n' "${logs[@]}"

    if ! confirm "Delete these log files?"; then
        echo "No logs deleted."
        return 0
    fi

    for log in "${logs[@]}"; do
        rm -f -- "$log"
    done
    rmdir "$LOG_DIR" 2>/dev/null || true

    echo "Deleted ${#logs[@]} log file(s)."
}

check_dolphin() {
if ! command -v dolphin >/dev/null; then
    echo "Error: Dolphin is not installed. This script is not designed for your distribution or desktop environment."
    echo "It only installs a context menu for the Dolphin file manager, which is part of KDE Plasma."
    exit 1
fi
}

# Detect the distribution and package manager
detect_distro_PM() {
    if [ -f /etc/os-release ]; then
        . /etc/os-release
        DISTRO_NAME="${PRETTY_NAME:-$ID}"
        DISTRO_ID=" $ID $ID_LIKE "
    fi

    if [ "${ID:-}" = "steamos" ]; then
        PM="steamos"
    elif [ -e /run/ostree-booted ]; then
        PM="rpm-ostree"          # Bazzite, Silverblue, Kinoite and other immutable Fedora images
    else
        case "$DISTRO_ID" in
            *" fedora "*|*" rhel "*|*" centos "*) PM="dnf" ;;       # Fedora, Nobara
            *" debian "*|*" ubuntu "*)           PM="apt" ;;       # Debian, Ubuntu, Pop!_OS, Mint, Hannah Montana Linux (2026)
            *" arch "*|*" cachyos "*)            PM="pacman" ;;    # Arch, CachyOS, Manjaro, EndeavourOS
            *" suse "*|*" opensuse "*)           PM="zypper" ;;    # openSUSE
        esac
    fi
echo "$PM $DISTRO_NAME"
}

# Print the install command for the detected package manager
install_cmd() {
    case "$PM" in
        dnf)        echo "sudo dnf install $*" ;;
        rpm-ostree) echo "sudo rpm-ostree install $*   (then reboot)" ;;
        apt)        echo "sudo apt install $*" ;;
        pacman)     echo "sudo pacman -S $*" ;;
        steamos)    echo "sudo steamos-readonly disable && sudo pacman -S $*   (SteamOS updates may remove these, so repeat this after an update)" ;;
        zypper)     echo "sudo zypper install $*" ;;
        *)          echo "Install these packages with your distribution's package manager: $*" ;;
    esac
}

# Package name for qdbus, which differs between distributions
pkg_for_qdbus() {
    case "$PM" in
        dnf|rpm-ostree) echo "qt6-qttools" ;;
        pacman|steamos) echo "qt6-tools" ;;
        apt)            echo "qdbus-qt6" ;;
        zypper)         echo "libqt6-qttools" ;;
        *)              echo "qt6-tools" ;;
    esac
}

determine_service_dir() {
SERVICE_DIR="${SERVICE_DIRS[0]}"  # Use first service directory as default
if [ -z "$SERVICE_DIR" ]; then
    echo "Error: Could not determine service directory" >&2
    cleanup_and_exit 1
fi
}

# Check the generated desktop file. Print the report, and offer to save it if there are errors.
validate_desktop_file() {
    local file="$1"
    local output status=0

    if ! command -v desktop-file-validate >/dev/null; then
        echo "Note: desktop-file-validate is not installed, so the menu file was not checked."
        echo "  Install it with: $(install_cmd desktop-file-utils)"
        return 0
    fi

    output=$(desktop-file-validate "$file" 2>&1) || status=$?

    if [ -z "$output" ]; then
        echo "Menu file passed validation."
        return 0
    fi

    echo "Validator output for the menu file:"
    echo "$output"

    if [ "$status" -ne 0 ]; then
        echo "The validator reported errors. The install will continue, but the menu may not work correctly."
        echo "There are known warning about MimeType_Actions is present in group Desktop Entry, but the type is Service. These can be ignored"
        if confirm "Save this report to a log file?"; then
            mkdir -p "$LOG_DIR"
            local log="$LOG_DIR/desktop-validate-$(date +%Y%m%d-%H%M%S).log"
            printf '%s\n' "$output" > "$log"
            echo "Saved validator report to $log"
        fi
    fi

    return 0
}

# Function to ensure backup directory exists
ensure_backup_dir() {
    mkdir -p "$BACKUP_DIR"
}

# Install a file, or update it if it has changed. Old versions are backed up first.
update_file() {
    local new="$1"
    local dest="$2"
    local mode="$3"

    if [ ! -e "$dest" ]; then
        install -m "$mode" "$new" "$dest"
        echo "Installed: $dest"
        CHANGED=true
        return
    fi

    if cmp -s "$new" "$dest"; then
        echo "Up to date: $dest"
        return
    fi

    echo "Changed: $dest differs from the latest version. Replace it with the new version? The current version will be backed up to $BACKUP_DIR."
if ! confirm; then
    echo "Skipped: $dest (no changes made)"
    return
fi

echo "Creating backup of current version..."
ensure_backup_dir
cp -p "$dest" "$BACKUP_DIR/"
install -m "$mode" "$new" "$dest.tmp"
mv -f "$dest.tmp" "$dest"
echo "Updated: $dest (backup saved to $BACKUP_DIR)"
CHANGED=true
}

uninstall_files() {
    determine_service_dir
    local files_removed=0

    if [ -f "$BIN_DIR/mediainfo_menu.sh" ]; then
        rm -f "$BIN_DIR/mediainfo_menu.sh"
        files_removed=$((files_removed + 1))
    fi

    if [ -f "$SERVICE_DIR/mediainfo_actions.desktop" ]; then
        rm -f "$SERVICE_DIR/mediainfo_actions.desktop"
        files_removed=$((files_removed + 1))
    fi

    if [ "$files_removed" -gt 0 ]; then
        echo "Removed $files_removed files"
        CHANGED=true
    else
        echo "No files to remove"
    fi

    if ! refresh_kde_cache; then
        echo "Warning: Could not refresh KDE service menu cache"
        exit 1
    fi
}

# Function to refresh KDE service menu cache so changes apply
refresh_kde_cache() {
    if command -v kbuildsycoca6 >/dev/null; then
        echo "Refreshing KDE service menu cache (kbuildsycoca6)..."
        kbuildsycoca6 --noincremental
    elif command -v kbuildsycoca5 >/dev/null; then
        echo "Refreshing KDE service menu cache (kbuildsycoca5)..."
        kbuildsycoca5 --noincremental
    else
        echo "Warning: Could not find kbuildsycoca to refresh KDE service menu cache" >&2
        return 1
    fi
    return 0
}

if [ "$DELETE_BACKUPS" = true ]; then
    delete_backups
    exit 0
fi

if [ "$DELETE_LOGS" = true ]; then
    delete_logs
    exit 0
fi

check_dolphin

detect_distro_PM
read PM DISTRO_NAME <<< $(detect_distro_PM)
echo "Detected system: $DISTRO_NAME"

determine_service_dir

# Uninstall option
if [[ "$*" == *"--uninstall"* ]]; then
    echo "Uninstalling Dolphin MediaInfo context menu..."
    uninstall_files
    exit 0
fi


# Warn about missing tools and give install instructions
if ! command -v mediainfo >/dev/null; then
    echo "WARNING: mediainfo is not installed. The menu actions will not work until you install it."
    echo "  Install it with: $(install_cmd mediainfo)"
    cleanup_and_exit 1
fi
if ! command -v kdialog >/dev/null && ! command -v zenity >/dev/null && ! command -v yad >/dev/null; then
    echo "WARNING: no dialog tool found. The info windows and error messages need kdialog, zenity, or yad."
    echo "  On KDE Plasma, install kdialog: $(install_cmd kdialog)"
    echo "  On other desktops, install zenity: $(install_cmd zenity)"
    exit 1
fi

# Check for a clipboard tool: qdbus, then wl-clipboard, then xclip
CLIPBOARD_TOOL=""
if command -v qdbus >/dev/null; then
    CLIPBOARD_TOOL="qdbus"
elif command -v wl-copy >/dev/null; then
    CLIPBOARD_TOOL="wl-copy"
elif command -v xclip >/dev/null; then
    CLIPBOARD_TOOL="xclip"
else
    echo "Error: one of qdbus, wl-clipboard, or xclip must be installed for the copy actions."
    echo "Install one of them with one of these commands:"
    echo "  $(install_cmd "$(pkg_for_qdbus)")        (recommended on KDE Plasma)"
    echo "  $(install_cmd wl-clipboard)              (Wayland)"
    echo "  $(install_cmd xclip)                     (X11)"
    exit 1
fi
echo "Using clipboard tool: $CLIPBOARD_TOOL"

# Get the latest files, use the local copy if run from a clone, otherwise download them
SCRIPT_DIR=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi
if [ -n "$SCRIPT_DIR" ] && [ -f "$SCRIPT_DIR/mediainfo_menu.sh" ] && [ -f "$SCRIPT_DIR/mediainfo_actions.desktop.in" ]; then
    SRC_DIR="$SCRIPT_DIR"
else
    echo "Downloading the latest $REPO_NAME from GitHub..."
    SRC_DIR="$(mktemp -d)"
    if ! curl -fsSL "$REPO_URL/archive/refs/heads/$BRANCH.tar.gz" | tar -xz -C "$SRC_DIR" --strip-components=1; then
        echo "Error: Failed to download or extract files."
        cleanup_and_exit 1
    fi

    # Verify we got the required files after download
    if [ ! -f "$SRC_DIR/mediainfo_menu.sh" ] || [ ! -f "$SRC_DIR/mediainfo_actions.desktop.in" ]; then
        echo "Error: Downloaded archive is missing required files."
        echo "Expected files: mediainfo_menu.sh and mediainfo_actions.desktop.in"
        rm -rf "$SRC_DIR"
        cleanup_and_exit 1
    fi
fi

# Build and validate the desktop file for this user's home directory
NEW_DESKTOP="$(mktemp --suffix=.desktop)"
sed "s|@BINDIR@|$BIN_DIR|g" "$SRC_DIR/mediainfo_actions.desktop.in" > "$NEW_DESKTOP"

validate_desktop_file "$NEW_DESKTOP"

CHANGED=false
update_file "$SRC_DIR/mediainfo_menu.sh" "$BIN_DIR/mediainfo_menu.sh" 755
update_file "$NEW_DESKTOP" "$SERVICE_DIR/mediainfo_actions.desktop" 755



if ! mkdir -p "$BIN_DIR" "$SERVICE_DIR"; then
    echo "Error: Failed to create required directories" >&2
    cleanup_and_exit 1
fi

chmod 755 "$BIN_DIR/mediainfo_menu.sh"
chmod 755 "$SERVICE_DIR/mediainfo_actions.desktop"


if ! refresh_kde_cache; then
    echo "Warning: Could not refresh KDE service menu cache" >&2
    cleanup_and_exit 1
else
    if [ "$CHANGED" = true ]; then
        cleanup_and_exit 0 "Done. Restart Dolphin to use the updated menu."
    else
        cleanup_and_exit 0 "Done. Nothing needed to change."
    fi
fi



