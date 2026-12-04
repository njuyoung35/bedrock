{
  lib,
  pkgs,
  vars,
  ...
}:
let
  cfg = vars.console;
in
{
  # ── TTY 콘솔: 밝기와 블랭킹 ─────────────────────────────────────────────
  # 이 호스트는 화면을 보지 않는 서버다. 부팅 후 백라이트를 낮추고, 입력이 없으면
  # 커널이 VT를 비운다. 블랭킹은 아무 키나 누르면 즉시 해제된다.
  #
  # consoleblank는 커널 커맨드라인 파라미터라서 재부팅 후에도 유지되고,
  # setterm 같은 런타임 도구 없이도 동작한다.
  boot.kernelParams = lib.optionals (cfg.blankSeconds > 0) [
    "consoleblank=${toString cfg.blankSeconds}"
  ];

  systemd.services.console-backlight = lib.mkIf (cfg.backlightPercent > 0) {
    description = "Lower the panel backlight for headless console use";
    wantedBy = [ "multi-user.target" ];
    # systemd-backlight@ (sysinit)가 저장된 밝기를 복원한 뒤에 덮어쓴다.
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    path = [ pkgs.coreutils ];
    script = ''
      set -eu
      target=${toString cfg.backlightPercent}
      found=0
      for dev in /sys/class/backlight/*; do
        [ -d "$dev" ] || continue
        found=1
        max="$(cat "$dev/max_brightness")"
        value=$(( max * target / 100 ))
        [ "$value" -ge 1 ] || value=1
        echo "$value" > "$dev/brightness"
        echo "backlight $dev -> $value/$max"
      done
      # 백라이트가 없는 하드웨어에서도 유닛이 실패하지 않게 한다.
      [ "$found" -eq 1 ] || echo "no backlight device"
    '';
  };

  # ── 뚜껑 닫기 / 유휴 ────────────────────────────────────────────────────
  # systemd-logind 기본값(HandleLidSwitch=suspend)이면 뚜껑을 닫는 순간 서버가
  # 잠든다. 노트북을 서버로 쓰므로 무시한다.
  services.logind.settings.Login = {
    IdleAction = "ignore";
  }
  // lib.optionalAttrs cfg.ignoreLidSwitch {
    HandleLidSwitch = "ignore";
    HandleLidSwitchExternalPower = "ignore";
    HandleLidSwitchDocked = "ignore";
  };
}
