#!/data/data/com.termux/files/usr/bin/bash
# ☁️ Google Drive Manager v5 (Dialog + fzf Picker + Top10 Upgrades)
# Requirements: rclone, dialog, coreutils, grep, (fzf optional), tar, pv(optional)

REMOTE="gdrive"
LOCAL_DIR="$HOME/MyDrive"
LOG_FILE="$HOME/.gdrive_manager.log"
mkdir -p "$LOCAL_DIR"

# ---------- Helper: Log ----------
log_action() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOG_FILE"
}

# ---------- Auto chunk size ----------
auto_chunk() {
    SRC="$1"
    if [ -f "$SRC" ]; then
        max_file=$(stat -c%s "$SRC")
    else
        max_file=$(find "$SRC" -type f -printf "%s\n" 2>/dev/null | sort -nr | head -n1)
    fi
    [ -z "$max_file" ] && max_file=0

    if [ "$max_file" -le $((100*1024*1024)) ]; then
        CHUNK="256M"
    elif [ "$max_file" -le $((1024*1024*1024)) ]; then
        CHUNK="512M"
    else
        CHUNK="1G"
    fi
    echo "$CHUNK"
}

# ---------- Dialog / fzf Helpers ----------
ask_input() { dialog --stdout --inputbox "$1" 8 70 "$2"; }
msg_box() { dialog --msgbox "$1" 7 60; }

pick_file() {
    if command -v fzf >/dev/null 2>&1; then
        find "$HOME" -type f 2>/dev/null | fzf --prompt="📂 Pick File: "
    else
        ask_input "Enter File Path:" "$HOME/"
    fi
}

