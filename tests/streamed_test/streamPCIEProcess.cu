
#include <arpa/inet.h>
#include <assert.h>
#include <errno.h>
#include <fcntl.h>
#include <getopt.h>
#include <mqueue.h>
#include <poll.h>
#include <pthread.h>
#include <semaphore.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/types.h>
#include <time.h>
#include <unistd.h>

#include <chrono>
#include <fstream>
#include <iostream>
#include <sstream>
#include <string>
#include <vector>

#include "cdev_sgdma.h"
#include "dma_utils.c"
#include "utils.h"
// #include "FlieWriteandRead.h"
// #include "SignalCUDA.h"
#include "DataLoader.h"
#include "DataPool.h"
#include "DataTypeDef.h"
#include "SimulatedStream.h"
#include "ThreadLogger.h"
#include "UDPConfig.h"

#define DEVICE_NAME_READ0 "/dev/xdma0_c2h_0"
#define DEVICE_NAME_WRITE0 "/dev/xdma0_h2c_0"
#define DEVICE_NAME_READ1 "/dev/xdma0_c2h_1"
#define DEVICE_NAME_WRITE1 "/dev/xdma0_h2c_1"

// 20241216: 模拟数据源文文件
#define PCIE_SIMULATED_DATA_FILE0 "/home/salinoia/Radar/Last/binData/10yuan/10km_v1_channel0.bin"
#define PCIE_SIMULATED_DATA_FILE1 "/home/salinoia/Radar/Last/binData/10yuan/10km_v1_channel1.bin"
#define PCIE_SIMULATED_DATA_REFORMED_FILE0 "/home/salinoia/Radar/Last/binData/10yuan/simualted_10km_v1_channel0.bin"
#define PCIE_SIMULATED_DATA_REFORMED_FILE1 "/home/salinoia/Radar/Last/binData/10yuan/simualted_10km_v1_channel1.bin"

// 写pcie方式模拟数据流(需要fpga程序支持)
// #define WRITE_PCIE_DATA_MODE
// 模拟数据流直接写给解帧线程(不需要fpga也可以运行)
#define SIMULATED_DATA_STREAM_MODE
// 正常工作模式
// #define COMMON_WORK_MODE

const int DATA_POOLl_NUM = 20;  // 内存池大小
const int PARSE_QUEUE_NUM = 10;  // 处理队列大小

// 20241216:
// PCIE单次写缓存大小
const size_t PCIE_WRITE_SIZE = PCIE_READ_DATA_SIZE;  // 1M
const size_t PCIE_SIMULATED_DATA_SIZE = 50 * 1024 * 1024;  // 50M

const size_t PARSE_REQUIERD_DATA_SIZE = 25 * PCIE_WRITE_SIZE;
const int SIMULATED_READ_DEALY = 500;

#if 0
/**
 * 20241029：双向链表
 * 用于替换消息队列，通过预分配+指针传递的方式替换POSIX消息队列，消除memcpy()产生的处理时延
*/
class DoubleLinkedList{
private:
    Modified_DataStruct* head;
    Modified_DataStruct* rear;

public:
    DoubleLinkedList(){
        head = nullptr;
        rear = nullptr;
    }

    bool isEmpty(){
        return head == nullptr && rear == nullptr;
    }

    // 头部增加1个块
    void push(Modified_DataStruct* newBlock){
        if(head == nullptr){
            head = newBlock;
            rear = head;
        } else {
            newBlock -> next = head;
            head -> prev = newBlock;
            head = newBlock;
        }
    }

    // 尾部取出1个块
    Modified_DataStruct* pop(){
        Modified_DataStruct* current = rear;
        if(rear != nullptr){
            Modified_DataStruct* prevBlock = rear -> prev;
            if(prevBlock != nullptr){
                prevBlock -> next = nullptr;
                rear -> prev = nullptr;
                rear = prevBlock;
            } else {
                head = nullptr;
                rear = nullptr;
            }
        }
        return current;
    }

    // void print(){
    //     Modified_DataStruct* current = head;
    //     while(current != nullptr){
    //         std::cout << "id:" << current -> id << " ";
    //         current = current -> next;
    //     }
    //     std::cout << "\n";
    // }

    ~DoubleLinkedList(){
        Modified_DataStruct* current = nullptr;
        while(!isEmpty()){
            current = pop();
            delete[] current;
            current = nullptr;
        }
    }
};
#endif

/**
 * 20240603
 * 模拟读线程参数
 */
typedef struct {
    U08 threadID;

    DoubleLinkedQueue* read_parse_pool;  // 读取-解帧内存池
    DoubleLinkedQueue* read_parse_queue;  // 读取-解帧队列
    char* simulatedFileName;  // 模拟数据文件
    size_t simualtedDataLen;  // 模拟数据读入长度
    int simulatedReadDelayUS;  // 模拟读取时延
    size_t simulatedReadLen;  // 1次模拟读取会从模拟数据中读取多少数据
} SimulatedReadParams;

