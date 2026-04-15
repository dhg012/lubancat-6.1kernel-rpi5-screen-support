# 树莓派 5 寸屏幕驱动部署包 — LubanCat RK3566 (Linux 6.1)

本包提供在运行 Linux 6.1 内核的鲁班猫 RK3566 系列开发板上驱动树莓派 5 寸 DSI 屏幕（800×480，TC358762 桥接芯片 + ATtiny MCU）所需的全部文件。

## 目录结构

```
rpi-5inch-screen-deploy/
├── deploy.sh                   # 一键部署/卸载脚本
├── README.md                   # 本文档
├── modules/
│   ├── rockpi_mcu.ko           # MCU 控制驱动（I2C 地址 0x45，屏幕电源/背光）
│   ├── rockpi_ft5406.ko        # FT5406 触摸屏驱动（I2C 地址 0x38）
│   └── panel-toshiba-tc358762.ko  # TC358762 DSI-to-DPI 面板驱动
├── overlay/
│   ├── rk3566-lubancat-dsi0-vp0-rpi-overlay.dtbo  # 编译好的设备树覆盖
│   └── rk3566-lubancat-dsi0-vp0-rpi-overlay.dts   # 设备树源文件（供参考/重编译）
└── src/                        # 驱动源代码（供重编译或二次开发）
    ├── mcu/
    │   ├── rockpi_mcu.c
    │   └── rockpi_mcu.h
    ├── touchscreen/
    │   ├── rockpi_ft5406.c
    │   └── rockpi_ft5406.h
    └── panel/
        └── panel-toshiba-tc358762.c
```

## 硬件连接

屏幕通过 MIPI DSI0 接口连接，I2C1 总线用于 MCU 和触摸屏通信：

| 组件 | 接口 | I2C 地址 | 说明 |
|------|------|----------|------|
| TC358762 | DSI0 (1-lane) | — | DSI-to-DPI 桥接芯片 |
| ATtiny MCU | I2C1 | 0x45 | 屏幕电源开关、背光亮度控制 |
| FT5406 | I2C1 | 0x38 | 电容触摸屏控制器（800×480，单点触控）|

## 快速部署

### 前提条件

- 鲁班猫 RK3566 系列开发板（LubanCat-Zero / LubanCat-0 等）
- 运行 Linux 6.1.99-rk356x 内核的 Debian 系统
- 树莓派 5 寸 DSI 屏幕已通过排线连接到 DSI0 端口
- 具有 root 权限

### 一键安装

```bash
# 将部署包拷贝到开发板
scp -r rpi-5inch-screen-deploy/ cat@<board-ip>:~/

# 登录开发板后执行
cd ~/rpi-5inch-screen-deploy
sudo ./deploy.sh

# 重启生效
sudo reboot
```

### 卸载

```bash
sudo ./deploy.sh --uninstall
sudo reboot
```

## 手动部署步骤

如果 `deploy.sh` 不适用于你的环境，可按以下步骤手动操作：

### 1. 安装内核模块

```bash
KVER=$(uname -r)
sudo mkdir -p /lib/modules/${KVER}/extra
sudo cp modules/*.ko /lib/modules/${KVER}/extra/
sudo depmod -a ${KVER}
```

### 2. 配置模块开机自动加载

```bash
sudo tee /etc/modules-load.d/rpi-5inch-screen.conf <<EOF
rockpi_mcu
rockpi_ft5406
panel-toshiba-tc358762
EOF
```

> **加载顺序**：`rockpi_mcu` 必须先于 `rockpi_ft5406` 加载，因为触摸屏驱动依赖 MCU 已连接。`panel-toshiba-tc358762` 也依赖 `rockpi_mcu` 的亮度控制接口。

### 3. 安装设备树覆盖

```bash
sudo cp overlay/rk3566-lubancat-dsi0-vp0-rpi-overlay.dtbo /boot/dtbo/
```

### 4. 配置 uEnv.txt

编辑 `/boot/uEnv.txt`：

