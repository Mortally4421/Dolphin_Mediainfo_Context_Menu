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

# Usage: mediainfo_menu.sh MODE FILE
mode="$1"
file="$2"
name=$(basename -- "$file")
SIMPLE_FILTER='Format|Complete|Width|Height|Audio|Duration|Video|Writing|^(Overall )?[Bb]it rate +:'


escape_markup() {
    local s="$1"
    s=${s//&/'&amp;'}
    s=${s//</'&lt;'}
    s=${s//>/'&gt;'}
    printf '%s' "$s"
}

# Show a text window with the first dialog tool found: kdialog, zenity, or yad
show_text() {
    local title="$1"
    local text="$2"
    if command -v kdialog >/dev/null; then
        kdialog --title "$title" --msgbox "$text"
    elif command -v zenity >/dev/null; then
        printf '%s\n' "$text" | zenity --text-info --title="$title" --width=700 --height=500
    elif command -v yad >/dev/null; then
        printf '%s\n' "$text" | yad --text-info --title="$title" --width=700 --height=500 --button=OK:0 &
    elif command -v notify-send >/dev/null; then
        notify-send "MediaInfo" "$(escape_markup "$text")"
    else
        printf '%s\n' "$text"
    fi
}

# Show an error with the first dialog tool found, or print it if none is installed
show_error() {
    local text="$1"
    if command -v kdialog >/dev/null; then
        kdialog --error "$text"
    elif command -v zenity >/dev/null; then
        zenity --error --text="$text"
    elif command -v yad >/dev/null; then
        yad --error --text="$text" --button=OK:0 &
    elif command -v notify-send >/dev/null; then
        notify-send "MediaInfo" "$(escape_markup "$text")"
    else
        echo "$text" >&2
    fi
}

# Show a short confirmation that closes on its own after 5 seconds
show_info() {
    local text="$1"
    if command -v kdialog >/dev/null; then
        kdialog --passivepopup "$text" 5
    elif command -v zenity >/dev/null; then
        zenity --info --timeout=5 --text="$text" &
    elif command -v yad >/dev/null; then
        yad --info --timeout=5 --text="$text" --button=OK:0 &
    elif command -v notify-send >/dev/null; then
        notify-send "MediaInfo" "$(escape_markup "$text")"
    else
        echo "$text"
    fi
}


find_qdbus() {
    local cmd
    for cmd in qdbus6 qdbus; do
        if command -v "$cmd" >/dev/null; then
            echo "$cmd"
            return 0
        fi
    done
    return 1
}

copy_text() {
    local text="$1"
    local qdbus_cmd
    if qdbus_cmd=$(find_qdbus) && \
       "$qdbus_cmd" org.kde.klipper /klipper org.kde.klipper.klipper.setClipboardContents "$text" >/dev/null 2>&1; then
        return 0
    fi
    if command -v wl-copy >/dev/null && printf '%s' "$text" | wl-copy; then
        return 0
    fi
    if command -v xclip >/dev/null && printf '%s' "$text" | xclip -selection clipboard; then
        return 0
    fi
    show_error "Could not copy to the clipboard. Install qdbus, wl-clipboard, or xclip."
    return 1
}

# Print mediainfo output, optionally filtered. Returns failure if mediainfo fails.
get_info() {
    local filter="$1" out
    out=$(mediainfo "$file") || return 1
    if [ -n "$filter" ]; then
        out=$(printf '%s\n' "$out" | grep -E "$filter")
    fi
    printf '%s\n' "$out"
}


if [ -z "$mode" ] || [ -z "$file" ] || [ ! -e "$file" ]; then
    show_error "Usage: mediainfo_menu.sh MODE FILE (the file must exist)."
    exit 1
fi

if ! command -v mediainfo >/dev/null; then
    show_error "mediainfo is not installed. Install it and try again."
    exit 1
fi


case "$mode" in
    complete)
        text=$(get_info "") || { show_error "mediainfo could not read $name."; exit 1; }
        show_text "Info about $name" "$text"
        ;;
    simple)
        text=$(get_info "$SIMPLE_FILTER") || { show_error "mediainfo could not read $name."; exit 1; }
        [ -n "$text" ] || text="No matching fields found."
        show_text "Info about $name" "$text"
        ;;
    txt)
        out="${file}_mediainfo.txt"
        rm -f "$out"
        if mediainfo --LogFile="$out" "$file" && [ -s "$out" ]; then
            show_info "Saved $out"
        else
            show_error "Could not write $out. The folder may be read-only."
        fi
        ;;
    html)
        out="${file}_mediainfo.html"
        rm -f "$out"
        if mediainfo --LogFile="$out" --Output=HTML "$file" && [ -s "$out" ]; then
            show_info "Saved $out"
        else
            show_error "Could not write $out. The folder may be read-only."
        fi
        ;;
    copy-complete)
        text=$(get_info "") || { show_error "mediainfo could not read $name."; exit 1; }
        if copy_text "$text"; then
            show_info "Copied to clipboard"
        fi
        ;;
    copy-simple)
        text=$(get_info "$SIMPLE_FILTER") || { show_error "mediainfo could not read $name."; exit 1; }
        if [ -z "$text" ]; then
            show_error "No matching fields found to copy."
            exit 1
        fi
        if copy_text "$text"; then
            show_info "Copied to clipboard"
        fi
        ;;
    *)
        show_error "Unknown mode: $mode"
        exit 1
        ;;
esac