// 20241216: 通过写pcie的方式模拟数据流
typedef struct {
    U08 threadID;

    char* writeDevice;
    char* writeFileName;
} WriteParams;

/**
 * 读线程参数
 */
typedef struct {
    U08 threadID;

    char* read_device;
    DoubleLinkedQueue* read_parse_pool;  // 读取-解帧内存池
    DoubleLinkedQueue* read_parse_queue;  // 读取-解帧队列
    // char* simulatedFileName;                        // 模拟pcie读取，数据文件
} ReadParams;

/**
 * 解帧线程参数
 */
typedef struct {
    U08 threadID;

    DoubleLinkedQueue* read_parse_pool;  // 读取-解帧内存池
    DoubleLinkedQueue* read_parse_queue;  // 读取-解帧队列

    DoubleLinkedQueue* parse_process_pool;  // 解帧-处理内存池
    DoubleLinkedQueue* parse_mtd_queue;  // 解帧-mtd处理队列

} ParseParams;

/**
 * MTD处理线程参数
 */
typedef struct {
    U08 threadID;

    DoubleLinkedQueue* parse_mtd_queue0;  // 解帧-处理队列0
    DoubleLinkedQueue* parse_mtd_queue1;  // 解帧-处理队列1

    DoubleLinkedQueue* mtd_rd_lh_queue;  // MTD-栅格处理队列，通道0的MTD结果通过该队列传递
   
    DoubleLinkedQueue* mtd_rd_lh_queue_extra;  // MTD-栅格处理附加队列，用于中转通道1的解帧数据

} MTDProcessParams;

/**
 * 栅格处理线程参数
 */
typedef struct {
    U08 threadID;

    DoubleLinkedQueue* parse_process_pool;  // 解帧-处理内存池
    DoubleLinkedQueue* mtd_rd_lh_queue;  // MTD-栅格处理队列，通道0的MTD结果通过该队列传递

    DoubleLinkedQueue* mtd_rd_lh_queue_extra;  // MTD-栅格处理附加队列，用于中转通道1的解帧数据
} RD_LH_Params;

/**
 * 20241216: 写线程，用于模拟输入数据流
 */
void* write_xdma_simulated_data(void* arg) {
    uint64_t i;
    ssize_t rc;
    size_t bytes_done = 0;
    size_t out_offset = 0;
    char* buffer = NULL;
    char* allocated = NULL;
    struct timespec ts_start, ts_end;
    int fpga_fd;
    long total_time = 0;
    float result;
    float avg_time = 0;
    int underflow = 0;

    // 模拟数据流
    // char simulated_data[PCIE_SIMULATED_DATA_SIZE];
    char* simulated_data = NULL;
    simulated_data = (char*) malloc(PCIE_SIMULATED_DATA_SIZE * sizeof(char));
    // 写指针
    char* simulate_write_ptr;
    simulate_write_ptr = simulated_data;

    WriteParams* params = (WriteParams*) arg;
    char* writeDevice = params->writeDevice;
    char* simulatedFileName = params->writeFileName;
    // mqd_t queue = params->pcie_queue;

    // 从.bin文件中读取50M数据作为模拟数据流
    FILE* simulatedFile = fopen(simulatedFileName, "rb");
    if (simulatedFile == NULL) {
        perror("Failed to open file");
        return nullptr;
    }
    size_t bytes_read = fread(simulated_data, 1, PCIE_SIMULATED_DATA_SIZE, simulatedFile);
    if (bytes_read != PCIE_SIMULATED_DATA_SIZE) {
        perror("Failed to read 50MB data from file");
        fclose(simulatedFile);
        return nullptr;
    }
    fclose(simulatedFile);

    // 打开设备
    fpga_fd = open(writeDevice, O_RDWR);
    if (fpga_fd < 0) {
        fprintf(stderr, "unable to open device %s, %d.\n", writeDevice, fpga_fd);
        perror("open device");
        return nullptr;
    }

    // 分配内存(含4K对齐)
    posix_memalign((void**) &allocated, 4096 /*alignment*/, PCIE_READ_DATA_SIZE + 4096);
    if (!allocated) {
        fprintf(stderr, "OOM %lu.\n", PCIE_READ_DATA_SIZE + 4096);
        return nullptr;
    }
    buffer = allocated;

    for (;;) {
        // 判断数据是否有截断
        if (simulate_write_ptr + PCIE_WRITE_SIZE >= simulated_data + PCIE_SIMULATED_DATA_SIZE) {
            long size1 = simulated_data + PCIE_SIMULATED_DATA_SIZE - simulate_write_ptr;
            long size2 = PCIE_WRITE_SIZE - size1;
            memcpy(buffer, simulate_write_ptr, size1);
            memcpy(buffer + size1, simulated_data, size2);
            simulate_write_ptr = simulated_data + size2;
        } else {
            memcpy(buffer, simulate_write_ptr, PCIE_WRITE_SIZE);
            // 写指针后移1M
            simulate_write_ptr += PCIE_WRITE_SIZE;
        }

        rc = write_from_buffer(writeDevice, fpga_fd, buffer, PCIE_WRITE_SIZE, 0x0);
        bytes_done = rc;

        if (bytes_done < PCIE_WRITE_SIZE) {
            fprintf(stderr, "#%lu: underflow %ld/%lu.\n", i, bytes_done, PCIE_WRITE_SIZE);
        }

        usleep(2500);
        // usleep(100);
    }
    free(simulated_data);
    simulated_data = NULL;

    close(fpga_fd);
    free(allocated);
    return nullptr;
}

