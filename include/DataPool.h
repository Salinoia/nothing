#ifndef DATAPOOL_H
#define DATAPOOL_H

/**
 * @file DataPool.h
 * @brief 内存池数据结构定义
 * @date 2025-02-19
 */

#include <cuda_fp16.h>
#include <pthread.h>
#include <semaphore.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <unistd.h>

#include <chrono>
#include <cstring>
#include <iostream>

#include "utils.h"
#include "prepareData.h"
#include "DataTypeDef.h"
#include "xdma_api_linux.h"

#include "FrameParser_10yuan.h"


/**
 * 常量定义
 */
// pcie读取
const long PCIE_READ_DATA_SIZE = 1 * 1024 * 1024;   // 从PCIE单次读取的数据量 1M
// 解帧
const int REQUIRED_PCIE_BLOCK_NUM = 1;        // 完成1次解帧操作需要的PCIE读取次数
const long READ_PARSE_BLOCK_SIZE = REQUIRED_PCIE_BLOCK_NUM * PCIE_READ_DATA_SIZE;  // 读取-解帧队列数据块大小 25M
// 内存池
const int READ_PARSE_POOL_SIZE = 20;        // 读取-解帧内存池大小
// const int READ_PARSE_QUEUE_SIZE = READ_PARSE_POOL_SIZE / 2 - 2;       // 读取-解帧队列大小，打了一个补丁，临时解决读取过快时会跑崩的问题
const int READ_PARSE_QUEUE_SIZE = READ_PARSE_POOL_SIZE / 2;       // 读取-解帧队列大小

// const int PARSE_PROCESS_POOL_SIZE = 20;     // 解帧-处理内存池大小
// const int PARSE_PROCESS_QUEUE_SIZE = PARSE_PROCESS_POOL_SIZE / 2 - 2;    // 解帧-处理队列大小
const int PARSE_MTD_QUEUE_SIZE = 10;    // 解帧-处理队列大小
const int MTD_RDLH_QUEUE_SIZE = 10;
const int PARSE_MTD_RDLH_POOL_SIZE = 2 * PARSE_MTD_QUEUE_SIZE + 2 * MTD_RDLH_QUEUE_SIZE;     // 解帧-处理内存池大小

const size_t PARSE_BUFFER_SIZE_10YUAN = 2 * PCIE_READ_DATA_SIZE;                   // 解帧缓冲区大小


/**
 * @class AbstractDataBlock
 * @brief 抽象数据块基类，支持双向链表存储
 */
class AbstractDataBlock {
public:
    int id;  // 数据块唯一标识符
    AbstractDataBlock* prev = nullptr;  // 前驱指针
    AbstractDataBlock* next = nullptr;  // 后继指针

    /**
     * @brief 构造函数
     * @param id 数据块ID
     */
    AbstractDataBlock(int id);  // 保持原有声明方式

    virtual void print() const = 0;  // 纯虚函数，打印数据块内容
    virtual ~AbstractDataBlock() = default;
};

/**
 * @class ReadParseDataBlock
 * @brief 读取-解帧数据块
 * @details
 * - 读取线程: 将PCIE原始数据读取到data[]中，并将数据块加入读取队列
 * - 解帧线程: 从读取队列中取出后进行解帧操作
 */
class ReadParseDataBlock : public AbstractDataBlock {
public:
    U08 data[READ_PARSE_BLOCK_SIZE];  // 存储原始数据

    ReadParseDataBlock(int id);  // 保持原有声明方式

    void print() const;  // 打印数据块基本信息

    ~ReadParseDataBlock() = default;
};


/**
 * @class ParseProcessBlock
 * @brief 解帧-处理数据块
 * @details
 * - 解帧线程: 填写数据内容，放入解帧队列
 * - 处理线程: 从解帧队列中取出数据块进行处理
 */
class ParseProcessBlock : public AbstractDataBlock {
public:
    // Modified_DataStruct data;  // 存储处理后的结构化数据

    PRTInfo prtInfo[MY_ROWS];
    // U32 echoWaveDataLen[MY_ROWS];                       // 回波数据长度
    // U08 echoWaveData[MY_ROWS][SINGLE_PRT_MAX_LEN];      // 回波数据
    U32 echoWaveDataLen;                                    // 回波数据长度
    U08 echoWaveData[MY_ROWS * PROCESS_SIZE * 5 * 4];      // 回波数据，5个通道，每份数据4byte
    float MTDAbsOut[MY_ROWS * PROCESS_SIZE * 3];        // MTD处理结果


    ParseProcessBlock(int id);  // 保持原有声明方式
    ~ParseProcessBlock() = default;

    void print() const;  // 打印数据块基本信息
};


#if 0
/**
 * 解帧-MTD数据块
 */
class ParseMTDBlock : public AbstractDataBlock {
public:
    PRTInfo prtInfo[MY_ROWS];
    U32 echoWaveDataLen[MY_ROWS];                       // 回波数据长度
    U08 echoWaveData[MY_ROWS][SINGLE_PRT_MAX_LEN];      // 回波数据