```ini
# 禁用通用 DSI 自动加载（避免与 RPi 覆盖冲突）
enable_gsdt_auto_load=false

# 加载 RPi 屏幕覆盖（添加到 dtoverlay= 行）
dtoverlay=rk3566-lubancat-dsi0-vp0-rpi-overlay
```

如果 `dtoverlay=` 行已有其他覆盖，用空格分隔即可：

```ini
dtoverlay=rk3566-lubancat-dsi0-vp0-rpi-overlay other-overlay
```

### 5. 重启

```bash
sudo reboot
```

## 验证

重启后执行以下命令确认驱动和屏幕工作正常：

```bash
# 检查模块是否加载
lsmod | grep -E 'rockpi|tc358762'
# 预期输出：
#   panel_toshiba_tc358762   ...
#   rockpi_ft5406            ...
#   rockpi_mcu               ...

# 检查 dmesg 中的驱动日志
dmesg | grep -iE 'rockpi|tc358762|panel'
# 预期看到：
#   rockpi-mcu: rockpi_mcu_probe: address = 0x45
#   find panel: rockpi,tc358762
#   panel enable
#   rockpi_mcu_screen_power_up

# 检查 DRM 连接器状态
cat /sys/class/drm/card0-DSI-1/status
# 预期输出: connected

# 检查设备树中的 panel compatible
cat /proc/device-tree/dsi@fe060000/panel@0/compatible
# 预期输出: rockpi,tc358762

# 检查触摸输入设备
cat /proc/bus/input/devices | grep -A 4 "fts_ts"
```

## 内核版本不匹配时重新编译

预编译的 `.ko` 模块针对内核 `6.1.99-rk356x` 构建。如果目标系统的内核版本不同，需要重新编译。

### 重编译驱动模块

需要对应内核版本的源码树（已完成 `make modules_prepare`）：

```bash
KERNEL_SRC=/path/to/kernel-lbc-develop-6.1
CROSS_COMPILE=aarch64-linux-gnu-
ARCH=arm64

# 确保内核配置中启用了以下选项（menuconfig 或直接修改 .config）：
#   CONFIG_ROCKPI_MCU=m
#   CONFIG_TOUCHSCREEN_ROCKPI_FT5406=m
#   CONFIG_DRM_PANEL_TOSHIBA_TC358762=m

# 将源代码拷贝到内核源码树对应位置
cp src/mcu/rockpi_mcu.c src/mcu/rockpi_mcu.h \
   ${KERNEL_SRC}/drivers/misc/
cp src/touchscreen/rockpi_ft5406.c src/touchscreen/rockpi_ft5406.h \
   ${KERNEL_SRC}/drivers/input/touchscreen/
cp src/panel/panel-toshiba-tc358762.c \
   ${KERNEL_SRC}/drivers/gpu/drm/panel/

# 在各自的 Kconfig 和 Makefile 中添加条目（见下文），然后：
make ARCH=${ARCH} CROSS_COMPILE=${CROSS_COMPILE} lubancat_linux_rk356x_defconfig
# 启用三个模块后：
make ARCH=${ARCH} CROSS_COMPILE=${CROSS_COMPILE} modules -j$(nproc)
```

#### Kconfig 条目

**drivers/misc/Kconfig** — 在文件末尾 `endmenu` 前添加：

```
config ROCKPI_MCU
	tristate "Rockpi MCU driver for RPi display"
	depends on I2C
	help
	  I2C driver for the ATtiny MCU on the RPi 5-inch display.
	  Controls power sequencing and backlight brightness.
```

**drivers/input/touchscreen/Kconfig** — 在文件末尾 `endif` 前添加：

```
config TOUCHSCREEN_ROCKPI_FT5406
	tristate "Rockpi FT5406 touchscreen driver"
	depends on I2C
	help
	  I2C driver for the FT5406 capacitive touchscreen controller
	  on the RPi 5-inch display.
```

**drivers/gpu/drm/panel/Kconfig** — 在文件末尾 `endmenu` 前添加：

```
config DRM_PANEL_TOSHIBA_TC358762
	tristate "Toshiba TC358762 DSI-DPI bridge panel driver"
	depends on OF
	depends on DRM_MIPI_DSI
	depends on BACKLIGHT_CLASS_DEVICE
	help
	  DRM panel driver for the Toshiba TC358762 DSI-to-DPI bridge
	  used on RPi 5-inch displays with RockPi MCU control.
```

