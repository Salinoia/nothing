# 雷达信号处理项目

## 项目概述

本项目是一个基于CUDA的高性能雷达信号处理系统，实现了雷达信号处理中的核心算法，包括恒虚警检测(CFAR)、动目标检测(MTD)、匹配滤波等。项目采用现代C++和CUDA混合编程，充分利用GPU的并行计算能力实现高效的信号处理。

## 项目结构说明

```
├── CMakeLists.txt            # 主项目CMake构建配置文件
├── README.md                 # 项目说明文档
├── include/                  # 公共头文件目录
│   ├── DataPool.h            # 数据池管理类
│   ├── ThreadLogger.h        # 线程安全日志系统
│   ├── cdev_sgdma.h          # DMA设备控制接口
│   ├── dma_utils.c           # DMA工具函数
│   ├── parameters.h          # 系统参数配置
│   ├── test.h                # 测试框架定义
│   └── utils.h               # 通用工具函数
├── src/                      # 主源代码目录
│   ├── CMakeLists.txt        # 源代码构建配置
│   ├── algorithm/            # 核心算法实现
│   │   ├── CFAR.cu           # 恒虚警检测GPU实现
│   │   ├── DataPool.cu       # 数据池GPU实现
│   │   ├── FrameParser.cu    # 雷达帧解析
│   │   ├── MTD.cu            # 动目标检测算法
│   │   ├── MatchFilter.cu    # 匹配滤波器实现
│   │   ├── RD_LH_MTD.cu      # 距离-多普勒联合处理
│   │   ├── RealTimeMTD.cu    # 实时动目标检测
│   │   └── ThreadLogger.cu   # 日志系统实现
│   └── main.cu               # 主程序入口
└── tests/                    # 测试代码目录
    ├── CMakeLists.txt        # 测试构建配置
    ├── cfar_test/            # CFAR算法测试
    ├── frame_parser_test/    # 帧解析测试
    ├── match_filter_test/    # 匹配滤波测试
    ├── mtd_test/             # MTD算法测试
    ├── rsvd_test/            # 预留测试目录
    └── streamed_test/        # 流处理测试
```

## 系统要求

### 硬件要求
- NVIDIA GPU (Compute Capability 6.0+)
- 支持DMA传输的设备
- 至少8GB显存(推荐)

### 软件依赖
- CMake 3.18+
- CUDA Toolkit 11.0+
- Eigen3 3.3+
- (可选) C++17兼容编译器

## 构建指南

### 基础构建

1. 创建构建目录：
   ```bash
   mkdir build && cd build
   ```

2. 配置项目：
   ```bash
   cmake .. -DCMAKE_BUILD_TYPE=Release
   ```

3. 编译项目：
   ```bash
   make -j$(nproc)
   ```

### 测试构建

启用测试套件：
```bash
cmake .. -DBUILD_TESTS=ON
make -j$(nproc)
```

### 安装选项

安装到系统目录(可选)：
```bash
make install
```

## 功能模块

### 核心算法

1. **恒虚警检测(CFAR)**
   - 实现CA-CFAR、OS-CFAR等变种
   - 支持多通道并行处理

2. **动目标检测(MTD)**
   - 基于FFT的多普勒分析
   - 支持批处理和实时处理模式

3. **匹配滤波**
   - 脉冲压缩实现
   - 支持多种参考信号类型

4. **实时信号处理**
   - 低延迟处理流水线
   - DMA数据传输优化

### 辅助模块

1. **数据池(DataPool)**
   - 高效的GPU内存管理
   - 零拷贝数据传输支持

2. **线程日志系统**
   - 多线程安全日志记录
   - 性能分析工具集成

## 使用说明

### 主程序运行

```bash
./src/main_program [参数文件]
```

### 测试执行

```bash
# 执行特定测试
./tests/[测试目录]/[测试可执行文件] 

# 示例：运行CFAR测试
./tests/mtd_test/mtd_test
```

### 参数配置

通过修改`include/parameters.h`或运行时指定参数文件来调整系统参数：
```cpp
// 示例参数配置
#define SAMPLE_RATE 100e6    // 采样率100MHz
#define PULSE_WIDTH 10e-6    // 脉冲宽度10μs
```

## 开发指南

1. 添加新算法：
   - 在`src/algorithm/`目录下创建新的.cu文件
   - 在相应头文件中声明接口
   - 更新CMakeLists.txt添加新源文件

2. 添加测试：
   - 在`tests/`下创建新测试目录
   - 实现测试用例
   - 更新测试CMakeLists.txt

3. 性能分析：
   - 使用NVIDIA Nsight工具
   - 内置性能计数器
   - 通过ThreadLogger记录时间戳

## 注意事项

1. DMA操作需要特定硬件支持
2. 实时处理模式需要RTOS或特殊配置
3. 部分算法可能需要调整参数以适应不同雷达系统
