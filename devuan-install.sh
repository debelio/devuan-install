#!/usr/bin/env bash

#################################
#       DEVUAN LINUX INSTALL
#################################

set -euo pipefail

## Variables
#
# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;36m'
YELLOW='\033[1;33m'
MAGENTA='\033[0;35m'
NC='\033[0m'

# Track timing
START_TIME=$(date +%s)

# Lock file path
SCRIPT_NAME=$(basename "$0")
LOCK_FILE="/tmp/${SCRIPT_NAME%.*}.lock"

## Functions
#
# Print colorized messages
print_msg() {
    local color=$1
    local message=$2
    printf "\n${color}==> %s${NC}\n" "$message"
}

# Convenience functions for different message types
print_info() { print_msg "$BLUE" "$1"; }
print_success() { print_msg "$GREEN" "$1"; }
print_error() { print_msg "$RED" "$1"; }
print_warning() { print_msg "$YELLOW" "$1"; }

# Format time in seconds to a readable format
format_time() {
    local seconds=$1
    local hours=$((seconds / 3600))
    local minutes=$(((seconds % 3600) / 60))
    local secs=$((seconds % 60))

    if [ "$hours" -gt 0 ]; then
        echo "${hours}h:${minutes}m:${secs}s"
    elif [ "$minutes" -gt 0 ]; then
        echo "${minutes}m:${secs}s"
    else
        echo "${secs}s"
    fi
}

# Calculate and display total execution time
calculate_and_display_total_time() {
    local end_time
    end_time=$(date +%s)
    local total_time=$((end_time - START_TIME))
    local total_formatted
    total_formatted=$(format_time $total_time)

    print_info "Done. Total execution time: $total_formatted."
}

# Check if script is run with root permissions
check_root_permissions() {
    if [ "$(id -u)" -ne 0 ]; then
        print_error "This script must be run with root permissions!"
        print_info "Please run with sudo."
        exit 1
    fi
}

# Password for the LUKS Container
luks_password_selector() {
    print_info "Please enter a password for the LUKS container (you're not going to see the password): "
    stty -echo
    read -r luks_password
    stty echo
    if [ -z "$luks_password" ]; then
        echo
        print_error "You need to enter a password for the LUKS Container, please try again."
        luks_password=""
        return 1
    fi
    echo
    print_info "Please enter the password for the LUKS container again (you're not going to see the password): "
    stty -echo
    read -r luks_password_2
    stty echo
    echo
    if [ "$luks_password" != "$luks_password_2" ]; then
        print_error "Passwords don't match, please try again."
        luks_password=""
        return 1
    fi
    return 0
}

# Setting up a password for the root account
root_password_selector() {
    print_info "Please enter a password for the root user (you're not going to see it): "
    read -r -s root_password
    if [[ -z "$root_password" ]]; then
        echo
        print_error "You need to enter a password for the root user, please try again."
        root_password=""
        return 1
    fi
    echo

    print_info "Please enter the password again (you're not going to see it): "
    read -r -s root_password_2
    echo
    if [[ "$root_password" != "$root_password_2" ]]; then
        print_error "Passwords don't match, please try again."
        root_password=""
        return 1
    fi
    return 0
}

# Setting up a username for the user account
username_selector() {
    print_info "Please enter name for a user account: "
    read -r username
    if [[ -z "$username" ]]; then
        print_error "You need to enter a username, please try again."
        username=""
        return 1
    fi
    return 0
}

# Setting up a password for the user account
user_password_selector() {
    print_info "Please enter a password for $username (you're not going to see the password): "
    read -r -s user_password
    if [[ -z "$user_password" ]]; then
        echo
        print_error "You need to enter a password for $username, please try again."
        user_password=""
        return 1
    fi
    echo

    print_info "Please enter the password again (you're not going to see it): "
    read -r -s user_password_2
    echo
    if [[ "$user_password" != "$user_password_2" ]]; then
        echo
        print_error "Passwords don't match, please try again."
        user_password=""
        return 1
    fi
    return 0
}

# Microcode detector
microcode_detector() {
    cpu=$(grep vendor_id /proc/cpuinfo)
    if [[ "$cpu" == *"AuthenticAMD"* ]]; then
        print_info "An AMD CPU has been detected, the AMD microcode will be installed."
        microcode="amd64-microcode"
    else
        print_info "An Intel CPU has been detected, the Intel microcode will be installed."
        microcode="intel-microcode"
    fi
}

