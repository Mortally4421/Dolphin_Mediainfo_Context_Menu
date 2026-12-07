#!/bin/bash
# https://github.com/Mortally4421/Dolphin_Mediainfo_Context_Menu/blob/main/README.md
# Copyright (C) 2026 Mortally4421
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program. If not, see <https://www.gnu.org/licenses/>.

set -uo pipefail

#  All global variables first, grouped together
# Repo variables
REPO_OWNER="Mortally4421"
REPO_NAME="Dolphin_Mediainfo_Context_Menu"
BRANCH="main"
REPO_URL="https://github.com/$REPO_OWNER/$REPO_NAME"

# Install directory variables
BIN_DIR="$HOME/.local/bin"
SRC_DIR=""
NEW_DESKTOP=""

# Distro variables
DISTRO_NAME=""
DISTRO_ID=""
PM=""

# Variables for update_file function
CHANGED=false
SKIPPED=false

# Base directory for Dolphin files
SERVICE_DIR="$HOME/.local/share/kio/servicemenus"

# Backup and log directories
LOG_DIR="$HOME/.local/share/mediainfo-menu-logs"
BACKUP_ROOT="$HOME/.local/share/mediainfo_menu.sh-backups"
# Timestamped folder for this run's backups
BACKUP_DIR="$BACKUP_ROOT/$(date +%Y%m%d-%H%M%S)"
SKIP_CLEANUP=false


# With -y/--yes, all confirmation prompts will automatically return "yes" including backup prompts.
ASSUME_YES=false
ASSUME_NO=false
UNINSTALL=false
NO_CLEANUP=false
DELETE_BACKUPS=false
DELETE_LOGS=false
for arg in "$@"; do
    case "$arg" in
        -y|--yes) ASSUME_YES=true ;;
        -n|--no) ASSUME_YES=true ;;
        --uninstall) UNINSTALL=true ;;
        --dev) BRANCH="Dev" ;;
        --no-cleanup) NO_CLEANUP=true ;;
        --delete-backups) DELETE_BACKUPS=true ;;
        --delete-logs) DELETE_LOGS=true ;;
        -h|--help)
            echo "Usage: $0 [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  -y, --yes          Skip all confirmation prompts with yes"
            echo "  -n, --no           Skip all confirmation prompts with no"
            echo "  --uninstall        Remove installed files"
            echo "  --dev              Install from the Dev branch instead of main"
            echo "  --no-cleanup       Skip cleanup of temporary files"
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
    local prompt=${1:-Continue?}
    local reply
    
    if [[ "$ASSUME_YES" = true && "$ASSUME_NO" = true ]]; then
        echo "Error: --yes and --no cannot be used together." >&2
        exit 1
    fi
    if [ "$ASSUME_YES" = true ]; then
        return 0
    fi
    if [ "$ASSUME_NO" = true ]; then
        return 1
    fi
    if ! read -r -p "$prompt [y/N] " reply < /dev/tty; then
        return 1
    fi
    [[ "$reply" =~ ^[Yy]$ ]]
}

# If automated install is selected, then echos the resulting prompt
confirm_prompt() {
if [ "$ASSUME_YES" = true ]; then
    echo "$prompt [y/N] y (--yes)"
    return 0
fi
if [ "$ASSUME_NO" = true ]; then
    echo "$prompt [y/N] n (--no)"
    return 1
fi
}

# Helper function for cleanup_and_exit
remove_temp_path() {
    local label=$1
    local path=$2

    if [ -z "$path" ]; then
        echo "No $label to clean up. None was created."
        return 0
    fi

    if [ ! -e "$path" ]; then
        echo "No $label to clean up. $path does not exist."
        return 0
    fi

    if rm -rf -- "$path"; then
        echo "Cleaned up $label: $path"
    else
        echo "Warning: Failed to clean up $label: $path" >&2
    fi
}

#  Called by trap, respects --no-cleanup, cleans temp files safely, then exits with code passed from elsewhere
cleanup_and_exit() {
    local exit_code=${1:-1}
    local message=${2:-}

    trap - EXIT

    if [ -n "$message" ]; then
        echo "$message" >&2
    fi

    if [ "$NO_CLEANUP" = true ] || [ "$SKIP_CLEANUP" = true ]; then
        exit "$exit_code"
    fi

    # Clean up temporary files created during the install
    remove_temp_path "temporary directory" "$SRC_DIR"
    remove_temp_path "desktop file" "$NEW_DESKTOP"

    exit "$exit_code"
}

delete_backups() {
    SKIP_CLEANUP=true
    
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
        confirm_prompt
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
    SKIP_CLEANUP=true
    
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
        confirm_prompt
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
        DISTRO_NAME="${PRETTY_NAME:-${ID:-}}"
        DISTRO_ID=" ${ID:-} ${ID_LIKE:-}"
    fi

    if [ "${ID:-}" = "steamos" ]; then
        PM="steamos"
    elif [ -e /run/ostree-booted ]; then
        PM="rpm-ostree"          # Bazzite, Silverblue, Kinoite and other immutable Fedora images
    else
        case "$DISTRO_ID" in
            *" fedora "*|*" rhel "*|*" centos "*) PM="dnf" ;;      # Fedora, Nobara, Rocky Linux
            *" debian "*|*" ubuntu "*)           PM="apt" ;;       # Debian, Ubuntu, Kubuntu, Pop!_OS, Mint, Hannah Montana Linux (2026)
            *" arch "*|*" cachyos "*)            PM="pacman" ;;    # Arch, CachyOS, Manjaro, EndeavourOS
            *" suse "*|*" opensuse "*)           PM="zypper" ;;    # openSUSE
        esac
    fi