/**
 * 读线程
 */
void* read_xdma_data(void* args) {
    ssize_t rc = 0;
    size_t bytes_done = 0;
    uint64_t i;
    int fpga_fd;

    ReadParams* readParams = (ReadParams*) args;
    char* read_device = readParams->read_device;
    DoubleLinkedQueue* read_parse_pool = readParams->read_parse_pool;
    DoubleLinkedQueue* read_parse_queue = readParams->read_parse_queue;

    U08 threadID = readParams->threadID;

    pthread_t pt = pthread_self();
    size_t countRead = 0;
    ReadParseDataBlock* current_block = nullptr;

    // 打开设备
    fpga_fd = open(read_device, O_RDWR);
    if (fpga_fd < 0) {
        fprintf(stderr, "unable to open device %s, %d.\n", read_device, fpga_fd);
        perror("open device");
        return nullptr;
    }

    for (;;) {
        // 获取一个数据块
        current_block = (ReadParseDataBlock*) read_parse_pool->pop();

        // 从PCIE读取1M数据
        rc = read_to_buffer(read_device, fpga_fd, ((char*) current_block->data), PCIE_READ_DATA_SIZE, 0x0);
        bytes_done = rc;
        if (bytes_done < PCIE_READ_DATA_SIZE) {
            fprintf(stderr, "#%lu: underflow %ld/%lu.\n", i, bytes_done, PCIE_READ_DATA_SIZE);
        }

        countRead++;

        // 20250604:
        // debug: 更新FPGA程序，核对此处读取到的PCIE数据与模拟机数据是否一致

        // 写入读取-解帧队列
        read_parse_queue->push(current_block);
        // threadLogger("[Read_Thread]: thread[%d] read[%lld]Bytes data [%lld]...\n", threadID, bytes_done, countRead);
    }
    close(fpga_fd);
    return nullptr;
}

/**
 * 模拟数据读取线程
 * 每次读1M数据
 */
void* simulated_read_data_stream(void* args) {
    SimulatedReadParams* simulatedReadParams = (SimulatedReadParams*) args;
    DoubleLinkedQueue* read_parse_pool = simulatedReadParams->read_parse_pool;
    DoubleLinkedQueue* read_parse_queue = simulatedReadParams->read_parse_queue;

    char* simulatedFileName = simulatedReadParams->simulatedFileName;
    size_t simulatedDataLen = simulatedReadParams->simualtedDataLen;
    int simulatedReadDelayUS = simulatedReadParams->simulatedReadDelayUS;
    size_t simulatedReadLen = simulatedReadParams->simulatedReadLen;
    U08 threadId = simulatedReadParams->threadID;

    U08* simulatedData = (U08*) malloc(PCIE_SIMULATED_DATA_SIZE * sizeof(U08));
    size_t loadedDataLen = loadBinarySimulatedData(simulatedFileName, simulatedData, simulatedDataLen);

    SimulatedStream<U08> simulatedStream(simulatedData, loadedDataLen);

    ReadParseDataBlock* currentBlock = nullptr;
    size_t countRead = 0;

    for (;;) {
        currentBlock = (ReadParseDataBlock*) read_parse_pool->pop();

        simulatedStream.readFromStream((U08*) currentBlock->data, simulatedReadLen);
        countRead++;

        read_parse_queue->push(currentBlock);

        usleep(simulatedReadDelayUS);
        // threadLogger("[Simulated_Read_Thread]: thread[%d] loaded[%lld]Bytes data [%lld]...\n", threadId, simulatedReadLen, countRead);
    }

    free(simulatedData);
    return nullptr;
}

/**
 * 解帧线程(不包含回波数据的解析)
 */