# User enters a hostname (function).
hostname_selector() {
    print_info "Please enter the hostname: "
    read -r hostname
    if [[ -z "$hostname" ]]; then
        print_error "You need to enter a hostname in order to continue."
        return 1
    fi
    return 0
}

### Main script execution
#

# Clear the screen
clear

# Display banner
echo -e "${MAGENTA}==========================================${NC}"
echo -e "${MAGENTA} INSTALLING DEVUAN LINUX ${NC}"
echo -e "${MAGENTA}==========================================${NC}"

print_info "Starting the Devuan Linux installation."

# Check for root permissions before proceeding
check_root_permissions

# Check if lock file exists, if not create it and set trap on exit
if { set -C; 2>/dev/null true >"${LOCK_FILE}"; }; then
    trap 'rm -f ${LOCK_FILE}' EXIT
else
    print_error "The lock file ${LOCK_FILE} exists. The script will exit now!"
    exit
fi

# Checking the internet connection
print_info "Checking the internet connection."
ping -c 2 kernel.org >/dev/null 2>&1 || {
    print_error "No internet connection detected, please connect to the internet and try again."
    exit 1
}

# Update and install necessary packages
print_info "Updating the package lists."
apt-get -o Acquire::Check-Valid-Until=false update &>/dev/null
print_info "Installing necessary packages."
apt-get install -y debootstrap btrfs-progs gdisk dosfstools cryptsetup &>/dev/null

## User Input Collection
#
# Setting up LUKS password
until luks_password_selector; do :; done

# Setting up username
until username_selector; do :; done

# Setting up the user's and root's passwords
until user_password_selector; do :; done
until root_password_selector; do :; done

# Setting up the hostname
until hostname_selector; do :; done

# Detecting CPU microcode and setting variable
microcode_detector

## Disk Selection
#
# Choosing the target for the installation
print_info "Available disks for the installation:"
PS3="Please select the number of the corresponding disk (e.g. 1): "
IFS=$'\n'
select choice in $(lsblk -dpnoNAME,SIZE | grep -P "/dev/sd|nvme|vd" | awk '$2 != "0B" {gsub("/dev/", "", $1); print $1 " (" $2 ")"}');
do
    if [[ -n "$choice" ]]; then
        disk="/dev/${choice%% *}"
        print_info "Devuan Linux will be installed on the following disk: $choice"
        break
    else
        print_error "Invalid selection! Please try again or press CTRL+C to exit."
    fi
done

## Disk Partitioning and Encryption
#
# Wiping disk
print_info "Wiping disk and creating new GPT partition table on $disk."
wipefs -af "$disk" &>/dev/null
sgdisk -Zo "$disk" &>/dev/null

# Creating partitions
print_info "Creating partitions."
# Create 1024MB EFI partition
sgdisk -n 1:0:+1G -t 1:ef00 -c 1:"ESP" "$disk" &>/dev/null
# Create Linux partition with the remaining space
sgdisk -n 2:0:0 -t 2:8300 -c 2:"CRYPTROOT" "$disk" &>/dev/null

# Refresh partition table
print_info "Refreshing partition table."
partprobe "$disk" &>/dev/null || true
udevadm settle &>/dev/null || true
sleep 2

# Determine partition names based on device type
if echo "$disk" | grep -q "nvme"; then
    disk_efi="${disk}p1"
    disk_root="${disk}p2"
else
    disk_efi="${disk}1"
    disk_root="${disk}2"
fi
print_info "Using $disk_efi as EFI partition and $disk_root as root partition."

# Final check if devices exist
if [ ! -e "$disk_efi" ] || [ ! -e "$disk_root" ]; then
    print_error "Failed to detect partitions. Manual intervention required."
    print_error "Expected partitions: $disk_efi and $disk_root not found."
    fdisk -l "$disk"
    exit 1
fi

# Formatting the ESP as FAT32
print_info "Formatting the EFI Partition as FAT32."
mkfs.fat -F 32 -n EFI "$disk_efi" &>/dev/null

# Creating a LUKS Container for the root partition
print_info "Creating LUKS Container for the root partition."
printf "%s" "$luks_password" | cryptsetup luksFormat "$disk_root" \
    --type luks2 \
    --label DEVUAN_LUKS \
    --pbkdf pbkdf2 \
    --pbkdf-force-iterations 400000 \
    -d - &>/dev/null

# Open the LUKS container
print_info "Opening LUKS container."
printf "%s" "$luks_password" | cryptsetup open "$disk_root" cryptroot -d - &>/dev/null

