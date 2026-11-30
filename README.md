# FanchmWrt for 奇虎 360T7

用 GitHub Actions 云编译 [FanchmWrt](https://www.fanchmwrt.com/)（OpenWrt 分支，`fanchmwrt-26.11`，内核 6.18）的 360T7 固件。

## 这个配方解决什么

FanchmWrt 上游 `mediatek/filogic` 已经原生支持 360T7（`qihoo_360t7` / `qihoo_360t7-ubi`），
所以这里是**改配置**而不是移植，产物即为官方设备定义 + 完整功能集。

关键点：**默认的 `wpad-basic-mbedtls` 编不出 11v**。
精简版 wpad 对应的 `hostapd-basic.config` 里没有 `CONFIG_WNM=y`，
于是 `bss_transition`（802.11v BSS 过渡管理）根本不存在，11v 开关点了也没效果。
本配方强制使用 `wpad-openssl`（hostapd full，含 11k/v/r/w）并显式排除所有精简变体，
`prepare.sh` 里做了硬校验，任何一个开关没生效就直接失败，不会编出一个“看起来有但实际没有”的固件。

首启脚本 `files/etc/uci-defaults/99-wifi-11v` 会默认打开 11k/11v/11r。

## 产物

一次运行同时产出两个变体：

| 文件 | 适用 |
| --- | --- |
| `*-qihoo_360t7-squashfs-sysupgrade.itb` | 原厂 / 普通 NAND 布局 |
| `*-qihoo_360t7-ubi-squashfs-sysupgrade.itb` | UBI 布局（刷过 UBI 版引导的机器） |

另有 `*-bl31-uboot.fip`、`*-preloader.bin` 供需要重写引导的场景使用（有风险，一般不用）。

不确定版本就用普通 NAND 那个。

## 刷机

1. 按住 reset 上电进入 U-Boot 恢复页（默认 `192.168.1.1`）。
2. 上传对应的 `*-sysupgrade.itb`。
3. 重启后管理地址 `192.168.1.1`，默认无密码。

## 怎么用

- 改 `config/360t7.fragment` 增减软件包，push 后自动触发构建。
- 也可以 Actions 页面手动 `Run workflow`，可改源码分支 / 并行数 / 时间预算。
- 成功的固件会自动发 Release，手机点链接就能下。
