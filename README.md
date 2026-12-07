# Add Mediainfo actions into Dolphin Context Menu

Used Claude code and Mistral to make a desktop file and accompanying bash script to add mediainfo to the context menu of Dolphin\
I couldn't find a working desktop file online so I am submitting this here under GNU license\
I am not a programmer, and I offer no warranty or liability. Read and understand the code before you run it\
Open to pull requests as I do not have access to all the distros


### Installation

You can curl and run the Mediainfo_Context_Menu_install.sh directly:\
```curl -sSL https://raw.githubusercontent.com/Mortally4421/mediainfo_actions.desktop-for-Dolphin-Context-Menu/main/Mediainfo_Context_Menu_Mediainfo_Context_Menu_install.sh | bash```\
*Use ```bash -s --``` to pass arguments to the script when piped from curl.*

Or clone this repo and execute Mediainfo_Context_Menu_install.sh:
```
git clone https://github.com/Mortally4421/mediainfo_actions.desktop-for-Dolphin-Context-Menu.git
cd mediainfo_actions.desktop-for-Dolphin-Context-Menu
chmod +x Mediainfo_Context_Menu_install.sh
./Mediainfo_Context_Menu_install.sh
```

Or download Mediainfo_Context_Menu_install.sh and run it yourself\
Make it executable using:\
```chmod +x /path/to/Mediainfo_Context_Menu_install.sh```\
Then run it as you would any bash script

The Mediainfo_Context_Menu_install.sh will validate the .desktop file before installing it. Any errors with be displayed in the terminal and it will offer to save a log file

### Commands
| Command | Description |
|---|---|
| `-h` / `--help` | Prints out available commands |
| `-y` / `--yes` | Non-interactive install (backups and logs will happen automatically) |
| `--uninstall` | Removes files and exits |
| `--no-cleanup` | Skips cleanup of temporary files |
| `--delete-backups` | Delete old backup folders |
| `--delete-logs` | Delete validator log files |


### Updates
The script has checks to compare the downloaded git to the existing files (if they exist)\
It should update the files automatically and ask for confirmation to backup old files in a timestamped directory next to the new ones/
You can delete old backups with --delete-backups

### Cleanup

The script has a built in cleanup_and_exit() function that will clean temp files on success or error handling\
You can disable this by including --no-cleanup when running

### Dependencies
| Dependency| Explaination |
|---|---|
| dolphin | scripts and desktop file made for dolphin specifically |
| mediainfo | needed for functionality |
| kdialog (Plasma) / zenity (GNOME) / yad | Prints popup dialogs, will fallback to notify-send if all else fails |
| qdbus (KDE) / wl-clipboard (Wayland) / or xclip (X11) | clipboard binary for functionality |

Effort was made to make this distro agnostic, even if many of them won't use Dolphin by default. 

The install script should automatically check for all of these dependencies (and if you actually are using Dolphin) and warn you if there is no viable option installed, then exit.
