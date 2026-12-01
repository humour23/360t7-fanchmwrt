#!/usr/bin/env bash
# 生成 360T7 适配树：feeds + .config + 硬校验（防静默降级）
set -euo pipefail

SRC="${SRC:?SRC 未设置}"
KIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$SRC"

# 摘掉 video feed：它里面的 qt5/qt6 Config.in 存在 kconfig 递归依赖，
# 会让 make defconfig 直接 exit 1 中断。
# 路由器固件用不到 ffmpeg/gstreamer/qt，去掉不影响任何已选包。
echo "=== 0/7 移除 video feed（规避 qt5/qt6 的 kconfig 递归依赖） ==="
if grep -q '^src-git video ' feeds.conf.default; then
	sed -i 's|^src-git video |# src-git video |' feeds.conf.default
	echo "  已禁用 video feed"
else
	echo "  video feed 已不在 feeds.conf.default 中"
fi

echo "=== 1/7 设备定义检查 ==="
grep -q 'Device/qihoo_360t7$' target/linux/mediatek/image/filogic.mk \
  || { echo "ERROR: 该分支不含 qihoo_360t7 设备定义"; exit 1; }
grep -q 'Device/qihoo_360t7-ubi' target/linux/mediatek/image/filogic.mk \
  || { echo "ERROR: 该分支不含 qihoo_360t7-ubi 设备定义"; exit 1; }
grep -n 'KERNEL_PATCHVER' target/linux/mediatek/Makefile || true

echo "=== 2/7 feeds update ==="
./scripts/feeds update -a >feeds-update.log 2>&1 || { tail -60 feeds-update.log; exit 1; }
echo "=== 3/7 feeds install ==="
./scripts/feeds install -a >feeds-install.log 2>&1 || { tail -60 feeds-install.log; exit 1; }

echo "=== 4/7 叠加客制化 files（11v 默认配置） ==="
mkdir -p files
cp -a "$KIT/files/." files/
chmod 0755 files/etc/uci-defaults/* 2>/dev/null || true
find files -type f | sed 's/^/  /'

echo "=== 5/7 hostapd full 的 WNM（11v）自检 ==="
if grep -qx 'CONFIG_WNM=y' package/network/services/hostapd/files/hostapd-full.config; then
    echo "  OK   hostapd-full.config 含 CONFIG_WNM"
else
    echo "  ERROR: hostapd-full.config 没有 CONFIG_WNM，11v 起不来"
    exit 1
fi

# 注意：单 profile 的设备选择是 kconfig 的 choice，同一次只能选一个设备；
# 要一次编出普通 NAND + UBI 两个变体，必须开 multi-profile 并用
# CONFIG_TARGET_DEVICE_<conf>_<id> 形式逐个勾选。
echo "=== 6/7 生成 .config ==="
cat >.config <<'EOF'
CONFIG_TARGET_mediatek=y
CONFIG_TARGET_mediatek_filogic=y
CONFIG_TARGET_MULTI_PROFILE=y
CONFIG_TARGET_ALL_PROFILES=n
CONFIG_TARGET_DEVICE_mediatek_filogic_DEVICE_qihoo_360t7=y
CONFIG_TARGET_DEVICE_mediatek_filogic_DEVICE_qihoo_360t7-ubi=y
EOF
make defconfig >/dev/null
cat "$KIT/config/360t7.fragment" >>.config
make defconfig >/dev/null

echo "=== 7/7 关键开关校核 ==="
must=(
    "CONFIG_TARGET_MULTI_PROFILE=y"
    "CONFIG_TARGET_DEVICE_mediatek_filogic_DEVICE_qihoo_360t7=y"
    "CONFIG_TARGET_DEVICE_mediatek_filogic_DEVICE_qihoo_360t7-ubi=y"
    "CONFIG_PACKAGE_luci-theme-fanchmwrt=y"
    "CONFIG_PACKAGE_kmod-fwx=y"
    "CONFIG_PACKAGE_kmod-shortcut-fe=y"
    "CONFIG_PACKAGE_kmod-nft-fullcone=y"
    "CONFIG_PACKAGE_libfwx_common=y"
    "CONFIG_PACKAGE_fwxd=y"
    "CONFIG_PACKAGE_wpad-openssl=y"
)
fail=0
for k in "${must[@]}"; do
    if grep -qx "$k" .config; then echo "  OK   $k"; else echo "  MISS $k"; fail=1; fi
done
if grep -qx 'CONFIG_PACKAGE_wpad-basic-mbedtls=y' .config; then
    echo "  ERROR: wpad-basic-mbedtls 仍被选中，会与 wpad-openssl 冲突且 11v 不可用"
    fail=1
else
    echo "  OK   wpad-basic-mbedtls 已排除"
fi
fwxn=$(grep -c '^CONFIG_PACKAGE_luci-app-fwx-.*=y$' .config || true)
echo "  luci-app-fwx-* ：$fwxn (期望 19)"
[ "$fail" -eq 0 ] || { echo "ERROR: 配置未生效"; exit 1; }
echo "  选中包总数: $(grep -c '^CONFIG_PACKAGE_.*=y$' .config || true)"
echo "=== 适配树就绪 ==="