pick_folder() {
    use_custom_path=$(dialog --stdout --title "📂 Folder Input" --yesno "Do you want to input a custom folder path?\n\nYes = Type your path\nNo = Use two-panel selector" 8 60)
    status=$?
    if [ $status -eq 0 ]; then
        folder=$(dialog --stdout --title "📂 Enter Path" --inputbox "Enter full folder path:" 8 60)
        if [ ! -d "$folder" ]; then
            dialog --msgbox "❌ Folder not found. Cancelled!" 6 50
            return 1
        fi
    else
        select_folder_file() {
            start_dir="$HOME"
            final_selection=""
            while true; do
                dirs=()
                files=()
                for entry in "$start_dir"/*; do
                    name="$(basename "$entry")"
                    if [ -d "$entry" ]; then
                        dirs+=("$name" "Dir")
                    elif [ -f "$entry" ]; then
                        files+=("$name" "File")
                    fi
                done
                menu_items=( "." "Current Directory" ".." "Go up one directory" )
                max_len=${#dirs[@]}
                for ((i=0; i<max_len; i+=2)); do
                    left="${dirs[i]}"
                    left_desc="${dirs[i+1]}"
                    right="${files[i]}"
                    right_desc="${files[i+1]}"
                    menu_items+=("$left" "$left_desc")
                    [ -n "$right" ] && menu_items+=("$right" "$right_desc")
                done
                choice=$(dialog --stdout \
                    --ok-label "✅ OK" --cancel-label "❌ Cancel" --extra-button --extra-label "🔙 Back" \
                    --title "📂 Select Folder" \
                    --menu "Current Path: $start_dir" 22 80 15 \
                    "${menu_items[@]}")
                status=$?
                [ $status -eq 1 ] && return 1
                [ $status -eq 3 ] && start_dir=$(dirname "$start_dir") && continue
                if [ "$choice" == ".." ]; then start_dir=$(dirname "$start_dir"); continue; fi
                if [ "$choice" == "." ]; then final_selection="$start_dir"; break; fi
                selected="$start_dir/$choice"
                if [ -d "$selected" ]; then
                    start_dir="$selected"
                elif [ -f "$selected" ]; then
                    final_selection="$start_dir"
                    break
                fi
            done
            echo "$final_selection"
        }
        folder=$(select_folder_file) || return 1
    fi
    echo "$folder"
}

# ---------- Validate Remote ----------
validate_remote() {
    rclone listremotes | grep -q "^$REMOTE:"
    if [ $? -ne 0 ]; then
        msg_box "❌ Remote $REMOTE not found. Please configure with: rclone config"
        REMOTE=$(ask_input "Enter Valid Remote Name:" "")
    fi
}

# ---------- Archive Option ----------
archive_and_upload() {
    SRC="$1"
    REMOTE_PATH="$2"
    ARCHIVE="/tmp/$(basename "$SRC").tar.gz"
    tar -czf "$ARCHIVE" -C "$(dirname "$SRC")" "$(basename "$SRC")"
    CHUNK=$(auto_chunk "$ARCHIVE")
    clear
    echo "🔹 Chunk size: $CHUNK"
    rclone copy "$ARCHIVE" "$REMOTE:$REMOTE_PATH" --progress --transfers=4 --checkers=8 --drive-chunk-size=$CHUNK
    log_action "Archive uploaded: $ARCHIVE -> $REMOTE:$REMOTE_PATH"
    rm -f "$ARCHIVE"
    msg_box "✅ Folder archived & uploaded"
}

# ---------- Search Remote ----------
search_remote() {
    PATTERN=$(ask_input "Enter search keyword:" "")
    TMP=$(mktemp -t gdrive_search.XXXX)
    rclone lsf "$REMOTE:" --recursive | grep -i "$PATTERN" > "$TMP" 2>/dev/null
    dialog --title "🔍 Search Results for $PATTERN" \
           --ok-label "✅ OK" \
           --cancel-label "❌ Cancel" \
           --extra-button --extra-label "🔙 Back" \
           --textbox "$TMP" 20 70
    rm -f "$TMP"
}

# -------------------------
# 📂 List Remote Files + Download
# -------------------------
list_remote_files() {
    while true; do
        LIST_OPTION=$(dialog --stdout \
            --title "📂 List Remote Files - $REMOTE" \
            --menu "Select Option:" 22 80 10 \
            1 "📄 Simple List (rclone lsf)" \
            2 "📊 List with Sizes (rclone ls)" \
            3 "🔁 Recursive List (rclone lsf --recursive)" \
            4 "🌳 Tree View (rclone tree)" \
            5 "🔍 Search Folder/File (grep keyword)" \
            6 "📂 Limited Depth List (rclone lsf --max-depth 2)" \
            7 "💾 Save List to Text File" \
            8 "🚪 Back")

        case "$LIST_OPTION" in
            1)
                TMP=$(mktemp)
                rclone lsf "$REMOTE:" > "$TMP"
                dialog --title "📂 Simple List" --textbox "$TMP" 20 70
                rm -f "$TMP"
                download_from_list
                ;;
            2)
                TMP=$(mktemp)
                rclone ls "$REMOTE:" > "$TMP"
                dialog --title "📊 List with Sizes" --textbox "$TMP" 20 70
                rm -f "$TMP"
                download_from_list
                ;;
            3)
                TMP=$(mktemp)
                rclone lsf "$REMOTE:" --recursive > "$TMP"
                dialog --title "🔁 Recursive List" --textbox "$TMP" 20 70
                rm -f "$TMP"
                download_from_list
                ;;
            4)
                TMP=$(mktemp)
                rclone tree "$REMOTE:" > "$TMP"
                dialog --title "🌳 Tree View" --textbox "$TMP" 20 70
                rm -f "$TMP"
                download_from_list
                ;;
            5)
                KEYWORD=$(dialog --stdout --inputbox "Enter search keyword:" 8 60)
                TMP=$(mktemp)
                rclone lsf "$REMOTE:" --recursive | grep -i "$KEYWORD" > "$TMP"
                dialog --title "🔍 Search Results for $KEYWORD" --textbox "$TMP" 20 70
                rm -f "$TMP"
                download_from_list
                ;;
            6)
                TMP=$(mktemp)
                rclone lsf "$REMOTE:" --max-depth 2 > "$TMP"
                dialog --title "📂 Max Depth 2 List" --textbox "$TMP" 20 70
                rm -f "$TMP"
                download_from_list
                ;;
            7)
                SAVE_PATH=$(dialog --stdout --inputbox "Enter local path to save list file:" 8 60 "$HOME/drive_list.txt")
                rclone lsf "$REMOTE:" --recursive > "$SAVE_PATH"
                dialog --msgbox "✅ List saved to $SAVE_PATH" 6 60
                ;;
            8)
                break
                ;;
        esac
    done
}

# -------------------------
# Download from selected list
# -------------------------
download_from_list() {
    while true; do
        DL_OPTION=$(dialog --stdout \
            --title "⬇️ Download Option" \
            --menu "Choose action:" 15 60 4 \
            1 "Download File" \
            2 "Download Folder" \
            3 "Back")

        case "$DL_OPTION" in
            1)
                FILE_PATH=$(dialog --stdout --inputbox "Enter remote file path:" 8 70)
                LOCAL_SAVE=$(pick_folder) || continue
                [ -z "$FILE_PATH" ] && continue
                mkdir -p "$LOCAL_SAVE"
                rclone copy "$REMOTE:$FILE_PATH" "$LOCAL_SAVE" --progress
                dialog --msgbox "✅ File downloaded to $LOCAL_SAVE" 6 60
                ;;
            2)
                FOLDER_PATH=$(dialog --stdout --inputbox "Enter remote folder path:" 8 70)
                LOCAL_SAVE=$(pick_folder) || continue
                [ -z "$FOLDER_PATH" ] && continue
                mkdir -p "$LOCAL_SAVE"
                rclone copy "$REMOTE:$FOLDER_PATH" "$LOCAL_SAVE" --progress --create-empty-src-dirs
                dialog --msgbox "✅ Folder downloaded to $LOCAL_SAVE" 6 60
                ;;
            3)
                break
                ;;
        esac
    done
}

# ---------- Main Menu ----------
while true; do
    validate_remote
    choice=$(dialog --clear --stdout \
        --title "☁️ Google Drive Manager (Upgraded v5)" \
        --menu "Remote: $REMOTE\nChoose action:" 22 75 12 \
        1 "📤 Upload File" \
        2 "📂 Upload Folder" \
        3 "📥 Download File" \
        4 "📂 Download Folder" \
        5 "📦 Archive + Upload Folder" \
        6 "🔄 Sync Local <-> Remote" \
        7 "❌ Safe Delete (Trash)" \
        8 "📂 List Remote Files" \
        9 "🔍 Search Remote Files" \
        10 "⚙️ Change Remote (current: $REMOTE)" \
        11 "📜 View Logs" \
        12 "🚪 Exit")

    case "$choice" in
        1)
            FILE=$(pick_file)
            REMOTE_PATH=$(ask_input "Remote Path (inside $REMOTE:)" "")
            [ -z "$FILE" ] && continue
            CHUNK=$(auto_chunk "$FILE")
            rclone copy "$FILE" "$REMOTE:$REMOTE_PATH" --progress --transfers=4 --checkers=8 --drive-chunk-size=$CHUNK
            log_action "File uploaded: $FILE -> $REMOTE:$REMOTE_PATH"
            msg_box "✅ File uploaded with chunk $CHUNK"
            ;;
        2)
            LOCAL_DIR_PATH=$(pick_folder) || continue
            REMOTE_DIR=$(ask_input "Remote Folder Path (inside $REMOTE:)" "")
            [ -z "$LOCAL_DIR_PATH" ] && continue
            CHUNK=$(auto_chunk "$LOCAL_DIR_PATH")
            rclone copy "$LOCAL_DIR_PATH" "$REMOTE:$REMOTE_DIR" --progress --create-empty-src-dirs --transfers=4 --checkers=8 --drive-chunk-size=$CHUNK
            log_action "Folder uploaded: $LOCAL_DIR_PATH -> $REMOTE:$REMOTE_DIR"
            msg_box "✅ Folder uploaded with chunk $CHUNK"
            ;;
        3)
            REMOTE_FILE=$(ask_input "Remote File Path (inside $REMOTE:)" "")
            LOCAL_SAVE=$(pick_folder) || continue
            [ -z "$REMOTE_FILE" ] && continue
            mkdir -p "$LOCAL_SAVE"
            rclone copy "$REMOTE:$REMOTE_FILE" "$LOCAL_SAVE" --progress
            log_action "File downloaded: $REMOTE:$REMOTE_FILE -> $LOCAL_SAVE"
            msg_box "✅ File downloaded to $LOCAL_SAVE"
            ;;
        4)
            REMOTE_FOLDER=$(ask_input "Remote Folder Path (inside $REMOTE:)" "")
            LOCAL_SAVE=$(pick_folder) || continue
            [ -z "$REMOTE_FOLDER" ] && continue
            mkdir -p "$LOCAL_SAVE"
            rclone copy "$REMOTE:$REMOTE_FOLDER" "$LOCAL_SAVE" --progress --create-empty-src-dirs
            log_action "Folder downloaded: $REMOTE:$REMOTE_FOLDER -> $LOCAL_SAVE"
            msg_box "✅ Folder downloaded to $LOCAL_SAVE"
            ;;
        5)
            SRC=$(pick_folder) || continue
            REMOTE_DIR=$(ask_input "Remote Folder Path (inside $REMOTE:)" "")
            archive_and_upload "$SRC" "$REMOTE_DIR"
            ;;
        6)
            SRC=$(pick_folder) || continue
            REMOTE_DIR=$(ask_input "Remote Folder Path (inside $REMOTE:)" "")
            rclone sync "$SRC" "$REMOTE:$REMOTE_DIR" --progress
            log_action "Synced: $SRC <-> $REMOTE:$REMOTE_DIR"
            msg_box "✅ Synced $SRC with $REMOTE:$REMOTE_DIR"
            ;;
        7)
            DEL_PATH=$(ask_input "Remote File/Folder to Delete (Trash):" "")
            [ -z "$DEL_PATH" ] && continue
            dialog --yesno "Move $REMOTE:$DEL_PATH to Trash?" 7 60
            [ $? -eq 0 ] && rclone delete "$REMOTE:$DEL_PATH" --drive-use-trash && log_action "Moved to Trash: $REMOTE:$DEL_PATH" && msg_box "🗑️ Moved $DEL_PATH to Trash"
            ;;
        8)
            list_remote_files
            ;;
        9)
            search_remote
            ;;
        10)
            REMOTE=$(ask_input "Enter Remote Name:" "$REMOTE")
            ;;
        11)
            dialog --title "📜 Logs" --textbox "$LOG_FILE" 20 70
            ;;
        12)
            clear; exit 0
            ;;
    esac
done