# Creating the BTRFS filesystem
print_info "Formatting the LUKS container as BTRFS."
btrfs_device="/dev/mapper/cryptroot"
mkfs.btrfs -L DEVUAN "$btrfs_device" &>/dev/null

## Btrfs Subvolume Creation and Mounting
#
# Mount the BTRFS filesystem
print_info "Mounting BTRFS filesystem."
mount "$btrfs_device" /mnt

# Define subvolumes and their mount points
declare -A btrfs_subvolumes=(
    [@]="/mnt"                                  # Root subvolume
    [@home]="/mnt/home"                         # User home directories
    [@home/.snapshots]="/mnt/home/.snapshots"   # Snapper snapshots directory for home
    [@opt]="/mnt/opt"                           # Optional software
    [@.snapshots]="/mnt/.snapshots"             # Snapper snapshots directory for root
    [@var/cache]="/mnt/var/cache"               # Package cache
    [@var/lib/docker]="/mnt/var/lib/docker"     # Docker data
    [@var/lib/libvirt]="/mnt/var/lib/libvirt"   # VM images
    [@var/log]="/mnt/var/log"                   # System logs
    [@var/spool]="/mnt/var/spool"               # Print and mail queues
    [@tmp]="/mnt/tmp"                           # Temporary files
)

# Create all subvolumes in order (parent subvolumes first, then nested ones)
print_info "Creating Btrfs subvolumes."
for subvol in $(printf '%s\n' "${!btrfs_subvolumes[@]}" | awk '{print gsub(/\//, "/"), $0}' | sort -n -k1 | cut -d' ' -f2-); do
    if btrfs subvolume show "/mnt/${subvol}" &>/dev/null; then
        continue
    fi
    if [[ "$subvol" == *"/"* ]]; then
        parent_path="${subvol%/*}"
        if ! btrfs subvolume show "/mnt/${parent_path}" &>/dev/null; then
            mkdir -p "/mnt/${parent_path}"
        fi
    fi
    btrfs subvolume create "/mnt/${subvol}" &>/dev/null
done

# Unmount to remount with proper subvolume structure
umount /mnt
mount_opts="ssd,noatime,compress-force=zstd:3,discard=async"

# Mount root subvolume first
print_info "Mounting the newly created subvolumes."
mount -o "$mount_opts",subvol=@ "$btrfs_device" /mnt

# Create all necessary mount points and mount subvolumes
print_info "Creating mount point directories and mounting subvolumes."
for subvol in "${!btrfs_subvolumes[@]}"; do
    [[ "$subvol" == "@" ]] && continue
    mount_point="${btrfs_subvolumes[$subvol]}"
    mkdir -p "$mount_point"
    mount -o "${mount_opts},subvol=${subvol}" "$btrfs_device" "$mount_point" &>/dev/null
done

# Mount the EFI partition
print_info "Mounting the EFI partition."
mkdir -p /mnt/boot/efi
mount -t vfat "$disk_efi" /mnt/boot/efi

# Set CoW attribute for directories that benefit from it
chattr +C /mnt/var/log &>/dev/null

## Base System Installation
#
# Install base system via debootstrap
print_info "Installing the base system via debootstrap (this may take a while)."
debootstrap --include=gnupg,sqop --arch amd64 excalibur /mnt http://deb.devuan.org/merged &>/dev/null

## System Configuration (outside chroot)
#
# Setting up the hostname
print_info "Setting up the hostname."
rm -f /mnt/etc/hostname
echo "$hostname" > /mnt/etc/hostname

# Setting hosts file
print_info "Setting up hosts file."
rm -f /mnt/etc/hosts
cat > /mnt/etc/hosts <<EOF
127.0.0.1   localhost
::1         localhost
127.0.1.1   $hostname.localdomain   $hostname
EOF