void* parse_xdma_data(void* args) {
    ParseParams* parseParams = (ParseParams*) args;

    DoubleLinkedQueue* read_parse_pool = parseParams->read_parse_pool;
    DoubleLinkedQueue* read_parse_queue = parseParams->read_parse_queue;

    DoubleLinkedQueue* parse_process_pool = parseParams->parse_process_pool;
    DoubleLinkedQueue* parse_mtd_queue = parseParams->parse_mtd_queue;

    U08 threadID = parseParams->threadID;

    U08* parseBuffer = (U08*) malloc(PARSE_BUFFER_SIZE_10YUAN);
    U08* parsePtr = parseBuffer;  // 解析指针
    U08* readPtr = parseBuffer;
    size_t remainDataLen = 0;

    U08* blockWritePtr = nullptr;
    U32 singlePRTLen = 0;

    U08* currentPRTStart = nullptr;
    U08* remainDataStart = nullptr;
    size_t currentPRTLen = 0;
    size_t remaiUnparsedDataLen = 0;

    U16 requiredPRTCount = MY_ROWS;
    U16 parsedPRTCount = 0;
    size_t parseCount = 0;

    ReadParseDataBlock* readParseBlock = nullptr;
    ParseProcessBlock* parseProcessBlock = nullptr;

    char printBuffer[MAX_LOG_LENGTH];

    auto start = std::chrono::high_resolution_clock::now();
    auto end = std::chrono::high_resolution_clock::now();
    auto parse_start = std::chrono::high_resolution_clock::now();
    auto parse_end = std::chrono::high_resolution_clock::now();

    for (;;) {
        // threadLogger("[Parse_Thread]: thread[%d][%d][%d] running...\n", threadID, parsedPRTCount, parseCount);

        if (parsedPRTCount == 0) {
            start = std::chrono::high_resolution_clock::now();
        }

        if (remainDataLen < SINGLE_PRT_MAX_LEN) {
            // threadLogger("[Parse_Thread]: thread[%d] required a readParseBlock[%lld]...\n", threadID, remainDataLen);

            if ((readPtr + PCIE_READ_DATA_SIZE) > (parseBuffer + PARSE_BUFFER_SIZE_10YUAN)) {
                // threadLogger("[Parse_Thread]: thread[%d] resized...\n", threadID);
                memcpy(parseBuffer, parsePtr, remainDataLen);
                readPtr = parseBuffer + remainDataLen;
                parsePtr = parseBuffer;
            }

            // 从读取-解帧队列中获取1个读取-解帧数据块
            readParseBlock = (ReadParseDataBlock*) read_parse_queue->pop();
            memcpy(readPtr, readParseBlock->data, PCIE_READ_DATA_SIZE);
            readPtr += PCIE_READ_DATA_SIZE;
            remainDataLen += PCIE_READ_DATA_SIZE;

            read_parse_pool->push(readParseBlock);
            readParseBlock = nullptr;
            // threadLogger("[Parse_Thread]: thread[%d] got a readParseBlock...\n", threadID);
        }

        if (parseProcessBlock == nullptr) {
            // threadLogger("[Parse_Thread]: thread[%d] required a parseProcessBlock...\n", threadID);
            // 从内存池中获取1个解帧-处理数据块
            parseProcessBlock = (ParseProcessBlock*) parse_process_pool->pop();
            parseProcessBlock->echoWaveDataLen = 0;
            blockWritePtr = parseProcessBlock->echoWaveData;
            parse_start = std::chrono::high_resolution_clock::now();
        }

        U08 parseResult = parse_single_prt(parsePtr, remainDataLen, &currentPRTStart, &currentPRTLen, &remainDataStart, &remaiUnparsedDataLen);

        if (FIND_FRAME == parseResult) {
            // 填写PRI信息
            convertPRIInfo(currentPRTStart, &(parseProcessBlock->prtInfo[parsedPRTCount]));
            // 20250604:
            // 计算回波数据长度
            singlePRTLen = parseProcessBlock->prtInfo[parsedPRTCount].singlePRILen * 8 * 4 * 5;
            parseProcessBlock->echoWaveDataLen += singlePRTLen;
            // threadLogger("[Parse_Thread]: thread[%d] parsedPRTCount[%03d] echoWaveDataLen[%d]\n", threadID, parsedPRTCount, parseProcessBlock -> echoWaveDataLen[parsedPRTCount]);

            // 拷贝回波数据至 解帧-处理数据块
            memcpy(blockWritePtr, currentPRTStart + PRT_INFO_LEN, singlePRTLen);
            blockWritePtr += singlePRTLen;

            parsedPRTCount++;

            remainDataLen = remaiUnparsedDataLen;
            parsePtr = remainDataStart;
        } else {
            threadLogger("[Parse_Thread]: thread[%d] unable to parse a prt...\n", threadID);
            parsedPRTCount = 0;
            parsePtr = parseBuffer;
            remainDataLen = 0;
        }

        // 解满需要的PRT数据(500个)，数据块送入解帧-处理队列
        if (parsedPRTCount == requiredPRTCount) {
            parse_end = std::chrono::high_resolution_clock::now();
            parseCount++;

            parse_mtd_queue->push(parseProcessBlock);
            // 20250604: 测试解帧功能，parseProcessBlock放回内存池
            // parse_process_pool -> push(parseProcessBlock);
            parseProcessBlock = nullptr;

            end = std::chrono::high_resolution_clock::now();
            auto duration = std::chrono::duration_cast<std::chrono::microseconds>(end - start);
            auto duration2 = std::chrono::duration_cast<std::chrono::microseconds>(parse_end - parse_start);

            threadLogger("[Parse_Thread]: thread[%d] push parseProcessBlock[%d][%lld] cost[%.3f][%.3f]ms...\n", threadID, parsedPRTCount, parseCount, duration2.count() / 1000.0, duration.count() / 1000.0);

            parsedPRTCount = 0;
        }
    }

    return nullptr;
}



