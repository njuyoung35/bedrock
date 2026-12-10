{ vars, ... }:
{
  # 기존 파티션 테이블을 건드리지 않는다. 두 개의 "disk"는 실제로는 파티션이다.
  # disko의 destroy 경로는 쓰지 않는다(USB ISO 수동 설치: docs/hosts/mantle.md §3.4).
  # 남은 역할은 fileSystems(/ , /boot/efi) 선언뿐이지만, 실수로 disko를 실행해도
  # 실행 중인 루트 파티션이 wipefs되지 않도록 destroy는 모두 false로 둔다.
  disko.devices = {
    # p5: NixOS 루트. 포맷은 설치 시 mkfs로 명시 수행한다.
    disk.root = {
      type = "disk";
      device = vars.disk.rootPartition;
      destroy = false;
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