# Generating /etc/fstab
print_info "Generating fstab."
btrfs_uuid=$(blkid -s UUID -o value "$btrfs_device")
efi_uuid=$(blkid -s UUID -o value "$disk_efi")
rm -f /mnt/etc/fstab
cat > /mnt/etc/fstab <<EOF
# <file system>                           <mount point>      <type>  <options>                                          <dump> <pass>
UUID=$btrfs_uuid  /                  btrfs   $mount_opts,subvol=@                  0      0
UUID=$btrfs_uuid  /home              btrfs   $mount_opts,subvol=@home              0      0
UUID=$btrfs_uuid  /home/.snapshots   btrfs   $mount_opts,subvol=@home/.snapshots   0      0
UUID=$btrfs_uuid  /opt               btrfs   $mount_opts,subvol=@opt               0      0
UUID=$btrfs_uuid  /.snapshots        btrfs   $mount_opts,subvol=@.snapshots        0      0
UUID=$btrfs_uuid  /var/cache         btrfs   $mount_opts,subvol=@var/cache         0      0
UUID=$btrfs_uuid  /var/lib/docker    btrfs   $mount_opts,subvol=@var/lib/docker    0      0
UUID=$btrfs_uuid  /var/lib/libvirt   btrfs   $mount_opts,subvol=@var/lib/libvirt   0      0
UUID=$btrfs_uuid  /var/log           btrfs   $mount_opts,subvol=@var/log           0      0
UUID=$btrfs_uuid  /var/spool         btrfs   $mount_opts,subvol=@var/spool         0      0
UUID=$btrfs_uuid  /tmp               btrfs   $mount_opts,subvol=@tmp               0      0
UUID=$efi_uuid                        /boot/efi          vfat    defaults,noatime                                   0      2
EOF

# Creating the crypttab file
print_info "Creating the crypttab file."
crypt_uuid=$(blkid -s UUID -o value "$disk_root")
rm -f /mnt/etc/crypttab
echo "cryptroot UUID=$crypt_uuid none luks,discard" > /mnt/etc/crypttab

# Configure GRUB for LUKS encrypted root
print_info "Configuring GRUB for LUKS encrypted root."
uuid=$(blkid -s UUID -o value "$disk_root")

## Chroot Operations
#
# Setting up chroot environment
print_info "Setting up chroot environment."
for dir in sys dev proc run; do
    mount --make-rslave --rbind "/${dir}" "/mnt/${dir}"
done

# Copy DNS info
print_info "Copying DNS info."
cp -L /etc/resolv.conf /mnt/etc/

# Export variables before chroot
export uuid luks_password disk_root disk_efi username microcode hostname

# Chroot and finalize the installation
print_info "Entering chroot to finalize the installation."
chroot /mnt /bin/bash -e <<'CHROOT_EOF'
    ## Main chroot script execution
    #
    # Define print_info inside chroot
    print_info() { printf "\n\033[0;36m==> %s\033[0m\n" "$1"; }

    # Disable APT sandbox in chroot (the _apt user cannot execute methods properly)
    print_info "Configuring APT sandbox for chroot environment."
    echo 'APT::Sandbox::User "root";' > /etc/apt/apt.conf.d/99sandbox

    # Adding additional repositories (contrib, non-free, non-free-firmware)
    print_info "Configuring APT repositories."
    cat > /etc/apt/sources.list <<'APT_EOF'
