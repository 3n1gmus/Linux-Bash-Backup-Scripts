#!/bin/bash

# Configuration
REMOTE_USER="ladmin"
REMOTE_HOST="192.168.2.3"

# Choose sync direction: 
# "pull" = Sync from remote SOURCE_DIRS -> local DESTINATION_ROOT
# "push" = Sync from local SOURCE_DIRS -> remote DESTINATION_ROOT
SYNC_DIRECTION="push"

DESTINATION_ROOT="/mnt/ZFS/"

# Define the list of source directories
SOURCE_DIRS=(
"/mnt/nas_share/cloud"
"/mnt/nas_share/Private"
"/mnt/nas_share/DataArchive"
"/mnt/nas_share/Documents"
"/mnt/nas_share/Software"
"/mnt/nas_share/Public"
)

SSH_SOCKET_DIR="$HOME/.ssh/sockets"
SSH_SOCKET="$SSH_SOCKET_DIR/${REMOTE_USER}@${REMOTE_HOST}"

# Validate direction setting
if [[ "$SYNC_DIRECTION" != "pull" && "$SYNC_DIRECTION" != "push" ]]; then
    echo "Error: Invalid SYNC_DIRECTION set to '$SYNC_DIRECTION'. Use 'pull' or 'push'."
    exit 1
fi

# 1. Prompt for Password Interactively
read -s -p "Enter SSH password for ${REMOTE_USER}@${REMOTE_HOST}: " SSHPASS
echo # Newline for clean output
export SSHPASS

# 2. Prepare SSH ControlSocket directory
mkdir -p "$SSH_SOCKET_DIR"

# 3. Establish the Master SSH Connection
sshpass -e ssh -M -N -f -o StrictHostKeyChecking=no -o "ControlPath=$SSH_SOCKET" "$REMOTE_USER@$REMOTE_HOST"

if [ $? -ne 0 ]; then
    echo "Failed to establish master SSH connection."
    unset SSHPASS
    exit 1
fi

echo "Master connection established. Starting sync (${SYNC_DIRECTION})..."

# 4. Loop through each source directory and rsync
for SRC_PATH in "${SOURCE_DIRS[@]}"; do
    # Extract the folder name (e.g., "cloud", "Documents") to append to the destination root
    FOLDER_NAME=$(basename "$SRC_PATH")
    DEST_PATH="${DESTINATION_ROOT%/}/${FOLDER_NAME}"

    if [ "$SYNC_DIRECTION" == "pull" ]; then
        # Pull: Remote is source (SRC_PATH), Local is destination (DEST_PATH)
        echo "Pulling: ${REMOTE_USER}@${REMOTE_HOST}:${SRC_PATH}/ -> ${DEST_PATH}/"
        
        # Create local destination directory
        mkdir -p "$DEST_PATH"

        # Run rsync (Remote -> Local) using safe non-root flags (-rlvzp)
        rsync -rlvzp --progress \
        -e "ssh -o ControlPath=$SSH_SOCKET" \
        "$REMOTE_USER@$REMOTE_HOST:${SRC_PATH}/" \
        "$DEST_PATH/"

    elif [ "$SYNC_DIRECTION" == "push" ]; then
        # Push: Local is source (SRC_PATH), Remote is destination (DEST_PATH)
        echo "Pushing: ${SRC_PATH}/ -> ${REMOTE_USER}@${REMOTE_HOST}:${DEST_PATH}/"
        
        # Create remote target directory if it doesn't exist
        ssh -o ControlPath=$SSH_SOCKET "$REMOTE_USER@$REMOTE_HOST" "mkdir -p \"$DEST_PATH\""

        # Run rsync (Local -> Remote) using safe non-root flags (-rlvzp)
        rsync -rlvzp --progress \
        -e "ssh -o ControlPath=$SSH_SOCKET" \
        "$SRC_PATH/" \
        "$REMOTE_USER@$REMOTE_HOST:${DEST_PATH}/"
    fi

    if [ $? -ne 0 ]; then
        echo "Warning: Sync failed for ${SRC_PATH}"
    fi
done

# 5. Close the Master Connection
ssh -O exit -o "ControlPath=$SSH_SOCKET" "$REMOTE_USER@$REMOTE_HOST"

# 6. Cleanup
unset SSHPASS
echo "All sync operations completed."