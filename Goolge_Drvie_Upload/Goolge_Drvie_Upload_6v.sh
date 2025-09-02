#!/data/data/com.termux/files/usr/bin/bash
# ☁️ Google Drive Manager v6 Fixed (Interactive Picker + Download Options + Back)
# Requirements: rclone, dialog, coreutils, grep, tar

REMOTE="gdrive"
LOCAL_DIR="$HOME/MyDrive"
LOG_FILE="$HOME/.gdrive_manager.log"
mkdir -p "$LOCAL_DIR"

log_action() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOG_FILE"
}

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

ask_input() {
    while true; do
        INPUT=$(dialog --stdout --inputbox "$1" 8 70 "$2")
        status=$?
        if [ $status -eq 1 ]; then
            echo "__BACK__"
            return 0
        else
            echo "$INPUT"
            return 0
        fi
    done
}

msg_box() { dialog --msgbox "$1" 7 60; }

pick_file() { ask_input "Enter File Path:" "$HOME/"; }

pick_folder() {
    start_dir="$HOME"
    while true; do
        dirs=()
        files=()
        # Fixed: glob expansion separate from redirection
        for entry in "$start_dir"/*; do
            [ ! -e "$entry" ] && continue  # skip if nothing matches
            name="$(basename "$entry")"
            [ -d "$entry" ] && dirs+=("$name" "Dir")
            [ -f "$entry" ] && files+=("$name" "File")
        done 2>/dev/null
        menu_items=( "." "Current Directory" ".." "Go Up" )
        max_len=${#dirs[@]}
        for ((i=0;i<max_len;i+=2)); do
            menu_items+=("${dirs[i]}" "${dirs[i+1]}")
            [ -n "${files[i]}" ] && menu_items+=("${files[i]}" "${files[i+1]}")
        done
        choice=$(dialog --stdout \
            --ok-label "✅ OK" --cancel-label "❌ Cancel" --extra-button --extra-label "🔙 Back" \
            --title "📂 Select Folder/File" \
            --menu "Current Path: $start_dir" 22 80 15 \
            "${menu_items[@]}")
        status=$?
        [ $status -eq 1 ] && return 1
        [ $status -eq 3 ] && start_dir=$(dirname "$start_dir") && continue
        if [ "$choice" == ".." ]; then start_dir=$(dirname "$start_dir"); continue; fi
        if [ "$choice" == "." ]; then echo "$start_dir"; return 0; fi
        selected="$start_dir/$choice"
        if [ -d "$selected" ]; then
            start_dir="$selected"
        elif [ -f "$selected" ]; then
            echo "$selected"
            return 0
        fi
    done
}

validate_remote() {
    rclone listremotes | grep -q "^$REMOTE:"
    [ $? -ne 0 ] && REMOTE=$(ask_input "Enter valid remote:" "")
}

archive_and_upload() {
    SRC="$1"
    REMOTE_PATH="$2"
    ARCHIVE="/tmp/$(basename "$SRC").tar.gz"
    tar -czf "$ARCHIVE" -C "$(dirname "$SRC")" "$(basename "$SRC")"
    CHUNK=$(auto_chunk "$ARCHIVE")
    rclone copy "$ARCHIVE" "$REMOTE:$REMOTE_PATH" --progress --transfers=4 --checkers=8 --drive-chunk-size=$CHUNK
    log_action "Archive uploaded: $ARCHIVE -> $REMOTE:$REMOTE_PATH"
    rm -f "$ARCHIVE"
    msg_box "✅ Folder archived & uploaded"
}

search_remote() {
    while true; do
        PATTERN=$(ask_input "Enter search keyword:" "")
        [ "$PATTERN" == "__BACK__" ] && return
        TMP=$(mktemp -t gdrive_search.XXXX)
        rclone lsf "$REMOTE:" --recursive | grep -i "$PATTERN" > "$TMP" 2>/dev/null
        dialog --title "🔍 Search Results for $PATTERN" \
               --ok-label "✅ OK" --cancel-label "❌ Cancel" --extra-button --extra-label "🔙 Back" \
               --textbox "$TMP" 20 70
        rm -f "$TMP"
        return
    done
}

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
                FILE_PATH=$(ask_input "Remote file path:" "")
                [ "$FILE_PATH" == "__BACK__" ] && continue
                LOCAL_SAVE=$(pick_folder) || continue
                [ -z "$FILE_PATH" ] && continue
                mkdir -p "$LOCAL_SAVE"
                rclone copy "$REMOTE:$FILE_PATH" "$LOCAL_SAVE" --progress
                dialog --msgbox "✅ File downloaded to $LOCAL_SAVE" 6 60
                ;;
            2)
                FOLDER_PATH=$(ask_input "Remote folder path:" "")
                [ "$FOLDER_PATH" == "__BACK__" ] && continue
                LOCAL_SAVE=$(pick_folder) || continue
                [ -z "$FOLDER_PATH" ] && continue
                mkdir -p "$LOCAL_SAVE"
                rclone copy "$REMOTE:$FOLDER_PATH" "$LOCAL_SAVE" --progress --create-empty-src-dirs
                dialog --msgbox "✅ Folder downloaded to $LOCAL_SAVE" 6 60
                ;;
            3) break ;;
        esac
    done
}

list_remote_files() {
    while true; do
        LIST_OPTION=$(dialog --stdout \
            --title "📂 List Remote Files - $REMOTE" \
            --menu "Select Option:" 22 80 10 \
            1 "📄 Simple List" \
            2 "📊 List with Sizes" \
            3 "🔁 Recursive List" \
            4 "🌳 Tree View" \
            5 "🔍 Search Keyword" \
            6 "📂 Max Depth 2 List" \
            7 "💾 Save List" \
            8 "🚪 Back")
        TMP=$(mktemp)
        case "$LIST_OPTION" in
            1) rclone lsf "$REMOTE:" > "$TMP";;
            2) rclone ls "$REMOTE:" > "$TMP";;
            3) rclone lsf "$REMOTE:" --recursive > "$TMP";;
            4) rclone tree "$REMOTE:" > "$TMP";;
            5)
                KEY=$(ask_input "Enter search keyword:" "")
                [ "$KEY" == "__BACK__" ] && continue
                rclone lsf "$REMOTE:" --recursive | grep -i "$KEY" > "$TMP";;
            6) rclone lsf "$REMOTE:" --max-depth 2 > "$TMP";;
            7)
                while true; do
                    SAVE=$(ask_input "Enter local path to save list file:" "$HOME/drive_list.txt")
                    [ "$SAVE" == "__BACK__" ] && break
                    rclone lsf "$REMOTE:" --recursive > "$SAVE"
                    msg_box "✅ List saved to $SAVE"
                    break
                done
                continue;;
            8) break;;
        esac
        dialog --title "📂 List Preview" --textbox "$TMP" 20 70
        download_from_list
        rm -f "$TMP"
    done
}

# ---------- Main Menu ----------
while true; do
    validate_remote
    choice=$(dialog --clear --stdout \
        --title "☁️ Google Drive Manager v6" \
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
        10 "⚙️ Change Remote" \
        11 "📜 View Logs" \
        12 "🚪 Exit")

    case "$choice" in
        1)
            FILE=$(pick_file)
            [ "$FILE" == "__BACK__" ] && continue
            REMOTE_PATH=$(ask_input "Remote Path:" "")
            [ "$REMOTE_PATH" == "__BACK__" ] && continue
            [ -z "$FILE" ] && continue
            CHUNK=$(auto_chunk "$FILE")
            rclone copy "$FILE" "$REMOTE:$REMOTE_PATH" --progress --transfers=4 --checkers=8 --drive-chunk-size=$CHUNK
            log_action "File uploaded: $FILE -> $REMOTE:$REMOTE_PATH"
            msg_box "✅ File uploaded"
            ;;
        2)
            LOCAL_DIR_PATH=$(pick_folder) || continue
            REMOTE_DIR=$(ask_input "Remote Folder Path:" "")
            [ "$REMOTE_DIR" == "__BACK__" ] && continue
            [ -z "$LOCAL_DIR_PATH" ] && continue
            CHUNK=$(auto_chunk "$LOCAL_DIR_PATH")
            rclone copy "$LOCAL_DIR_PATH" "$REMOTE:$REMOTE_DIR" --progress --create-empty-src-dirs --transfers=4 --checkers=8 --drive-chunk-size=$CHUNK
            log_action "Folder uploaded: $LOCAL_DIR_PATH -> $REMOTE:$REMOTE_DIR"
            msg_box "✅ Folder uploaded"
            ;;
        3)
            REMOTE_FILE=$(ask_input "Remote File Path:" "")
            [ "$REMOTE_FILE" == "__BACK__" ] && continue
            LOCAL_SAVE=$(pick_folder) || continue
            [ -z "$REMOTE_FILE" ] && continue
            mkdir -p "$LOCAL_SAVE"
            rclone copy "$REMOTE:$REMOTE_FILE" "$LOCAL_SAVE" --progress
            log_action "File downloaded: $REMOTE:$REMOTE_FILE -> $LOCAL_SAVE"
            msg_box "✅ File downloaded"
            ;;
        4)
            REMOTE_FOLDER=$(ask_input "Remote Folder Path:" "")
            [ "$REMOTE_FOLDER" == "__BACK__" ] && continue
            LOCAL_SAVE=$(pick_folder) || continue
            [ -z "$REMOTE_FOLDER" ] && continue
            mkdir -p "$LOCAL_SAVE"
            rclone copy "$REMOTE:$REMOTE_FOLDER" "$LOCAL_SAVE" --progress --create-empty-src-dirs
            log_action "Folder downloaded: $REMOTE:$REMOTE_FOLDER -> $LOCAL_SAVE"
            msg_box "✅ Folder downloaded"
            ;;
        5)
            SRC=$(pick_folder) || continue
            REMOTE_DIR=$(ask_input "Remote Folder Path:" "")
            [ "$REMOTE_DIR" == "__BACK__" ] && continue
            archive_and_upload "$SRC" "$REMOTE_DIR"
            ;;
        6)
            SRC=$(pick_folder) || continue
            REMOTE_DIR=$(ask_input "Remote Folder Path:" "")
            [ "$REMOTE_DIR" == "__BACK__" ] && continue
            rclone sync "$SRC" "$REMOTE:$REMOTE_DIR" --progress
            log_action "Synced: $SRC <-> $REMOTE:$REMOTE_DIR"
            msg_box "✅ Synced"
            ;;
        7)
            DEL_PATH=$(ask_input "Remote File/Folder to Delete:" "")
            [ "$DEL_PATH" == "__BACK__" ] && continue
            dialog --yesno "Move $REMOTE:$DEL_PATH to Trash?" 7 60
            [ $? -eq 0 ] && rclone delete "$REMOTE:$DEL_PATH" --drive-use-trash && log_action "Moved to Trash: $DEL_PATH" && msg_box "🗑️ Moved to Trash"
            ;;
        8) list_remote_files ;;
        9) search_remote ;;
        10) REMOTE=$(ask_input "Enter Remote Name:" "$REMOTE")
            [ "$REMOTE" == "__BACK__" ] && continue ;;
        11) dialog --title "📜 Logs" --textbox "$LOG_FILE" 20 70 ;;
        12) clear; exit 0 ;;
    esac
done