    ParseMTDBlock(int id);
    ~ParseMTDBlock() = default;

    void print() const;
};


/**
 * MTD-栅格数据块
 */
class MTD_RD_LH_Block : public AbstractDataBlock {
    PRTInfo prtInfo[MY_ROWS];
    float MTDAbsOut[MY_ROWS * PROCESS_SIZE * 3];

    ParseMTDBlock(int id);
    ~ParseMTDBlock() = default;

    void print() const;
}
#endif


/**
 * @class DoubleLinkedQueue
 * @brief 双向链表队列，用于存储AbstractDataBlock
 */
class DoubleLinkedQueue {
private:
    AbstractDataBlock* head = nullptr;
    AbstractDataBlock* rear = nullptr;
    pthread_mutex_t queue_mutex;
    sem_t sem_empty;
    sem_t sem_full;
    int size;
    int count = 0;

public:
    DoubleLinkedQueue(int size);

    bool isEmpty() const;  // 检查队列是否为空

    int getCount();

    // 头部增加1个块
    void push(AbstractDataBlock* newBlock);

    // 尾部取出1个块
    AbstractDataBlock* pop();

    // 打印链表
    void print() const;

    void printAll(char* pre);  // 打印队列全部内容

    ~DoubleLinkedQueue();  // 析构函数，释放队列中所有数据块
};

// 20250424:
/**
 * 中安锐达项目：读取-解帧数据块
 */
class RSVDReadParseBlock : public AbstractDataBlock {
public:
    U08 data[READ_BLOCK_SIZE];  // 存储待解帧数据，按mode2需要的大小分配内存(5M)
    size_t dataLen = 0;

    RSVDReadParseBlock(int id);
    ~RSVDReadParseBlock() = default;

    void print() const;  // 打印数据块基本信息
};


/**
 * 中安锐达项目：解帧-处理数据块
 */
class RSVDParseProcessBlock : public AbstractDataBlock {
public:
    U08 data[BEAM_COUNT][PARSE_OUTPUT_BLOCK_SIZE];        // 存储解帧结果数据，按mode2需要的大小分配内存(约4M)
    size_t parseOutputSize;                   // 解帧输出结果的大小
    size_t parseOutputPacks;                  // 解帧输出对应的数据包数
    U08 parseOutputMode;                      // 解帧输出对应的工作模式
    // U08 parseOutputBeamNum;                   // 解帧输出对应的波束号
    U08 aerialAzimuthAngle[2];                // 天线方位角度

    RSVDParseProcessBlock(int id);
    ~RSVDParseProcessBlock() = default;

    void print() const;  // 打印数据块基本信息
};


/**
 * 中安锐达项目：处理-打包数据块
 */
class  RSVDProcessPackBlock : public AbstractDataBlock {
public:
    // 一次将五个波束目标全部接收，每个波束有远近数据
    // 处理输出结果，对应TargetInfo的内容
    // U08 processOutput;
    U08 aerialAzimuthAngle[BEAM_COUNT * 2][2];                      // 天线方位角度
    // 工作模式
    // 0：模式0近距离波形1
    // 1：模式0远距离波形2
    // 2：模式1近距离波形1
    // 3：模式1远距离波形2
    // 4：模式2近距离波形1
    // 5：模式2远距离波形2
    U08 processOutputMode[BEAM_COUNT * 2];                          // 处理输出对应的工作模式
    U08 processOutputTargetCount[BEAM_COUNT * 2];                   // 处理输出的目标数

    U16     targetDistanceInfo[BEAM_COUNT * 2][MAX_TARGET];         // 距离信息
    float   targetSpeedInfo[BEAM_COUNT * 2][MAX_TARGET];            // 速度信息
    float   targetOrientCentroidAngle[BEAM_COUNT * 2][MAX_TARGET];  // 质心角信息
    float   targetSNR[BEAM_COUNT * 2][MAX_TARGET];                  // SNR : dB
    float   targetEnergyExp[BEAM_COUNT * 2][MAX_TARGET];            // 能量指数:但是并没有对2取对数
    float   targetSumChannelDataI[BEAM_COUNT * 2][MAX_TARGET];      // I
    float   targetSumChannelDataQ[BEAM_COUNT * 2][MAX_TARGET];      // Q
    float   targetPitchChannel1DataI[BEAM_COUNT * 2][MAX_TARGET];   // 1I
    float   targetPitchChannel1DataQ[BEAM_COUNT * 2][MAX_TARGET];   // 1Q
    float   targetPitchChannel2DataI[BEAM_COUNT * 2][MAX_TARGET];   // 2I
    float   targetPitchChannel2DataQ[BEAM_COUNT * 2][MAX_TARGET];   // 2Q

    RSVDProcessPackBlock(int id);
    ~RSVDProcessPackBlock() = default;

    void print() const;

};

#endif