deb http://deb.devuan.org/merged excalibur main contrib non-free non-free-firmware
deb http://deb.devuan.org/merged excalibur-updates main contrib non-free non-free-firmware
deb http://deb.devuan.org/merged excalibur-security main contrib non-free non-free-firmware
APT_EOF

    # Update package lists with new repositories
    print_info "Updating package lists."
    apt-get -o Acquire::Check-Valid-Until=false update &>/dev/null

    # Installing essential packages
    print_info "Installing essential packages."
    export DEBIAN_FRONTEND=noninteractive
    apt-get install -y \
        linux-image-amd64 linux-headers-amd64 \
        firmware-linux "$microcode" \
        btrfs-progs cryptsetup cryptsetup-initramfs \
        network-manager \
        grub-efi-amd64 efibootmgr \
        sudo vim curl wget git bash-completion \
        locales console-setup util-linux \
        &>/dev/null

    # Setting up timezone (after curl is available)
    print_info "Setting up timezone."
    ln -sf /usr/share/zoneinfo/$(curl -s http://ip-api.com/line?fields=timezone) /etc/localtime

    # Setting up locales
    print_info "Setting up locales."
    sed -i '/^# *en_US.UTF-8/s/^# *//' /etc/locale.gen
    locale-gen &>/dev/null
    echo 'LANG=en_US.UTF-8' > /etc/default/locale
    update-locale LANG=en_US.UTF-8 &>/dev/null

    # Installing and configuring zram
    print_info "Installing and configuring zram."
    apt-get install -y zram-tools &>/dev/null
    echo -e "ALGO=zstd\nPERCENT=50" | tee -a /etc/default/zramswap &>/dev/null

    # Create the init file for zram
    print_info "Creating the init script for zram."
    cat > /etc/init.d/zramswap <<'ZRAM_EOF'
#!/usr/bin/env /lib/init/init-d-script

### BEGIN INIT INFO
# Provides:          zramswap
# Required-Start:    $syslog $time $remote_fs
# Required-Stop:     $syslog $time $remote_fs
# Default-Start:     2 3 4 5
# Default-Stop:      0 1 6
# Short-Description: Linux zramswap setup
# Description:       Devuan init script for zramswap
### END INIT INFO

DAEMON=/usr/sbin/zramswap
PIDFILE=none

_is_active() {
  $DAEMON status >/dev/null 2>&1
  return $?
}

do_start_prepare() {
  if _is_active; then
    log_warning_msg "$NAME is already active"
    exit 3
  fi
}

do_start_cmd_override() {
  $DAEMON start
}

do_stop_prepare() {
  if ! _is_active; then
    log_warning_msg "$NAME is not active"
    exit 3
  fi
}

do_stop_cmd_override() {
  $DAEMON stop
}

do_status_override() {
  $DAEMON status
}

do_restart_override() {
  if _is_active; then
    $DAEMON restart
  else
    $DAEMON start
  fi
}
ZRAM_EOF
    chmod +x /etc/init.d/zramswap
    update-rc.d zramswap defaults &>/dev/null

    # Creating LUKS keyfile to avoid double password prompt
    print_info "Generating random key file to avoid typing password twice at boot."
    mkdir -p /etc/cryptsetup-keys.d
    dd bs=512 count=4 if=/dev/random of=/etc/cryptsetup-keys.d/cryptroot.key &>/dev/null
    chmod 000 /etc/cryptsetup-keys.d/cryptroot.key
    chmod -R g-rwx,o-rwx /etc/cryptsetup-keys.d

    print_info "Adding the key to the encrypted partition."
    printf "%s" "$luks_password" | cryptsetup luksAddKey "$disk_root" /etc/cryptsetup-keys.d/cryptroot.key -d - &>/dev/null

    # Update crypttab to use keyfile
    print_info "Updating crypttab with keyfile."
    echo "cryptroot UUID=$uuid /etc/cryptsetup-keys.d/cryptroot.key luks,discard" > /etc/crypttab

    # Configure initramfs to include the keyfile and crypttab
    print_info "Configuring initramfs to include keyfile."
    echo "KEYFILE_PATTERN=/etc/cryptsetup-keys.d/*" >> /etc/cryptsetup-initramfs/conf-hook
    echo "UMASK=0077" >> /etc/initramfs-tools/initramfs.conf

    # Setting up GRUB
    print_info "Configuring GRUB."
    echo "GRUB_ENABLE_CRYPTODISK=y" >> /etc/default/grub
    sed -i "\,^GRUB_CMDLINE_LINUX=\"\",s,\",&cryptdevice=UUID=$uuid:cryptroot root=/dev/mapper/cryptroot rootflags=subvol=@," /etc/default/grub

    # Generate initramfs
    print_info "Generating initramfs."
    update-initramfs -u -k all &>/dev/null

    # Installing the GRUB bootloader
    print_info "Installing the GRUB bootloader."
    grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=Devuan --recheck &>/dev/null
    update-grub &>/dev/null

    # Install snapper and grub-btrfs dependencies
    print_info "Installing snapper and build dependencies."
    apt-get install -y snapper inotify-tools git make gawk &>/dev/null

    # Build and install grub-btrfs
    print_info "Building and installing grub-btrfs."
    git clone https://github.com/Antynea/grub-btrfs.git /tmp/grub-btrfs &>/dev/null
    cd /tmp/grub-btrfs
    make install &>/dev/null
    cd /
    rm -rf /tmp/grub-btrfs

    # Create sysvinit service for grub-btrfsd (watches for snapshot changes)
    print_info "Creating grub-btrfsd init script."
    cat > /etc/init.d/grub-btrfsd <<'GRUB_BTRFSD_EOF'
#!/bin/sh
### BEGIN INIT INFO
# Provides:          grub-btrfsd
# Required-Start:    $local_fs $remote_fs
# Required-Stop:     $local_fs $remote_fs
# Default-Start:     2 3 4 5
# Default-Stop:      0 1 6
# Short-Description: grub-btrfs snapshot daemon
# Description:       Watches for btrfs snapshot changes and updates GRUB menu
### END INIT INFO

DAEMON=/usr/bin/grub-btrfsd
PIDFILE=/var/run/grub-btrfsd.pid
SNAPSHOTS_DIR="/.snapshots"

case "$1" in
    start)
        echo "Starting grub-btrfsd..."
        if [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
            echo "grub-btrfsd is already running."
            exit 0
        fi
        $DAEMON "$SNAPSHOTS_DIR" &
        echo $! > "$PIDFILE"
        ;;
    stop)
        echo "Stopping grub-btrfsd..."
        if [ -f "$PIDFILE" ]; then
            kill "$(cat "$PIDFILE")" 2>/dev/null
            rm -f "$PIDFILE"
        fi
        ;;
    restart)
        $0 stop
        $0 start
        ;;
    status)
        if [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
            echo "grub-btrfsd is running (PID $(cat "$PIDFILE"))."
        else
            echo "grub-btrfsd is not running."
            exit 1
        fi
        ;;
    *)
        echo "Usage: $0 {start|stop|restart|status}"
        exit 1
        ;;