echo "Detected system: $DISTRO_NAME"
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

download_and_unpack_repo() {
    SRC_DIR="$(mktemp -d)" || { echo "Error: Could not create the temporary directory for repo." >&2; exit 1; }
    if [ "$BRANCH" = "Dev" ]; then
        echo "Downloading the Dev branch of $REPO_NAME from GitHub..."
    else
        echo "Downloading the latest $REPO_NAME from GitHub..."
    fi

    if ! curl -fsSL "$REPO_URL/archive/refs/heads/$BRANCH.tar.gz" | tar -xz -C "$SRC_DIR" --strip-components=1; then
        echo "Error: Failed to download or extract files from the $BRANCH branch."
        exit 1
    fi

    if [ ! -f "$SRC_DIR/mediainfo_menu.sh" ] || [ ! -f "$SRC_DIR/mediainfo_actions.desktop.in" ]; then
        echo "Error: Downloaded archive is missing required files."
        echo "Expected files: mediainfo_menu.sh and mediainfo_actions.desktop.in"
        exit 1
    fi
}

# Check the generated desktop file. Print the report, and offer to save it if there are errors.
validate_desktop_file() {
    local file="$1"
    local output status=0
    local known='key "(MimeType|Actions)" is present in group "Desktop Entry", but the type is "Service"'
    local unknown log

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
        # Lines that are not one of the known Service-type warnings
        unknown=$(grep -v -E "$known" <<< "$output" | grep -v '^[[:space:]]*$' || true)

        if [ -z "$unknown" ]; then
            echo "The validator reported only the known warnings for Service menus (MimeType and Actions). These can be ignored."
        else
            echo "The validator reported errors that are not known warnings. The install will continue, but the menu may not work correctly."
        fi

        if confirm "Save this report to a log file?"; then
            confirm_prompt
            if ! mkdir -p "$LOG_DIR"; then
                echo "Error: Could not create log directory $LOG_DIR. The report was not saved." >&2
            else
                log="$LOG_DIR/desktop-validate-$(date +%Y%m%d-%H%M%S).log"
                if printf '%s\n' "$output" > "$log"; then
                    echo "Saved validator report to $log"
                else
                    echo "Error: Could not write the report to $log" >&2
                fi
            fi
        fi
    fi

    return 0
}

# Install a file, or update it if it has changed. Old versions are backed up first.
update_file() {
    local new="$1"
    local dest="$2"
    local mode="$3"

    if [ ! -e "$dest" ]; then
    if ! install -m "$mode" "$new" "$dest"; then
        echo "Error: Could not install $dest." >&2
        exit 1
    fi
    echo "Installed: $dest"
CHANGED=true
    return
fi

    if cmp -s "$new" "$dest"; then
        if [ "$(stat -c %a "$dest")" != "$mode" ]; then
            if ! chmod "$mode" "$dest"; then
                echo "Error: Could not set permissions on $dest" >&2
                exit 1
            fi
            echo "Fixed permissions: $dest"
            CHANGED=true
        else
            echo "Up to date: $dest"
        fi
        return 0
    fi

 echo "Changed: $dest differs from the latest version. Replace it with the new version? The current version will be backed up to $BACKUP_DIR."
    if ! confirm "Replace $dest with the new version?"; then
        confirm_prompt
        echo "Skipped: $dest (no changes made)"
        SKIPPED=true
        return 0
    fi

echo "Creating backup of current version..."
# Create backup directory and exit if error
if ! mkdir -p "$BACKUP_DIR"; then
    echo "Error: Could not create backup directory $BACKUP_DIR. Check you have permission to create directories there. Exiting." >&2
    exit 1
    fi
# Copy existing files into backup directory
if ! cp -p "$dest" "$BACKUP_DIR/"; then
    echo "Error: Could not back up $dest. Leaving it unchanged." >&2
    exit 1
fi
# Copy and prepare new files into destination directory
if ! install -m "$mode" "$new" "$dest.tmp"; then
    rm -f -- "$dest.tmp"
    echo "Error: Could not stage $dest. Leaving it unchanged." >&2
    exit 1
fi
# Overwrite the old files with the new ones prepared above
if ! mv -f "$dest.tmp" "$dest"; then
    rm -f -- "$dest.tmp"
    echo "Error: Could not move files into $dest. Exiting." >&2
    exit 1
fi

echo "Updated: $dest (backup saved to $BACKUP_DIR)"
CHANGED=true
}