__global__ void generateMTDInputKernel(U08* d_echoWaveData, cuFloatComplex* d_pri_data_sum_flat, int offset_150m, int offset_210m) {
    int i = blockIdx.y;  // PRT行索引
    int j = blockIdx.x * blockDim.x + threadIdx.x;  // 数据点索引
    
    if (i >= MY_ROWS || j >= MY_SIZE) return;

    // 获取当前行的数据指针
    U08* current_row = d_echoWaveData + i * MY_SIZE * 4 * 5;
    
    // 辅助lambda函数，用于提取复数数据
    auto extract_complex = [](U08* data_ptr) -> cuFloatComplex {
        // 提取实部（高16位）
        int16_t temp_re = (data_ptr[0] << 8) | data_ptr[1];
        // 提取虚部（低16位）
        int16_t temp_im = (data_ptr[2] << 8) | data_ptr[3];
        float magnitude = temp_re * temp_re + temp_im * temp_im;
        return (magnitude > 500.0f * 500.0f) ? make_cuFloatComplex(0.0f, 0.0f) : make_cuFloatComplex(temp_re, temp_im);
    };

    // 处理180msum通道（无偏移）
    cuFloatComplex val_180m = extract_complex(current_row + 4 * j);
    
    // 处理150msum通道
    cuFloatComplex val_150m = extract_complex(current_row + offset_150m + 4 * j);
    
    // 处理210msum通道
    cuFloatComplex val_210m = extract_complex(current_row + offset_210m + 4 * j);

    // 写入统一矩阵
    size_t base_idx = i * MY_SIZE + j;
    d_pri_data_sum_flat[base_idx] = val_180m;  // 180m通道
    d_pri_data_sum_flat[MY_ROWS * MY_SIZE + base_idx] = val_150m;  // 150m通道
    d_pri_data_sum_flat[2 * MY_ROWS * MY_SIZE + base_idx] = val_210m;  // 210m通道
}

/**
 * MTD处理线程
 */