esac
exit 0
GRUB_BTRFSD_EOF
    chmod +x /etc/init.d/grub-btrfsd
    update-rc.d grub-btrfsd defaults &>/dev/null

    # Update grub with grub-btrfs
    update-grub &>/dev/null

    # Keep APT sandbox override (required for Devuan Excalibur with APT >= 2.9)
    # The _apt user cannot execute the gpgv method properly without systemd
CHROOT_EOF

# Configure snapper outside chroot (avoids systemd dependency)
print_info "Configuring snapper for root and home."
cp /mnt/usr/share/snapper/config-templates/default /mnt/etc/snapper/configs/root
sed -i -e "s|ALLOW_USERS=\"\"|ALLOW_USERS=\"$username\"|" \
    -e 's|SYNC_ACL="no"|SYNC_ACL="yes"|' \
    /mnt/etc/snapper/configs/root
cp /mnt/usr/share/snapper/config-templates/default /mnt/etc/snapper/configs/home
sed -i \
    -e 's|SUBVOLUME="/"|SUBVOLUME="/home"|' \
    -e "s|ALLOW_USERS=\"\"|ALLOW_USERS=\"$username\"|" \
    -e 's|SYNC_ACL="no"|SYNC_ACL="yes"|' \
    /mnt/etc/snapper/configs/home

# Register snapper configs
if [ -f /mnt/etc/conf.d/snapper ]; then
    sed -i 's|SNAPPER_CONFIGS=""|SNAPPER_CONFIGS="root home"|' /mnt/etc/conf.d/snapper
elif [ -f /mnt/etc/default/snapper ]; then
    sed -i 's|SNAPPER_CONFIGS=""|SNAPPER_CONFIGS="root home"|' /mnt/etc/default/snapper
fi

# Set snapper permissions
chmod 750 /mnt/.snapshots
chmod 750 /mnt/home/.snapshots

# Create the first snapshot of the root subvolume
print_info "Creating the first snapshot of the root subvolume."
mkdir -p /mnt/.snapshots/1
cat > /mnt/.snapshots/1/info.xml <<EOF
<?xml version="1.0"?>
<snapshot>
  <type>single</type>
  <num>1</num>
  <date>$(date -u +"%F %T")</date>
  <description>first root subvolume</description>
</snapshot>
EOF
btrfs subvolume snapshot /mnt /mnt/.snapshots/1/snapshot &>/dev/null
snap_id="$(btrfs inspect-internal rootid /mnt/.snapshots/1/snapshot)"
btrfs subvolume set-default "${snap_id}" /mnt

## User Account Configuration
#
# Setting root password
print_info "Setting root password."
echo "root:$root_password" | chroot /mnt chpasswd

# Setting the user
if [[ -n "$username" ]]; then
    print_info "Configuring sudoers to allow sudo group to use sudo."
    echo "%sudo ALL=(ALL:ALL) ALL" > /mnt/etc/sudoers.d/sudo

    print_info "Adding the user $username to the system with root privilege."
    chroot /mnt useradd -m -G sudo -s /bin/bash "$username"

    print_info "Setting user password for $username."
    echo "$username:$user_password" | chroot /mnt chpasswd
fi

## Installation Complete
#
# Total execution time
calculate_and_display_total_time

print_success "The installation is done. You can chroot into /mnt to make further changes. Run 'umount -R /mnt' before rebooting."
echo ""
