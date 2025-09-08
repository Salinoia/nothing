#ifndef PREPARE_DATA_H
#define PREPARE_DATA_H
#include <iostream>
#include "cuComplex.h"
#include "DataTypeDef.h"

// 定义帧头帧尾（32位）
const unsigned int FRAME_HEADER = 0xF1BA5A78;                               // 帧头
const unsigned int FRAME_FOOTER = 0xF1BA69F8;                               // 帧尾
// const unsigned int FRAME_HEADER = 0x785ABAF1;                               // 帧头
// const unsigned int FRAME_FOOTER = 0xF869BAF1;                               // 帧尾

const int RADAR_MODE_COUNT = 3;                                             // 雷达工作模式数(3)

const int TARGET_POINT_COUNT = 2048;                                        // 目标点数量: 2048
const int MAX_TARGET = 60;                                                  // 搜索最大目标数量

const int BEAM_COUNT = 5;                                                   // 雷达波束数量: 5
const U08 BEAM_NUM[BEAM_COUNT] = {0x10, 0x11, 0x12, 0x13, 0x14};            // 雷达波束编号: 0x10-0x14


// 各工作模式下数据包的数量: 模式0-128、模式1-128、模式2-256
const int PACKET_NUM[RADAR_MODE_COUNT] = {128, 128, 256};

const size_t Azimuth_OFFSET = 4;                                            // 方位角度，偏移值(byte)
const size_t BEAMNUM_OFFSET = Azimuth_OFFSET + 2;                           // 波束号，偏移值(byte)
const size_t SUFRACENUM_WORKMODE_OFFSET = BEAMNUM_OFFSET + 1;               // 面阵编号和模式，偏移值(byte)
const size_t FRAME_IMPLUSE_OFFSET = SUFRACENUM_WORKMODE_OFFSET + 1;         // 脉冲包计数，偏移值(byte)
const size_t FRAME_PACKET_OFFSET = FRAME_IMPLUSE_OFFSET + 2;                // 数据包计数，偏移值(byte)
const size_t FRAME_DATA_OFFSET = FRAME_PACKET_OFFSET + 2 + 4;               // 数据包开始位置，偏移值(byte)
const size_t SINGLE_FRAME_LENGTH = FRAME_DATA_OFFSET + 4 * 2 * 2048 + 4;    // 一帧数据的长度(byte)

// 各工作模式下，单次解帧的数据包总长度：模式0-128包长度、模式1-128包长度、模式2-256包长度
const size_t SINGLE_PARSE_LENGTH[RADAR_MODE_COUNT] = {
    SINGLE_FRAME_LENGTH * BEAM_COUNT * PACKET_NUM[0],                       // 模式0下，单次解帧的数据总长度(5 * 128包数据的长度)
    SINGLE_FRAME_LENGTH * BEAM_COUNT * PACKET_NUM[1],                       // 模式1下，单次解帧的数据总长度(5 * 128包数据的长度)
    SINGLE_FRAME_LENGTH * BEAM_COUNT * PACKET_NUM[2]                        // 模式2下，单次解帧的数据总长度(5 * 256包数据的长度)
};              

// const size_t SINGLE_PCIE_READ_LENGTH = 1 * 1024 * 1024;                          // PCIE单次读取长度(1M)
// const size_t SINGLE_PCIE_READ_LENGTH = 64 * 1024;                                               // PCIE单次读取长度(64K)
const size_t SINGLE_PCIE_READ_LENGTH = 12 * 1024 * 1024;                          // PCIE单次读取长度(12M)
const size_t SINGLE_PCIE_WRITE_LENGTH = SINGLE_PCIE_READ_LENGTH;                                // PCIE单次写入长度(64K)

// 各工作模式下，单次解帧需要读取PCIE的次数：模式0-11次、模式1-11次、模式2-21次
// const U08 SINGLE_READ_COUNT[RADAR_MODE_COUNT] = {11, 11, 21};
// const U08 SINGLE_READ_COUNT[RADAR_MODE_COUNT] = {11, 11, 21};

// 各工作模式下，单次解帧需要读取PCIE的数据大小：模式0-16M、模式1-16M、模式2-32M
const size_t SINGLE_PARSE_SIZE[RADAR_MODE_COUNT] = {
    12 * 1024 * 1024,                                     // 模式0下，单次解帧需要读取PCIE的数据大小(12M)
    12 * 1024 * 1024,                                     // 模式1下，单次解帧需要读取PCIE的数据大小(12M)
    24 * 1024 * 1024                                      // 模式2下，单次解帧需要读取PCIE的数据大小(24M)
};            

