{ vars, ... }:
{
  # 기존 파티션 테이블을 건드리지 않는다. 두 개의 "disk"는 실제로는 파티션이다.
  disko.devices = {
    # p5: Debian 루트. destroy=true로 wipefs 후 ext4를 새로 만든다.
    disk.root = {
      type = "disk";
      device = vars.disk.rootPartition;
      destroy = true;
      content = {
        type = "filesystem";
        format = "ext4";
        mountpoint = "/";
        mountOptions = [ "noatime" ];
      };
    };

    # p3: 기존 100M ESP. destroy=false + 이미 vfat이므로 disko는 포맷하지 않고
    # /boot/efi에 그대로 마운트한다(디스크의 Debian EFI 파일 보존).
    disk.esp = {
      type = "disk";
      device = vars.disk.espPartition;
      destroy = false;
      content = {
        type = "filesystem";
        format = "vfat";
        mountpoint = "/boot/efi";
        mountOptions = [ "umask=0077" ];
      };
    };
  };
}
