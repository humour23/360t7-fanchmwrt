# FanchmWrt for 奇虎 360T7

用 GitHub Actions 云编译 [FanchmWrt](https://www.fanchmwrt.com/)（OpenWrt 分支，`fanchmwrt-26.11`，内核 6.18）的 360T7 固件。

## 这个配方解决什么

FanchmWrt 上游 `mediatek/filogic` 已经原生支持 360T7（`qihoo_360t7` / `qihoo_360t7-ubi`），
所以这里是**改配置**而不是移植，产物即为官方设备定义 + 完整功能集。

关键点一：**默认的 `wpad-basic-mbedtls` 编不出 11v**。
精简版 wpad 对应的 `hostapd-basic.config` 里没有 `CONFIG_WNM=y`，
于是 `bss_transition`（802.11v BSS 过渡管理）根本不存在，11v 开关点了也没效果。
本配方强制使用 `wpad-openssl`（hostapd full，含 11k/v/r/w）并显式排除所有精简变体，
`prepare.sh` 里做了硬校验，任何一个开关没生效就直接失败，不会编出一个“看起来有但实际没有”的固件。

首启脚本 `files/etc/uci-defaults/99-wifi-11v` 会默认打开 11k/11v/11r。

关键点二：**内置 `relayd`（同网段无线中继）**。
没有 relayd，无线中继只能做 NAT（下游设备在另一个网段，不能与主网互访）；
有它就能把 STA 侧和 AP/LAN 侧拼成同一个网段，而且**不要求主路由支持 WDS/4addr 或 802.11s**。
本配方内置 `relayd` + `luci-proto-relay`（LuCI 里的「中继桥」协议），刷完即可用。用法见下文。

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

## 同网段无线中继（relayd）

固件已内置 `relayd` 和 `luci-proto-relay`，刷完就能用，不用再 `opkg install`。

**原理**：relayd 是二层「伪桥」——它改写 ARP/NDP、转发 DHCP 广播，把 STA 侧（`wwan`）与 AP/LAN 侧（`lan`）拼成一个逻辑网段。
所以主路由不需要支持 WDS/4addr 或 802.11s mesh，普通家用路由就能当下游的“同网段扩展”。

**代价**：广播多绕一层，CPU 占用比纯二层桥略高；IPv6 支持不完整。
要跑满带宽或有 IPv6 需求时，主路由支持 WDS 就用 `option wds '1'` 的真二层桥，别上 relayd。

360T7 是双频，推荐分工：**5G 做 STA 连主路由（`wwan`），2.4G 开 AP 给自家设备（`lan`）**，两个频段互不抢时隙。

### 一、LuCI 五步

1. 网络 → 无线 → 扫描 → 加入主路由的网络；名称填 `wwan`，防火墙区域选 `lan`。
2. 网络 → 无线 → 添加：模式「接入点 AP」，SSID/密码自定，网络选 `lan`。
3. 网络 → 接口 → 添加新接口：名称 `repeater_bridge`，协议选**中继桥（Relay Bridge）**。
4. 编辑 `repeater_bridge`：中继勾上 `lan` 和 `wwan`（本地 IPv4 地址留空），防火墙区域保持「未指定」。
5. 网络 → DHCP/DNS → 编辑 `lan`，勾上「忽略此接口」关掉本机 DHCP，地址让主路由发。

### 二、等价命令行（SSH 里直接跑）

```sh
# 0) 先确认频段对应的 radio 名（360T7 一般是 radio0=2.4G、radio1=5G）
uci show wireless | grep -E 'wifi-device|\.band=|\.channel='

# 1) lan 关 DHCP：地址交给主路由下发
uci set dhcp.lan.ignore='1'
uci -q delete dhcp.lan.dhcpv6
uci -q delete dhcp.lan.ndp
uci -q delete dhcp.lan.ra
uci commit dhcp

# 2) 5G 做 STA 连主路由 -> wwan
uci -q delete wireless.sta
uci set wireless.sta=wifi-iface
uci set wireless.sta.device='radio1'
uci set wireless.sta.mode='sta'
uci set wireless.sta.ssid='主路由SSID'
uci set wireless.sta.key='主路由密码'
uci set wireless.sta.encryption='psk2'
uci set wireless.sta.network='wwan'

# 3) 2.4G 开 AP 给自家设备 -> lan
uci -q delete wireless.ap
uci set wireless.ap=wifi-iface
uci set wireless.ap.device='radio0'
uci set wireless.ap.mode='ap'
uci set wireless.ap.ssid='中继SSID'
uci set wireless.ap.key='中继密码'
uci set wireless.ap.encryption='psk2'
uci set wireless.ap.network='lan'

# 4) wwan 走 DHCP 客户端（relayd 会把 DHCP 广播转给主路由）
uci -q delete network.wwan
uci set network.wwan=interface
uci set network.wwan.proto='dhcp'

# 5) 中继桥：把 lan 和 wwan 二层打通（关键）
uci -q delete network.repeater_bridge
uci set network.repeater_bridge=interface
uci set network.repeater_bridge.proto='relay'
uci set network.repeater_bridge.network='lan'
uci add_list network.repeater_bridge.network='wwan'

# 6) 防火墙：wwan 并入 lan 区，转发放开（可选，但双向互访时需要）
uci -q del_list firewall.@zone[0].network='wwan'
uci add_list firewall.@zone[0].network='wwan'
uci set firewall.@zone[0].input='ACCEPT'
uci set firewall.@zone[0].output='ACCEPT'
uci set firewall.@zone[0].forward='ACCEPT'

uci commit network
uci commit wireless
uci commit firewall
/etc/init.d/relayd enable
wifi reload
/etc/init.d/network restart
/etc/init.d/relayd restart
```

### 三、验证

```sh
ps | grep -c '[r]elayd'                                            # 应有 1 个进程
ubus call network.interface.wwan status | grep -E 'up|address'     # wwan 已从主路由拿到地址
iw dev                                                             # sta 已连上主路由、ap 已起来
ip -4 route | grep default                                         # 默认网关 = 主路由 LAN 地址
```

### 四、常见坑

- **下游拿不到 IP**：先确认 `lan` 的 DHCP 真关了（`uci show dhcp.lan.ignore` 应为 `1`），并确认 `repeater_bridge` 里 `lan`、`wwan` 都勾上了。
- **relayd 没起来**：`proto relay` 的接口里若写了不存在的网络名，relayd 会直接不启动（见 `/etc/init.d/relayd` 的 `resolve_network`）。先把 `wwan` 建好并 up 起来。
- **主网能访问中继设备，反向访不到**：防火墙 `lan` 区的 `input`/`forward` 改 `ACCEPT`。
- **速度只有一半**：单射频同时 STA+AP 会把时隙对半分；把 STA 和 AP 放到不同频段，或改用 WDS 二层桥。

## 怎么用

- 改 `config/360t7.fragment` 增减软件包，push 后自动触发构建。
- 也可以 Actions 页面手动 `Run workflow`，可改源码分支 / 并行数 / 时间预算。
- 成功的固件会自动发 Release，手机点链接就能下。