// const size_t SIMULATED_DATA_MAX_LEN = 4 * SINGLE_PARSE_SIZE[2];             // bin文件模拟数据最大长度(20M)
const size_t SIMULATED_DATA_MAX_LEN = 1 * 1024 * 1024 * 1024;               // bin文件模拟数据最大长度(1G)
const size_t READ_BLOCK_SIZE = 32 * 1024 * 1024;                            // 读取-解帧队列数据块的数据区大小(40M)
// const size_t READ_BLOCK_SIZE = 5 * 1024 * 1024;                             // 读取-解帧队列数据块的数据区大小(5M)
const size_t PARSE_BUFFER_SIZE = 4 * READ_BLOCK_SIZE;                       // 解帧缓存区大小(64M)
const size_t FRAME_DATA_SIZE = TARGET_POINT_COUNT * 2 * 4;                    // 数据包大小:点数 * 2(近+远) * 4 bytes

// 各工作模式下，解帧输出矩阵大小
const size_t FRAME_PARSE_OUTPUT_SIZE[RADAR_MODE_COUNT] = {
    BEAM_COUNT * FRAME_DATA_SIZE * PACKET_NUM[0],                                        // 模式0下，解帧输出矩阵大小
    BEAM_COUNT * FRAME_DATA_SIZE * PACKET_NUM[1],                                        // 模式1下，解帧输出矩阵大小
    BEAM_COUNT * FRAME_DATA_SIZE * PACKET_NUM[2]                                         // 模式2下，解帧输出矩阵大小
};   
// const size_t PARSE_OUTPUT_BLOCK_SIZE = FRAME_PARSE_OUTPUT_SIZE[2];  // 解帧-处理数据块的数据区大小
const size_t PARSE_OUTPUT_BLOCK_SIZE = FRAME_DATA_SIZE * 256;               // 解帧-处理数据块的数据区大小

// const U16 IMPLUSE_PACKET_NUM_RANGE = PACKET_NUM[2];
// const U32 DATA_PACKET_NUM_RANGE = 0xFFFF + 1;

// 解帧结果
const U08 FIND_NO_FRAME = 0;                                        // 没找到完整的1帧
const U08 FIND_FRAME = 1;                                           // 找到完整的1帧
// const U08 FIND_ONLY_HEADER = 2;                                     // 只找到帧头


#define SIMULATED_DATA_FILE_128 "/home/nvidia/workspace/cuda/pcie_streamed/tests/prepare_data_test/fiber_tx_data.bin"
#define SIMULATED_DATA_FILE_256 "/home/nvidia/workspace/cuda/pcie_streamed/tests/prepare_data_test/data_256_frame.bin"
#define SIMULATED_DATA_MODE0_128 "/home/nvidia/workspace/cuda/pcie_streamed/tests/generate_simulated_data/simulated_data_mode0_128.bin"
#define SIMULATED_DATA_MODE1_128 "/home/nvidia/workspace/cuda/pcie_streamed/tests/generate_simulated_data/simulated_data_mode1_128.bin"
#define SIMULATED_DATA_MODE2_256 "/home/nvidia/workspace/cuda/pcie_streamed/tests/generate_simulated_data/simulated_data_mode2_256.bin"
#define SIMULATED_DATA_STREAM_128   "/home/nvidia/workspace/cuda/pcie_streamed/binData/D20250509_T081822_812_000.dat"
#define SIMULATED_DATA_STREAM_128_512M   "/home/nvidia/workspace/cuda/pcie_streamed/binData/simulatedData_128.bin"
#define SIMUALTED_DATA_128       "/home/nvidia/workspace/cuda/pcie_streamed/binData/simulated_128.bin"


// 中安锐达光纤数据协议，寻找帧头
// 帧头0xF1BA5A78，帧尾0xF1BA69F8
U08 find_frame(U08 *data, size_t data_len, U08 **frame_start, U08 **remainData, size_t *remainLen);
void transInt16ToFloatComplex(U08* input, cuFloatComplex* output1, cuFloatComplex* output2, int numBytes);

// /**
//  * 从.bin文件中加载模拟数据流
//  * fileName: .bin文件路径
//  * buffer: 目标缓冲区
//  * loadSize: 读取大小
//  * 
//  * return: 实际读取到的数据长度
//  */
// size_t loadBinarySimulatedData(char* fileName, U08* buffer, size_t loadSize);

void frame_parse(size_t currentModePackets ,U08* d_input_data,U08* output, cuFloatComplex* output1,  cuFloatComplex* output2);

void rearrangeMatrix(cuFloatComplex* d_temp_transposed,cuFloatComplex* temp, int rows, int cols) ;
void rearrangeDualMatrices(cuFloatComplex* d_temp_transposed1, cuFloatComplex* d_temp_transposed2,cuFloatComplex* temp1, cuFloatComplex* temp2, int rows, int cols) ;
#endif