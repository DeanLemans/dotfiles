#!/bin/sh
# ⚠ erases disk: sh format-disk.sh /dev/sdX
# fresh machine, from guix install image: layout config.scm expects, mounted on /mnt. next: guix system init (readme)
set -eu
disk=${1:?usage: sh format-disk.sh /dev/sdX}
printf 'ERASE %s? type the device name to go on: ' "$disk"
read -r answer
[ "$answer" = "$disk" ] || {
	echo "aborted" >&2
	exit 1
}

# nvme0n1 + mmcblk0 name partitions ...p1, sda ...1
case $disk in
	*[0-9]) part=${disk}p ;;
	*) part=$disk ;;
esac

parted --script "$disk" mklabel gpt \
	mkpart EFI fat32 1MiB 513MiB set 1 esp on \
	mkpart guix btrfs 513MiB 100%
mkfs.vfat -n EFI "${part}1"
mkfs.btrfs -f -L guix "${part}2"

mount "${part}2" /mnt
for subvolume in rootfs home world tmp; do
	btrfs subvolume create "/mnt/$subvolume"
done
umount /mnt

mount -o subvol=rootfs LABEL=guix /mnt
mkdir -p /mnt/home /mnt/srv/minecraft /mnt/tmp /mnt/boot/efi
mount -o subvol=home LABEL=guix /mnt/home
mount -o subvol=world LABEL=guix /mnt/srv/minecraft
mount -o subvol=tmp LABEL=guix /mnt/tmp
mount LABEL=EFI /mnt/boot/efi
