#!/usr/bin/env bash
# 收集 360T7 产物到 out/，并生成 sha256sums 与刷机说明
set -uo pipefail
KIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WS="${GITHUB_WORKSPACE:-$KIT}"
SRC="${SRC:-$WS/openwrt}"
OUT="$WS/out"
mkdir -p "$OUT"

D="$SRC/bin/targets/mediatek/filogic"
if [ -d "$D" ]; then
    find "$D" -maxdepth 1 -type f \
        \( -name '*qihoo_360t7*sysupgrade.itb' -o -name '*qihoo_360t7*bl31-uboot.fip' -o -name '*qihoo_360t7*preloader.bin' \) \
        -exec cp -v {} "$OUT"/ \;
fi

if ls "$OUT"/*.itb >/dev/null 2>&1; then
    cat > "$OUT/刷机说明.txt" <<'NOTE'
360T7 刷机说明

两个变体的区别：
  *-qihoo_360t7-squashfs-sysupgrade.itb        原厂/普通 NAND 布局
  *-qihoo_360t7-ubi-squashfs-sysupgrade.itb    UBI 布局（刷过 UBI 版引导/固件的机器）
不确定就先用非 UBI 版；两个变体都在同一个 Release 里。

推荐路径（不换引导）：
1. 机器按住 reset 上电，进入 U-Boot 恢复页面（默认 192.168.1.1）。
2. 上传对应的 *-sysupgrade.itb。
3. 自动重启，管理地址 192.168.1.1，无密码。

bl31-uboot.fip / preloader.bin 是给需要重写引导的场景准备的，
刷新引导有变砖风险，除非明确知道自己在做什么，否则不要刷。
NOTE
fi

cd "$OUT" && sha256sum *.itb *.fip *.bin 2>/dev/null > sha256sums || true
ls -l "$OUT"