void* mtd_process(void* args) {
    MTDProcessParams* mtdProcessParams = (MTDProcessParams*) args;
    DoubleLinkedQueue* parse_mtd_queue0 = mtdProcessParams->parse_mtd_queue0;
    DoubleLinkedQueue* parse_mtd_queue1 = mtdProcessParams->parse_mtd_queue1;
    DoubleLinkedQueue* mtd_rd_lh_queue = mtdProcessParams->mtd_rd_lh_queue;
    DoubleLinkedQueue* mtd_rd_lh_queue_extra = mtdProcessParams->mtd_rd_lh_queue_extra;

    U08 threadID = mtdProcessParams->threadID;

    size_t mtdCount = 0;
    cuFloatComplex* d_pri_data_sum_flat;
    cudaMalloc(&d_pri_data_sum_flat, 3 * MY_ROWS * MY_SIZE * sizeof(cuFloatComplex));

    U08* d_echoWaveData;
    cudaMalloc(&d_echoWaveData, MY_ROWS * PROCESS_SIZE * 5 * 4);

    auto memcpy_start = std::chrono::high_resolution_clock::now();
    auto memcpy_end = std::chrono::high_resolution_clock::now();
    auto convert_start = std::chrono::high_resolution_clock::now();
    auto convert_end = std::chrono::high_resolution_clock::now();
    auto mtd_start = std::chrono::high_resolution_clock::now();
    auto mtd_end = std::chrono::high_resolution_clock::now();
    auto mtd_process_start = std::chrono::high_resolution_clock::now();
    auto mtd_process_end = std::chrono::high_resolution_clock::now();

    for (;;) {
        // threadLogger("[MTD_Thread]: thread[%d] running...\n", threadId);

        mtd_start = std::chrono::high_resolution_clock::now();

        // 从解帧-处理队列中获取2个数据块
        // 解帧-处理队列0中获取1个数据块(PCIE通道0数据的解析结果)
        ParseProcessBlock* parseProcessBlock0 = (ParseProcessBlock*) parse_mtd_queue0->pop();
        // 从解帧-处理队列1获取1个内存块(PCIE通道1数据的解析结果)
        ParseProcessBlock* parseProcessBlock1 = (ParseProcessBlock*) parse_mtd_queue1->pop();

        // 20250604：
        // 在此处对PCIE通道0的协议解析结果echoWaveData进行处理，在GPU内并行构造MTD的输入矩阵
        // 需要测试一下并行构造输入矩阵的时延
        memcpy_start = std::chrono::high_resolution_clock::now();
        cudaMemcpy(d_echoWaveData, parseProcessBlock0->echoWaveData, MY_ROWS * PROCESS_SIZE * 5 * 4, cudaMemcpyHostToDevice);
        memcpy_end = std::chrono::high_resolution_clock::now();

        convert_start = std::chrono::high_resolution_clock::now();
        dim3 blockDim(256);
        dim3 gridDim((MY_SIZE + blockDim.x - 1) / blockDim.x, MY_ROWS);
        generateMTDInputKernel<<<gridDim, blockDim>>>(d_echoWaveData, d_pri_data_sum_flat, parseProcessBlock0->prtInfo[0].singlePRILen * 4, parseProcessBlock0->prtInfo[0].singlePRILen * 4 * 2);
        convert_end = std::chrono::high_resolution_clock::now();

        mtd_process_start = std::chrono::high_resolution_clock::now();
        MTD_CUDA_SIM_2D_C_Style(d_pri_data_sum_flat, parseProcessBlock0->MTDAbsOut, MY_ROWS, 3 * MY_SIZE);
        mtd_process_end = std::chrono::high_resolution_clock::now();

        mtdCount++;
        mtd_process_end = std::chrono::high_resolution_clock::now();
        // 内存块放入mtd_栅格处理队列
        mtd_rd_lh_queue->push(parseProcessBlock0);
        mtd_rd_lh_queue_extra->push(parseProcessBlock1);

        mtd_end = std::chrono::high_resolution_clock::now();
        auto memcpy_duration = std::chrono::duration_cast<std::chrono::microseconds>(memcpy_end - memcpy_start);
        auto convert_duration = std::chrono::duration_cast<std::chrono::microseconds>(convert_end - convert_start);
        auto mtd_duration = std::chrono::duration_cast<std::chrono::microseconds>(mtd_end - mtd_start);
        auto mtd_process_duration = std::chrono::duration_cast<std::chrono::microseconds>(mtd_process_end - mtd_process_start);

        threadLogger(
            "[MTD_Thread]: thread[%d] MTD Processed, mtdCount[%d], memcpy[%.3f]ms convert[%.3f]ms mtd_kernel[%.3f]ms total[%.3f]ms...\n", threadID, mtdCount, memcpy_duration.count() / 1000.0,
            convert_duration.count() / 1000.0, mtd_process_duration.count() / 1000.0, mtd_duration.count() / 1000.0);
    }
    cudaFree(d_echoWaveData);

    cudaFree(d_pri_data_sum_flat);

    return nullptr;
}

/**
 * 栅格处理线程
 * 20250605: 目前栅格处理涉及较多的CPU运算，耗时约9ms(orin)，能否优化其处理流程，将MTD和栅格处理流程放在1个线程内完成，从而减少GPU <--> CPU间的数据拷贝
 */
void* rd_lh_process(void* args) {
    pthread_t pt = pthread_self();
    RD_LH_Params* rd_lh_params = (RD_LH_Params*) args;
    DoubleLinkedQueue* parse_process_pool = rd_lh_params->parse_process_pool;
    DoubleLinkedQueue* mtd_rd_lh_queue = rd_lh_params->mtd_rd_lh_queue;
    DoubleLinkedQueue* mtd_rd_lh_queue_extra = rd_lh_params->mtd_rd_lh_queue_extra;

    U08 threadID = rd_lh_params->threadID;

    size_t rd_lh_count = 0;

    // 20250605
    // 如果栅格处理需要申请资源，需要在此处以预分配的方式进行申请
    // 减少因反复申请/释放内存造成的时延
    // 预分配资源考虑调用 cudaMallocManaged() 分配Unified Memory

    auto rd_lh_start = std::chrono::high_resolution_clock::now();
    auto rd_lh_end = std::chrono::high_resolution_clock::now();
    auto rd_lh_process_start = std::chrono::high_resolution_clock::now();
    auto rd_lh_process_end = std::chrono::high_resolution_clock::now();

    for (;;) {
        rd_lh_start = std::chrono::high_resolution_clock::now();
        // threadLogger("[RD_LH_Thread]: thread[%d] running...\n", threadID);

        // MTD-栅格队列，获取2个数据块
        // parseProcessBlock0 -> 为PCIE通道0数据的MTD处理结果
        ParseProcessBlock* parseProcessBlock0 = (ParseProcessBlock*) mtd_rd_lh_queue->pop();
        // parseProcessBlock1用于传递PCIE通道1的数据
        ParseProcessBlock* parseProcessBlock1 = (ParseProcessBlock*) mtd_rd_lh_queue_extra->pop();

        rd_lh_process_start = std::chrono::high_resolution_clock::now();
        // 20250604:
        // 在这个位置添加栅格处理逻辑，需要修改RealTime_RD_LH()，适配ParseProcessBlock
        // 需要测试栅格处理的时延
        Eigen::VectorXf RD_LH_out = RealTime_RD_LH(parseProcessBlock0, parseProcessBlock1);
        rd_lh_process_end = std::chrono::high_resolution_clock::now();

        // 延时9ms用于模拟栅格处理时长，运行栅格处理时取消该延时
        // usleep(9 * 1000);

        rd_lh_count++;

        // 数据块返回内存池
        parse_process_pool->push(parseProcessBlock0);
        parse_process_pool->push(parseProcessBlock1);
        rd_lh_end = std::chrono::high_resolution_clock::now();

        auto duration = std::chrono::duration_cast<std::chrono::microseconds>(rd_lh_end - rd_lh_start);
        auto process_duration = std::chrono::duration_cast<std::chrono::microseconds>(rd_lh_process_end - rd_lh_process_start);

        threadLogger("[RD_LH_Thread]: thread[%d] RD_LH Processed, rd_lh_count[%d], cost[%.3f][%.3f]ms...\n", threadID, rd_lh_count, process_duration.count() / 1000.0, duration.count() / 1000.0);
    }
}

