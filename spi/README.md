# SPI Protocol RTL Implementation

SPI (Serial Peripheral Interface) Master 与 Slave 控制器的 RTL 实现，支持全部 4 种 SPI 模式，包含完整的仿真验证平台。

## 特性

- **4 种 SPI 模式**：CPOL=0/1, CPHA=0/1
- **可配置数据位宽**：1-32 bits（默认 8）
- **可配置 SCLK 频率**：通过 `clk_div` 分频
- **全双工传输**：MOSI/MISO 同时工作
- **MSB-first** 传输
- **2 级同步器**：Slave 端跨时钟域处理
- **完整仿真验证**：14 项测试，覆盖所有模式

## 项目结构

```
spi/
├── rtl/
│   ├── spi_master.v        # SPI Master 控制器
│   ├── spi_slave.v         # SPI Slave 控制器
│   └── spi_top.v           # 顶层封装（综合用）
├── tb/
│   └── tb_spi.v            # Testbench（14 项测试）
├── sim/
│   ├── run_sim.sh          # Icarus Verilog 快速仿真
│   └── vcs/
│       ├── rtl_sim.sh      # VCS 前仿真
│       └── gate_sim.sh     # VCS 后仿真（SDF 反标）
├── syn/
│   ├── run_syn.sh          # 综合脚本（Yosys / DC）
│   └── yosys_syn.tcl       # Yosys 综合命令
├── flist.f                 # RTL 文件列表
└── Makefile                # 顶层 Makefile
```

## 快速开始

### RTL 仿真（Icarus Verilog）

```bash
make rtl_sim
```

查看波形：
```bash
make view_wave
# 或: gtkwave sim/build/tb_spi.vcd
```

### VCS 仿真

```bash
# 前仿真
make vcs_rtl

# 综合 + 后仿真（SDF 反标）
make vcs_all

# 指定延迟 corner
make vcs_gate SDF_CORNER=max
```

### GUI 模式

```bash
make vcs_rtl GUI=1        # DVE 图形界面
```

## SPI 模式

| Mode | CPOL | CPHA | SCLK Idle | Sample Edge | Shift Edge |
|------|------|------|-----------|-------------|-------------|
| 0    | 0    | 0    | LOW       | ↑ (rising)  | ↓ (falling) |
| 1    | 0    | 1    | LOW       | ↓ (falling) | ↑ (rising)  |
| 2    | 1    | 0    | HIGH      | ↓ (falling) | ↑ (rising)  |
| 3    | 1    | 1    | HIGH      | ↑ (rising)  | ↓ (falling) |

## 时序图（Mode 0）

```
CS   \_______________________________________________/
SCLK ____/‾‾‾\___/‾‾‾\___/‾‾‾\___/‾‾‾\___/‾‾‾\___
MOSI ----<b7>----<b6>----<b5>----<b4>---- ... ----<b0>
MISO ----<b7>----<b6>----<b5>----<b4>---- ... ----<b0>
      ^    ^       ^       ^       ^           ^
      |    |       |       |       |           |
    CS↓  SCLK↑   SCLK↓   SCLK↑   SCLK↓       SCLK↑  CS↑
        sample   shift   sample  shift       sample
```

## 仿真测试覆盖

| # | 测试 | 状态 |
|---|------|------|
| 1 | Mode 0 基本传输 (0xA5 ↔ 0x5A) | ✓ |
| 2 | 全 1 / 全 0 (0xFF ↔ 0x00) | ✓ |
| 3 | 交替位 (0x55 ↔ 0xAA) | ✓ |
| 4 | Mode 1 (CPOL=0, CPHA=1) | ✓ |
| 5 | Mode 2 (CPOL=1, CPHA=0) | ✓ |
| 6 | Mode 3 (CPOL=1, CPHA=1) | ✓ |
| 7 | 背靠背连续传输 (3 次) | ✓ |
| 8 | 4-bit 可变位宽 | ✓ |
| 9 | 慢速 SCLK (clk_div=20) | ✓ |
| 10 | 快速 SCLK (clk_div=4) | ✓ |
| 11 | 4 种模式一致性对比 | ✓ |
| 12 | Busy 信号检查 | ✓ |

## 环境要求

- **RTL 仿真**: [Icarus Verilog](http://iverilog.icarus.com/) 或 [Verilator](https://www.veripool.org/verilator/)
- **VCS 仿真**: Synopsys VCS (需要 license)
- **综合**: [Yosys](https://yosyshq.net/yosys/) 或 Synopsys Design Compiler
- **波形查看**: [GTKWave](http://gtkwave.sourceforge.net/) 或 Verdi/DVE

## License

MIT