#### Makefile 条目

```makefile
# drivers/misc/Makefile — 添加：
obj-$(CONFIG_ROCKPI_MCU)                 += rockpi_mcu.o

# drivers/input/touchscreen/Makefile — 添加：
obj-$(CONFIG_TOUCHSCREEN_ROCKPI_FT5406)  += rockpi_ft5406.o

# drivers/gpu/drm/panel/Makefile — 添加：
obj-$(CONFIG_DRM_PANEL_TOSHIBA_TC358762) += panel-toshiba-tc358762.o
```

### 重编译设备树覆盖

```bash
make ARCH=${ARCH} CROSS_COMPILE=${CROSS_COMPILE} rockchip/overlay/rk3566-lubancat-dsi0-vp0-rpi-overlay.dtbo
```

或手动使用 dtc：

```bash
cpp -nostdinc -I ${KERNEL_SRC}/include -undef -x assembler-with-cpp \
    overlay/rk3566-lubancat-dsi0-vp0-rpi-overlay.dts | \
    dtc -@ -I dts -O dtb -o overlay/rk3566-lubancat-dsi0-vp0-rpi-overlay.dtbo
```

## 设备树覆盖说明

覆盖文件 `rk3566-lubancat-dsi0-vp0-rpi-overlay.dts` 执行以下操作：

| Fragment | Target | 作用 |
|----------|--------|------|
| fragment@0 | route_dsi0 | 启用 DSI0 路由，连接到 VP0 |
| fragment@1 | video_phy0 | 启用 MIPI DPHY |
| fragment@2 | dsi0_in_vp0 | 启用 VP0→DSI0 通路 |
| fragment@3 | dsi0_in_vp1 | 禁用 VP1→DSI0（互斥）|
| fragment@4 | dsi0 | 配置面板节点 (rockpi,tc358762) 及端口连接 |
| fragment@5 | i2c1 | 添加 MCU (0x45) 和触摸屏 (0x38) 节点 |
| fragment@6-9 | hdmi / route_hdmi | 禁用 HDMI 输出（DSI 与 HDMI 共用 VP0）|

> **注意**：如果需要同时使用 HDMI，可删除 fragment@6-9 并将 DSI 路由到 VP1（需修改 fragment@2/3 以及 fragment@0 中的 connect）。

## 故障排查

| 症状 | 可能原因 | 解决方案 |
|------|----------|----------|
| 模块加载失败 `insmod: ERROR: could not insert module` | 内核版本不匹配 | 按上述说明重新编译模块 |
| `rockpi_mcu` 探测失败，dmesg 显示 `init_cmd_check failed` | I2C 通信失败 / 屏幕排线未连好 | 检查排线连接；用 `i2cdetect -y 1` 确认 0x45 地址 |
| 屏幕不亮但 DRM 显示 connected | MCU 电源序列未执行 | 确认 `rockpi_mcu` 模块先于面板驱动加载 |
| 触摸不工作 | `rockpi_ft5406` 加载超时 | 确认 `rockpi_mcu` 已加载并连接成功 |
| DSI overlay 与其他覆盖冲突 | `enable_gsdt_auto_load=true` | 在 `/boot/uEnv.txt` 中设置为 `false` |
| 重启后仍显示 HDMI | overlay 未生效 | 确认 `/boot/uEnv.txt` 中 `dtoverlay=` 包含覆盖名 |

## 适用硬件

- **开发板**：鲁班猫 RK3566 系列（LubanCat-Zero / LubanCat-0 / LubanCat-1 等使用 DSI0 + I2C1 的型号）
- **屏幕**：树莓派 5 寸 DSI 屏幕（800×480，TC358762 + ATtiny MCU + FT5406 触摸）
- **内核**：Linux 6.1.x (lubancat rk356x 分支)
- **系统**：Debian 12 (bookworm) / Ubuntu 等基于 systemd 的发行版

## 许可证

驱动源代码遵循 GPL v2 许可证，详见各源文件头部声明。