# Helper function to remove one installed file and report the result
remove_installed_file() {
    local label=$1
    local path=$2

    if [ ! -e "$path" ] && [ ! -L "$path" ]; then
        echo "Not installed: $label did not exist at $path"
        return 0
    fi

    if rm -f -- "$path"; then
        echo "Removed $label: $path"
        return 0
    fi

    echo "Error: Failed to remove $label: $path" >&2
    return 1
}

uninstall_files() {
    SKIP_CLEANUP=true
    local status=0

    remove_installed_file "menu script" "$BIN_DIR/mediainfo_menu.sh" || status=1
    remove_installed_file "menu service file" "$SERVICE_DIR/mediainfo_actions.desktop" || status=1

    if ! refresh_kde_cache; then
        echo "Warning: Could not refresh KDE service menu cache" >&2
        status=1
    fi

    if [ "$status" -eq 0 ]; then
        echo "Uninstall complete. Restart Dolphin to finish removing the menu."
    else
        echo "Uninstall finished with errors. See the messages above." >&2
    fi

    return "$status"
}

# Function to refresh KDE service menu cache so changes apply
refresh_kde_cache() {
    if command -v kbuildsycoca6 >/dev/null; then
        echo "Refreshing KDE service menu cache (kbuildsycoca6)..."
        kbuildsycoca6 --noincremental
        return
    elif command -v kbuildsycoca5 >/dev/null; then
        echo "Refreshing KDE service menu cache (kbuildsycoca5)..."
        kbuildsycoca5 --noincremental
        return
    fi

    echo "Warning: Could not find kbuildsycoca to refresh KDE service menu cache" >&2
    return 1
}

# Make Dev branch installs more verbose
if [ "$BRANCH" = "Dev" ]; then set -x; fi

# Call cleanup function on exit and errors
trap 'cleanup_and_exit $?' EXIT

# Uninstall and cleanup options
if [ "$UNINSTALL" = true ]; then
    uninstall_files
    exit $?
fi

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

# Warn about missing tools and give install instructions
if ! command -v mediainfo >/dev/null; then
    echo "WARNING: mediainfo is not installed. The menu actions will not work until you install it."
    echo "  Install it with: $(install_cmd mediainfo)"
    exit 1
fi
if ! command -v kdialog >/dev/null && ! command -v zenity >/dev/null && ! command -v yad >/dev/null; then
    echo "WARNING: no dialog tool found. The info windows and error messages need kdialog, zenity, or yad."
    echo "  On KDE Plasma, install kdialog: $(install_cmd kdialog)"
    echo "  On other desktops, install zenity: $(install_cmd zenity)"
    exit 1
fi

# Check for a clipboard tool: qdbus, then wl-clipboard, then xclip
CLIPBOARD_TOOL=""
if command -v qdbus6 >/dev/null; then
    CLIPBOARD_TOOL="qdbus6"
elif command -v qdbus >/dev/null; then
    CLIPBOARD_TOOL="qdbus"
elif command -v wl-copy >/dev/null; then
    CLIPBOARD_TOOL="wl-copy"
elif command -v xclip >/dev/null; then
    CLIPBOARD_TOOL="xclip"
else
    echo "Error: one of qdbus/qdbus6, wl-clipboard, or xclip must be installed for the copy actions."
    echo "Install one of them with one of these commands:"
    echo "  $(install_cmd "$(pkg_for_qdbus)")        (recommended on KDE Plasma)"
    echo "  $(install_cmd wl-clipboard)              (Wayland)"
    echo "  $(install_cmd xclip)                     (X11)"
    exit 1
fi
echo "Using clipboard tool: $CLIPBOARD_TOOL"

download_and_unpack_repo

# Build and validate the desktop file for this user's home directory
NEW_DESKTOP="$(mktemp --suffix=.desktop)" || { echo "Error: Could not create the temporary desktop file." >&2; exit 1; }

if ! sed "s|@BINDIR@|$BIN_DIR|g" "$SRC_DIR/mediainfo_actions.desktop.in" > "$NEW_DESKTOP"; then
    echo "Error: Could not build the menu file." >&2
    exit 1
fi
validate_desktop_file "$NEW_DESKTOP"

# Make the directories for the new files, then install or update the files and give them the correct permissions
if ! mkdir -p "$BIN_DIR" "$SERVICE_DIR"; then
    echo "Error: Failed to create required directories" >&2
    exit 1
fi
update_file "$SRC_DIR/mediainfo_menu.sh" "$BIN_DIR/mediainfo_menu.sh" 755
update_file "$NEW_DESKTOP" "$SERVICE_DIR/mediainfo_actions.desktop" 755

# Report end results, then refresh the KDE cache so Dolphin sees the current menu
if [ "$CHANGED" = false ]; then
    if [ "$SKIPPED" = true ]; then
        echo "Done. Some files were skipped, so the existing versions are still installed."
    else
        echo "Done. Nothing needed to change."
    fi
fi

if ! refresh_kde_cache; then
    echo "Warning: Could not refresh KDE service menu cache" >&2
    exit 1
fi

if [ "$CHANGED" = true ]; then
    echo "Done. Restart Dolphin to use the updated menu."
fi
exit 0



