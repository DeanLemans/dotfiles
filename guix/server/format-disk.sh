#!/bin/sh
# fresh machine, from the guix install image: erases a disk, makes an efi partition + a btrfs with the
# layout config.scm expects (labels %efi-label + %disk-label, subvolumes rootfs home world tmp) and
# mounts it on /mnt. then: guix system init (see the install notes in the repo readme)
# usage: sh format-disk.sh /dev/sdX
set -eu
disk=${1:?usage: sh format-disk.sh /dev/sdX}
printf 'ERASE %s? type the device name to go on: ' "$disk"
read -r answer
[ "$answer" = "$disk" ] || {
	echo "aborted" >&2
	exit 1
}

# /dev/nvme0n1 + /dev/mmcblk0 name their partitions ...p1, /dev/sda ...1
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