/**
 * 20250605:
 * 上位机信息上报线程
 * 参照202412的代码，重新编写上位机数据上报的业务逻辑
 */
void* resend_udp_data(void* args) {
    for (;;) {}

    return nullptr;
}

void producing() {
    int i = 0;

    // 创建内存池及处理队列
    // DoubleLinkedQueue read_parse_pool;
    DoubleLinkedQueue read_parse_pool(READ_PARSE_POOL_SIZE);
    for (i = 0; i < READ_PARSE_POOL_SIZE; i++) {
        read_parse_pool.push(new ReadParseDataBlock(i));
    }

    DoubleLinkedQueue read_parse_queue0(READ_PARSE_QUEUE_SIZE);
    DoubleLinkedQueue read_parse_queue1(READ_PARSE_QUEUE_SIZE);

    // DoubleLinkedQueue parse_mtd_pool;
    DoubleLinkedQueue parse_process_pool(PARSE_MTD_RDLH_POOL_SIZE);
    for (i = 0; i < PARSE_MTD_RDLH_POOL_SIZE; i++) {
        parse_process_pool.push(new ParseProcessBlock(i));
    }

    DoubleLinkedQueue parse_mtd_queue0(PARSE_MTD_QUEUE_SIZE);
    DoubleLinkedQueue parse_mtd_queue1(PARSE_MTD_QUEUE_SIZE);
    DoubleLinkedQueue mtd_rd_lh_queue(MTD_RDLH_QUEUE_SIZE);
    DoubleLinkedQueue mtd_rd_lh_queue_extra(MTD_RDLH_QUEUE_SIZE);

    ReadParams readParams0, readParams1;
    ParseParams parseParams0, parseParams1;
    MTDProcessParams mtdProcessParams;
    RD_LH_Params rh_lh_params;

    SimulatedReadParams simulatedReadParams0;
    SimulatedReadParams simulatedReadParams1;

// 初始化线程参数
#ifdef COMMON_WORK_MODE
    // 读取线程0
    readParams0.threadID = 0;
    readParams0.read_device = DEVICE_NAME_READ0;
    readParams0.read_parse_pool = &read_parse_pool;
    readParams0.read_parse_queue = &read_parse_queue0;
    // readParams0.simulatedFileName = PCIE_SIMULATED_DATA_FILE0;

    // 读取线程1
    readParams0.threadID = 1;
    readParams1.read_device = DEVICE_NAME_READ1;
    readParams1.read_parse_pool = &read_parse_pool;
    readParams1.read_parse_queue = &read_parse_queue1;
    // readParams1.simulatedFileName = PCIE_SIMULATED_DATA_FILE1;
#endif

#ifdef SIMULATED_DATA_STREAM_MODE
    // 模拟读取线程0
    simulatedReadParams0.threadID = 0;
    simulatedReadParams0.read_parse_pool = &read_parse_pool;
    simulatedReadParams0.read_parse_queue = &read_parse_queue0;
    // simulatedReadParams0.simulatedFileName = PCIE_SIMULATED_DATA_FILE0;
    simulatedReadParams0.simulatedFileName = PCIE_SIMULATED_DATA_REFORMED_FILE0;
    simulatedReadParams0.simualtedDataLen = PCIE_SIMULATED_DATA_SIZE;
    simulatedReadParams0.simulatedReadDelayUS = SIMULATED_READ_DEALY;
    simulatedReadParams0.simulatedReadLen = PCIE_READ_DATA_SIZE;
    // simulatedReadParams0.simulatedReadLen = PARSE_REQUIERD_DATA_SIZE;

    // 模拟读取线程1
    simulatedReadParams1.threadID = 1;
    simulatedReadParams1.read_parse_pool = &read_parse_pool;
    simulatedReadParams1.read_parse_queue = &read_parse_queue1;
    simulatedReadParams1.simulatedFileName = PCIE_SIMULATED_DATA_REFORMED_FILE1;
    simulatedReadParams1.simualtedDataLen = PCIE_SIMULATED_DATA_SIZE;
    simulatedReadParams1.simulatedReadDelayUS = SIMULATED_READ_DEALY;
    simulatedReadParams1.simulatedReadLen = PCIE_READ_DATA_SIZE;
    // simulatedReadParams1.simulatedReadLen = PARSE_REQUIERD_DATA_SIZE;
#endif

    // 解帧线程0
    parseParams0.threadID = 2;
    parseParams0.read_parse_pool = &read_parse_pool;
    parseParams0.read_parse_queue = &read_parse_queue0;
    parseParams0.parse_process_pool = &parse_process_pool;
    parseParams0.parse_mtd_queue = &parse_mtd_queue0;

    // 解帧线程1
    parseParams1.threadID = 3;
    parseParams1.read_parse_pool = &read_parse_pool;
    parseParams1.read_parse_queue = &read_parse_queue1;
    parseParams1.parse_process_pool = &parse_process_pool;
    parseParams1.parse_mtd_queue = &parse_mtd_queue1;

    // MTD处理线程
    mtdProcessParams.threadID = 4;
    // mtdProcessParams.parse_mtd_pool = &parse_mtd_pool;
    mtdProcessParams.parse_mtd_queue0 = &parse_mtd_queue0;
    mtdProcessParams.parse_mtd_queue1 = &parse_mtd_queue1;
    mtdProcessParams.mtd_rd_lh_queue = &mtd_rd_lh_queue;
    mtdProcessParams.mtd_rd_lh_queue_extra = &mtd_rd_lh_queue_extra;

    // 栅格处理线程
    rh_lh_params.threadID = 5;
    rh_lh_params.parse_process_pool = &parse_process_pool;
    rh_lh_params.mtd_rd_lh_queue = &mtd_rd_lh_queue;
    rh_lh_params.mtd_rd_lh_queue_extra = &mtd_rd_lh_queue_extra;



#ifdef COMMON_WORK_MODE
    pthread_t readThread0, readThread1;
#endif
#ifdef SIMULATED_DATA_STREAM_MODE
    pthread_t simulatedReadThread0, simulatedReadThread1;
#endif
    pthread_t parseThread0, parseThread1;
    pthread_t mtdProcessThread;
    pthread_t rd_lh_processThread;

    // 打印线程
    pthread_t loggerThread;
    init_log_queue();
    pthread_create(&loggerThread, NULL, logger_thread2, NULL);

#ifdef COMMON_WORK_MODE
    // 创建读取线程
    pthread_create(&readThread0, nullptr, read_xdma_data, &readParams0);
    pthread_create(&readThread1, nullptr, read_xdma_data, &readParams1);
#endif

#ifdef SIMULATED_DATA_STREAM_MODE
    // 模拟读取线程
    pthread_create(&simulatedReadThread0, nullptr, simulated_read_data_stream, &simulatedReadParams0);
    pthread_create(&simulatedReadThread1, nullptr, simulated_read_data_stream, &simulatedReadParams1);
#endif

    // 创建解帧线程
    pthread_create(&parseThread0, nullptr, parse_xdma_data, &parseParams0);
    pthread_create(&parseThread1, nullptr, parse_xdma_data, &parseParams1);

    // 创建MTD线程
    pthread_create(&mtdProcessThread, nullptr, mtd_process, &mtdProcessParams);
    // 创建栅格线程
    pthread_create(&rd_lh_processThread, nullptr, rd_lh_process, &rh_lh_params);

    pthread_join(loggerThread, nullptr);

#ifdef COMMON_WORK_MODE
    // 启动读取线程
    pthread_join(readThread0, nullptr);
    pthread_join(readThread1, nullptr);
#endif

#ifdef SIMULATED_DATA_STREAM_MODE
    pthread_join(simulatedReadThread0, nullptr);
    pthread_join(simulatedReadThread1, nullptr);
#endif

    // 启动解帧线程
    pthread_join(parseThread0, nullptr);
    pthread_join(parseThread1, nullptr);

    // 启动MTD处理线程
    pthread_join(mtdProcessThread, nullptr);
    // 启动栅格处理线程
    pthread_join(rd_lh_processThread, nullptr);
}

int main() {
    producing();

    return 0;
}
