#include <cublas_v2.h>
#include <cusolverDn.h>


#include <assert.h>
#include <fcntl.h>
#include <getopt.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <errno.h>
#include <time.h>

#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/types.h>
#include <sys/ioctl.h>

#include <pthread.h>
#include <mqueue.h>

#include <sstream>
#include <vector>

#include <arpa/inet.h>
#include <sys/socket.h>

#include <stdio.h>
#include <sys/ioctl.h>
#include <fcntl.h>
#include <unistd.h>
#include <iostream>
#include <fstream>
#include <string>
#include <cmath>

#include <csignal>
#include <atomic>

#include <chrono>
#include <poll.h>

#include "cdev_sgdma.h"
#include "dma_utils.c"
#include "xdma_api_linux.h"

#include "utils.h"
#include "DataPool.h"
#include "ThreadLogger.h"
#include "test.h"
#include "prepareData.h"
#include "StatusController.h"

#include "SimulatedStream.h"
#include "UDPConfig.h"
#include "resendPacket.h"
#include "DataLoader.h"

#include "ThreadPool.h"

#define DEVICE_NAME_READ0           "/dev/xdma0_c2h_0"
#define DEVICE_NAME_WRITE0          "/dev/xdma0_h2c_0"
#define DEVICE_NAME_READ1           "/dev/xdma0_c2h_1"
#define DEVICE_NAME_WRITE1          "/dev/xdma0_h2c_1"

#define READ_DATA_LOG_FILE_PREFIX   "/home/nvidia/workspace/cuda/pcie_streamed/tests/rsvd_streamed/readDataLog"

// 写pcie方式模拟数据流(需要fpga程序支持)
// #define WRITE_PCIE_DATA_MODE
// 模拟数据流直接写给解帧线程(不需要fpga也可以运行)
 #define SIMULATED_DATA_STREAM_MODE
// 正常工作模式
// #define COMMON_WORK_MODE

// 是否开启数据包计数校验 正式用打开！！！！！！！！！！
#define DATAPACKET_CHECK_SW 0

const int RSVD_READ_PARSE_QUEUE_SIZE = 10;
const int RSVD_READ_PARSE_POOL_SIZE = RSVD_READ_PARSE_QUEUE_SIZE;
const int RSVD_PARSE_PROCESS_QUEUE_SIZE = 10;
const int RSVD_PARSE_PROCESS_POOL_SIZE = RSVD_PARSE_PROCESS_QUEUE_SIZE;
const int RSVD_PROCESS_PACK_QUEUE_SIZE = 10;
const int RSVD_PROCESS_PACK_POOL_SIZE = RSVD_PROCESS_PACK_QUEUE_SIZE;

/**
 * 模拟数据源线程参数
 */
typedef struct{
    char* write_device_name;
    char* simulatedFileName;
    size_t simulatedDataLen;
    U16 writeDelayUS;
    std::atomic<bool>* terminate;
}RSVDSimulatedDataSourceParams;


/**
 * 模拟读取线程参数
 */
typedef struct{
    DoubleLinkedQueue* read_parse_pool;
    DoubleLinkedQueue* read_parse_queue;
    CommonStatusContrller* statusController;
    char* simulatedFileName;
    size_t simulatedDataLen;
    U16 simulatedReadDelayUS;
    std::atomic<bool>* terminate;
}RSVDSimulatedReadParams;


/**
 * 读取线程参数
 */
typedef struct{
    DoubleLinkedQueue* read_parse_pool;
    DoubleLinkedQueue* read_parse_queue;
    char* read_device_name;
    CommonStatusContrller* statusController;
    std::atomic<bool>* terminate;
}RSVDReadParams;


/**
 * 解帧线程参数
 */
typedef struct{
    DoubleLinkedQueue* read_parse_pool;
    DoubleLinkedQueue* read_parse_queue;
    DoubleLinkedQueue* parse_process_pool;
    DoubleLinkedQueue* parse_process_queue;
    CommonStatusContrller* statusController;
    std::atomic<bool>* terminate;
}RSVDParseParams;


/**
 * 处理线程参数
 */
typedef struct{
    DoubleLinkedQueue* parse_process_pool;
    DoubleLinkedQueue* parse_process_queue;
    DoubleLinkedQueue* process_pack_pool;
    DoubleLinkedQueue* process_pack_queue;
    CommonStatusContrller* statusController;
    // U08 threadId;
    std::atomic<bool>* terminate;
}RSVDPocessParams;


/**
 * 打包线程参数
 */
typedef struct{
    DoubleLinkedQueue* process_pack_pool;
    DoubleLinkedQueue* process_pack_queue;
    CommonStatusContrller* statusController;
    UDPConfig* udpConfig;
    std::atomic<bool>* terminate;
}RSVDPackParams;


std::atomic<bool> terminate(false); // 创建一个 terminate 标志
// 信号处理函数
void signalHandler(int signum) {
    printf("[Signal Handler]: Received SIGINT (%d). Initiating shutdown...\n", signum);
#ifdef COMMON_WORK_MODE
    Dev_linux_dma_stop(0, 0);
#endif
    terminate.store(true); // 直接设置 terminate 标志
}

/**
 * 中安锐达项目：模拟数据源线程
 * 通过向pcie写数据的方式，模拟数据源
 */
void* simulated_data_source(void* args){

    RSVDSimulatedDataSourceParams* dataSourceParams = (RSVDSimulatedDataSourceParams*)args;
    char* writeDevice = dataSourceParams -> write_device_name;
    char* simulatedFileName = dataSourceParams -> simulatedFileName;
    size_t simulatedDataLen = dataSourceParams -> simulatedDataLen;
    U16 writeDelayUS = dataSourceParams -> writeDelayUS;
    std::atomic<bool>* terminate = dataSourceParams -> terminate;


    U08* allocated = nullptr;
    U08* writeBuffer = nullptr;
    int fpga_fd;
    size_t bytes_done;
    size_t writeCounts = 0;

    // 分配内存(4K对齐)
    posix_memalign((void **)&allocated, 4096 /*alignment*/, 4096 + SINGLE_PCIE_WRITE_LENGTH);
    if (!allocated) {
        fprintf(stderr, "OOM %lu.\n", 4096 + SINGLE_PCIE_WRITE_LENGTH);
        return nullptr;
    }
    writeBuffer = allocated;

    // 加载模拟数据
    U08* simulatedData;
    simulatedData = (U08*)malloc(SIMULATED_DATA_MAX_LEN * sizeof(U08));
    size_t loadedDataLen = loadBinarySimulatedData(simulatedFileName, simulatedData, simulatedDataLen);
    if(loadedDataLen != simulatedDataLen){
        threadLogger("[Simulated_Write_Thread]: failed to load [%ld]bytes simulated data\n", simulatedDataLen);
    } else {
        threadLogger("[Simulated_Write_Thread]: load [%ld]bytes simulated data\n", loadedDataLen);
    }

    // 创建模拟二进制流
    SimulatedStream<U08> simulatedStream(simulatedData, simulatedDataLen);

    // 开启fpga设备
    fpga_fd = open(writeDevice, O_RDWR);
    if (fpga_fd < 0) {
        fprintf(stderr, "[Simulated_Write_Thread]: unable to open device %s, %d.\n",
            writeDevice, fpga_fd);
        perror("[Simulated_Write_Thread]: open device error...\n");
        return nullptr;
    }

    char printBuffer[128];

    sleep(1);

    // for(;;){
    while (!terminate->load()) {

        simulatedStream.readFromStream(writeBuffer, SINGLE_PCIE_WRITE_LENGTH);

        ssize_t rc = write_from_buffer(writeDevice, fpga_fd, (char*)writeBuffer, SINGLE_PCIE_WRITE_LENGTH, 0x0);
        bytes_done = rc;

        if (bytes_done < SINGLE_PCIE_WRITE_LENGTH) {
            threadLogger("[Simulated_Write_Thread]: write [%ld/%lu] bytes data...\n", bytes_done, SINGLE_PCIE_WRITE_LENGTH);
        } 

        // sprintf(printBuffer, "[Simulated_Write_Thread]: thread running, write [%ld]bytes data, count[%ld]:\n", bytes_done, writeCounts);
        // for(int i = 0; i < 16; i++){
        //     sprintf(printBuffer + strlen(printBuffer), "0x%02X ", writeBuffer[i]);
        // }
        // strcat(printBuffer, "\n");
        // threadLogger("%s", printBuffer);

        writeCounts++;
        usleep(writeDelayUS);

    }

    close(fpga_fd);
    free(allocated);
    free(simulatedData);
    printf("[Simulated_Write_Thread]: shutting down...\n");

    return nullptr;

}


/**
 * 中安锐达项目: 模拟读取线程
 * 通过模拟数据流，准备待解帧数据，提供给解帧线程使用(没有读取pcie的流程)
 * 使用时需要关闭读取线程
 */
void* simulated_read_pcie_data(void* args){

    RSVDSimulatedReadParams* simulatedReadParams = (RSVDSimulatedReadParams*)args;
    DoubleLinkedQueue* read_parse_pool = simulatedReadParams -> read_parse_pool;
    DoubleLinkedQueue* read_parse_queue = simulatedReadParams -> read_parse_queue;
    CommonStatusContrller* status = simulatedReadParams -> statusController;
    // 模拟数据流相关参数
    char* simulatedFileName = simulatedReadParams -> simulatedFileName;
    size_t simulatedDataLen = simulatedReadParams -> simulatedDataLen;
    U16 simulatedReadDelayUS = simulatedReadParams -> simulatedReadDelayUS;

    std::atomic<bool>* terminate = simulatedReadParams -> terminate;

    U32 simulatedReadCount = 0;
    char printBuffer[128];

    // 当前工作模式
    int curWorkMode = status -> getStatus();

    // 单次读取的数据长度
    size_t singleParseSize = SINGLE_PARSE_SIZE[curWorkMode];

    // 加载模拟数据
    U08* simulatedData;
    simulatedData = (U08*)malloc(SIMULATED_DATA_MAX_LEN * sizeof(U08));
    size_t loadedDataLen = loadBinarySimulatedData(simulatedFileName, simulatedData, simulatedDataLen);
    threadLogger("[Simulated_Read_Thread]: load [%ld]bytes simulated data\n", loadedDataLen);

    // 创建模拟二进制流
    SimulatedStream<U08> simulatedStream(simulatedData, loadedDataLen);

    RSVDReadParseBlock* readParseBlock = nullptr;

    threadLogger("[Simulated_Read_Thread]: simulated read thread started...\n");
    // for(;;){
    while (!terminate->load()) {

        // PROFILE_START(simulated_read);

        // 每次读取前，先检查一次工作状态，并更新单次解帧需要的数据大小
        curWorkMode = status -> getStatus();
        singleParseSize = SINGLE_PARSE_SIZE[curWorkMode];

        // if(!read_parse_pool -> isEmpty()){
        //     readParseBlock = (RSVDReadParseBlock*)read_parse_pool -> pop();
        // } else {
        //     readParseBlock = (RSVDReadParseBlock*)read_parse_queue -> pop();
        //     threadLogger("[Simulated_Read_Thread]: parse cost too long, drop a block in read_parse_queue...\n");
        // }
        RSVDReadParseBlock* readParseBlock = (RSVDReadParseBlock*)read_parse_pool -> pop();
        
        // 模拟1次数据读取 11m/21m
        simulatedStream.readFromStream(readParseBlock -> data, singleParseSize);
        readParseBlock -> dataLen = singleParseSize;
        read_parse_queue -> push(readParseBlock);

        usleep(simulatedReadDelayUS);
        simulatedReadCount++;

        // sprintf(printBuffer, "[Simulated_Read_Thread]: simulated read[%ld] cost", simulatedReadCount);
        // PROFILE_END2(simulated_read, printBuffer);

    }
    free(simulatedData);
    // while(!read_parse_queue -> isEmpty()){
    //     read_parse_pool -> push(read_parse_queue -> pop());
    // }
    if(read_parse_pool -> isEmpty()){
        read_parse_pool -> push(read_parse_queue -> pop());
    } else if(read_parse_queue -> isEmpty()){
        read_parse_queue -> push(read_parse_pool -> pop());
    }
    printf("[Simulated_Read_Thread]: shutting down...\n");

    return nullptr;
}


/**
 * 中安锐达项目：读取线程
 */
void* read_pcie_data(void* args){

    RSVDReadParams* rsvdReadParams = (RSVDReadParams*)args;
    DoubleLinkedQueue* read_parse_pool = rsvdReadParams -> read_parse_pool;
    DoubleLinkedQueue* read_parse_queue = rsvdReadParams -> read_parse_queue;
    char* readDevice = rsvdReadParams -> read_device_name;
    CommonStatusContrller* status = rsvdReadParams -> statusController;

    std::atomic<bool>* terminate = rsvdReadParams -> terminate;


    XW_BUFF recv_buf[64];
    int recv_buf_size;
	int devId = 0;
    U32 recv_overflow = 0;
    U32 recv_counter = 0;


    // 当前工作模式
    int curWorkMode = status -> getStatus();

    // 单次解帧需要的数据长度
    size_t singleParseSize = SINGLE_PARSE_SIZE[curWorkMode];

    // int fpga_fd;
    // fpga_fd = open(readDevice, O_RDWR);
    // if(fpga_fd < 0){
    //     fprintf(stderr, "unable to open device %s, %d.\n", readDevice, fpga_fd);
    //     perror("open device");
    //     return nullptr;
    // }
    // sleep(5);

    // Dev_linux_write_bar0(0, 0x2030, 1);
    if(Dev_linux_dma_start(0, 0)){
        printf("Failed to start dma device\n");
        // free buffer
        // return -1;
        return nullptr;
    }

    RSVDReadParseBlock* readParseBlock = nullptr;

    U08* readPtr = nullptr;
    size_t curReadDataLen = 0;

    // 20250511: 测试读取数据是否正确，将PCIE读取到的数据写入.bin文件
    // char logFileNme[128];
    // auto now = std::chrono::high_resolution_clock::now();
    // auto timestamp = std::chrono::duration_cast<std::chrono::milliseconds>(now.time_since_epoch()).count();
    // sprintf(logFileNme, "%s_%lld.bin", READ_DATA_LOG_FILE_PREFIX, timestamp);

    readParseBlock = (RSVDReadParseBlock*)read_parse_pool -> pop();
    readPtr = readParseBlock -> data;

    auto readStart = std::chrono::high_resolution_clock::now();
    auto readEnd = std::chrono::high_resolution_clock::now();
    // for(;;){
    while (!terminate->load()) {

        // threadLogger("[Read_Thread]: read thread working...\n");

        // 每次读取前，先检查一次工作状态，并更新单次解帧需要的数据大小
        curWorkMode = status -> getStatus();
        singleParseSize = SINGLE_PARSE_SIZE[curWorkMode];

        // if(curReadDataLen == 0){
        //     readParseBlock = (RSVDReadParseBlock*)read_parse_pool -> pop();
        //     readPtr = (char*)readParseBlock -> data;
        // }

        // 从PCIE读取数据
        for(int chan = 0; chan < 1; chan++){
            recv_buf_size = 64;
            int status = Dev_linux_recv(devId, chan, recv_buf, (unsigned int *)&recv_buf_size);

            switch(status){

                case XW_API_STATUS_RING_OVERFLOW:
                    recv_overflow++;
                    threadLogger("[Read_Thread]: recv overflow[%ld]...\n", recv_overflow);
                case XW_API_STATUS_OK:
                    recv_counter++;
                    for(int i = 0; i < recv_buf_size; i++){
                        curReadDataLen += recv_buf[i].len;
                        memcpy((char*)readPtr, (char*)recv_buf[i].pData, recv_buf[i].len);
                        readPtr += recv_buf[i].len;
                        if(curReadDataLen >= singleParseSize){
                            readParseBlock -> dataLen = curReadDataLen;
                            read_parse_queue -> push(readParseBlock);

                            readEnd = std::chrono::high_resolution_clock::now();
                            auto readDuration = std::chrono::duration_cast<std::chrono::microseconds>(readEnd - readStart);
                            threadLogger("[Read_Thread]: recv_counter[%ld] cost[%ld]us\n", recv_counter, readDuration.count());
                            readStart = std::chrono::high_resolution_clock::now();
                            
                            curReadDataLen = 0;
                            readParseBlock = (RSVDReadParseBlock*)read_parse_pool -> pop();
                            readPtr = readParseBlock -> data;
                        }
                    }
                    break;
                
                case XW_API_STATUS_RING_PENDING:
                    break;
                
                default:
                    break;
            }

        }
#if 0
        ssize_t rc = read_to_buffer_v2(readDevice, fpga_fd, readPtr, SINGLE_PCIE_READ_LENGTH * sizeof(U08), 0x0);
        size_t bytes_done = rc;
        if(bytes_done < SINGLE_PCIE_READ_LENGTH){
            // fprintf(stderr, "#%lu: underflow %ld/%lu.\n", i, bytes_done, SINGLE_PCIE_READ_LENGTH);
            threadLogger("[Read_Thread]: read [%ld/%lu]bytes data...\n", bytes_done, SINGLE_PCIE_READ_LENGTH);
        }

        // 20250511: 测试读取数据是否正确，将PCIE读取到的数据写入.bin文件
        // FILE* readLogFile = fopen(logFileNme, "ab");
        // if(!readLogFile) {
        //     threadLogger("[Read_Thread]: failed to open READ_DATA_LOG_FILE...\n");
        //     fclose(readLogFile);
        // }
        // fwrite(readPtr, 1, bytes_done, readLogFile);
        // fclose(readLogFile);

        readPtr += SINGLE_PCIE_READ_LENGTH * sizeof(U08);
        curReadDataLen += SINGLE_PCIE_READ_LENGTH;
        
        if(curReadDataLen == singleParseSize){
            readParseBlock -> dataLen = curReadDataLen;
            read_parse_queue -> push(readParseBlock);
            curReadDataLen = 0;
            readPtr = nullptr;
            readParseBlock = nullptr;
        }
#endif
    }

    // Dev_linux_dma_stop(0, 0);
    // while(!read_parse_queue -> isEmpty()){
    //     read_parse_pool -> push(read_parse_queue -> pop());
    // }
    if(read_parse_queue -> isEmpty()){
        read_parse_queue -> push(read_parse_pool -> pop());
    } else if(read_parse_pool -> isEmpty()){
        read_parse_pool -> push(read_parse_queue -> pop());
    }
    // close(fpga_fd);
    printf("[Read_Thread]: shutting down...\n");

    return nullptr;
}


/**
 * 中安锐达项目：解帧线程
 */
void* parse_pcie_data(void* args) {
    RSVDParseParams* rsvdParseParams = (RSVDParseParams*) args;

    DoubleLinkedQueue* read_parse_pool = rsvdParseParams -> read_parse_pool;
    DoubleLinkedQueue* read_parse_queue = rsvdParseParams -> read_parse_queue;
    DoubleLinkedQueue* parse_process_pool = rsvdParseParams -> parse_process_pool;
    // DoubleLinkedQueue* parse_process_queue[BEAM_COUNT];
    // for(int i = 0; i < BEAM_COUNT; i++){
    //     parse_process_queue[i] = rsvdParseParams -> parse_process_queue[i];
    // }
    DoubleLinkedQueue* parse_process_queue = rsvdParseParams -> parse_process_queue;
    CommonStatusContrller* statusController = rsvdParseParams -> statusController;

    std::atomic<bool>* terminate = rsvdParseParams -> terminate;


    // 解帧计数，每解出5 * 128/5 * 256帧数据+1
    size_t parseCount = 0;

    // 解帧缓存区(72M)
    U08* parseDataBuffer;
    parseDataBuffer = (U08*)malloc(PARSE_BUFFER_SIZE * sizeof(U08));

    // 当前工作模式
    int curWorkMode = statusController -> getStatus();
    size_t parseDataSize = SINGLE_PARSE_SIZE[curWorkMode];

    // 解帧缓存区写指针
    U08* parseDataBufferWritePtr = parseDataBuffer;

    // 缓存区内未解帧的数据长度(byte)
    size_t unparsedDataLen = 0;

    U16 requiredDataPacketNum = 0;
    U08 requiredImplusePacketNum = 0;
    // bool parseStarted = false;
    U08 requiredBeamNum = BEAM_NUM[0];

    // 解帧-处理数据块
    RSVDParseProcessBlock* parseProcessBlock = nullptr;
    // RSVDParseProcessBlock* parseProcessBlock[BEAM_COUNT] = {
    //     nullptr, nullptr, nullptr, nullptr, nullptr
    // };
    // 解帧输出指针，指向解帧-处理数据块当前写入的位置
    U08* outputPtr[BEAM_COUNT] = {
        nullptr, nullptr, nullptr, nullptr, nullptr
    };

    // 已解出的数据帧计数
    int parsedFrameCount = 0;
    // 解帧缓冲区中，已解帧的数据长度
    // size_t parsedDataLen = 0;
    // 解帧指针，指向当前开始解帧的位置
    U08* parsePtr = parseDataBuffer;
    // 剩余待解帧数据的长度
    size_t remainDataLen = 0;
    // 当前解帧操作完毕后，帧头的位置
    U08* curFrameStart = nullptr;
    // 当前解帧操作完毕后，剩余数据的开始位置
    U08* remainFrameData = nullptr;
    // 当前解帧操作完毕后，剩余数据的长度
    size_t remainFrameDataLen = 0;
    // // 记录最后一次解帧结果
    // U08 lastParseResult = UNDEFINED_PARSE_RESULT;

    char printBuffer[MAX_LOG_LENGTH];

    bool beamErrorPrintFlag = false;
    bool dataPacketErrorPrintFlag = false;
    bool implusePacketErrorPrintFlag = false;

    auto parseStart = std::chrono::high_resolution_clock::now();
    auto parseEnd = std::chrono::high_resolution_clock::now();
    // 解帧过程
    // for(;;){
    while (!terminate->load()) {
        // threadLogger("[Parse_Thread]: parse thread working...\n");

        // 获取工作状态
        curWorkMode = statusController -> getStatus();
        parseDataSize = SINGLE_PARSE_SIZE[curWorkMode];
        // parseDataSize = SINGLE_PARSE_LENGTH[curWorkMode];

        // 数据不足时，获取数据块
        // if(unparsedDataLen < parseDataSize){
        // while(unparsedDataLen < parseDataSize){
        while(remainDataLen < parseDataSize){

            // 从读取-解帧队列中取出1个数据块(有效数据区长度3M/5M)
            RSVDReadParseBlock* readParseBlock = (RSVDReadParseBlock*)read_parse_queue -> pop();
            // threadLogger("[Parse_Thread]: get readParseBlock[%d], [%d]bytes...\n", readParseBlock -> id, readParseBlock -> dataLen);
            size_t dataLen = readParseBlock -> dataLen;
            memcpy(parseDataBufferWritePtr, readParseBlock -> data, dataLen * sizeof(U08));
            // 数据块返回内存池
            read_parse_pool -> push(readParseBlock);

            parseDataBufferWritePtr += dataLen * sizeof(U08);
            unparsedDataLen += dataLen * sizeof(U08);
            remainDataLen += dataLen * sizeof(U08);

        }

        // if(parseProcessBlock[0] == nullptr){
        //     for(int i = 0; i < BEAM_COUNT; i++){
        //         parseProcessBlock[i] = (RSVDParseProcessBlock*)parse_process_pool -> pop();
        //         outputPtr[i] = parseProcessBlock[i] -> data;
        //         // threadLogger("[Parse_Thread]: get parseProcessBlock...\n");
        //     }
        // }
        if(parseProcessBlock == nullptr){
            // if(!parse_process_pool -> isEmpty()){
            //     parseProcessBlock = (RSVDParseProcessBlock*)parse_process_pool -> pop();
            // } else {
            //     parseProcessBlock = (RSVDParseProcessBlock*)parse_process_queue -> pop();
            //     threadLogger("[Parse_Thread]: process cost too long, drop parse data...\n");
            // }
            parseProcessBlock = (RSVDParseProcessBlock*)parse_process_pool -> pop();
            for(int i = 0; i < BEAM_COUNT; i++){
                outputPtr[i] = parseProcessBlock -> data[i];
            }
            // threadLogger("[Parse_Thread]: get parseProcessBlock...\n");
        }

        // 解1帧
        U08 parseResult = find_frame(parsePtr, remainDataLen, &curFrameStart, &remainFrameData, &remainFrameDataLen);
        // 解出完整1帧
        if(parseResult == FIND_FRAME){

            // 已解帧的数据长度
            // parsedDataLen += (remainFrameData - parsePtr) * sizeof(U08);
            // 下一次解帧开始的位置: 剩余数据
            parsePtr = remainFrameData;
            remainDataLen = remainFrameDataLen;

            // 获取数据帧内的波束号、脉冲包计数、数据包计数、工作模式
            U08 frameBeamNum = *(curFrameStart + BEAMNUM_OFFSET);
            U08 frameWorkMode = *(curFrameStart + SUFRACENUM_WORKMODE_OFFSET) & 0x07;
            U16 frameImplusePacketNum = *(curFrameStart + FRAME_IMPLUSE_OFFSET) << 8 | * (curFrameStart + FRAME_IMPLUSE_OFFSET + 1 * sizeof(U08));
            U16 frameDataPacketNum = *(curFrameStart + FRAME_PACKET_OFFSET) << 8 | * (curFrameStart + FRAME_PACKET_OFFSET + 1 * sizeof(U08));

            if(frameImplusePacketNum == 0 && frameBeamNum == BEAM_NUM[0]){
                parseProcessBlock -> aerialAzimuthAngle[0] = *(curFrameStart + Azimuth_OFFSET);
                parseProcessBlock -> aerialAzimuthAngle[1] = *(curFrameStart + Azimuth_OFFSET + 1);
            }

            // threadLogger("[Parse_Thread]: find frame[%ld/%ld]\n", frameImplusePacketNum, frameDataPacketNum);

            // // 切换工作模式
            // if(frameWorkMode != curWorkMode){
            //     requiredBeamNum = BEAM_NUM[0];
            //     requiredImplusePacketNum = 0;
            //     requiredDataPacketNum = frameDataPacketNum + 1;
            //     parsedFrameCount = 0;
            //     // 清空已解帧数据
            //     for(int i = 0; i < BEAM_COUNT; i++){
            //         outputPtr[i] = parseProcessBlock -> data[i];
            //     }
            //     // 切换工作模式
            //     statusController -> setStatus(frameWorkMode);
            //     threadLogger("[Parse_Thread]: parse frame work mode changed [%d -> %d]\n", curWorkMode, frameWorkMode);
            //     continue;
            // }

#if DATAPACKET_CHECK_SW
            // 数据包计数异常
            if(requiredDataPacketNum != frameDataPacketNum){
                // threadLogger("[Parse_Thread]: parse frame data pcaket num error[%d/%d]\n", requiredDataPacketNum, frameDataPacketNum);

                if(!dataPacketErrorPrintFlag){
                    // sprintf(printBuffer, "[Parse_Thread]: parse frame data pcaket num error[%d/%d]\n", requiredDataPacketNum, frameDataPacketNum);
                    sprintf(printBuffer, "[Parse_Thread]: parse frame data pcaket num error[0x%02X/0x%02X]\n", requiredDataPacketNum, frameDataPacketNum);
                    for(int i = 0; i < 12; i++){
                        sprintf(printBuffer + strlen(printBuffer), "0x%02X ", curFrameStart[i]);
                    }
                    threadLogger("%s\n", printBuffer);
                    beamErrorPrintFlag = true;
                }

                requiredBeamNum = BEAM_NUM[0];
                requiredDataPacketNum = frameDataPacketNum + 1;
                requiredImplusePacketNum = 0;
                parsedFrameCount = 0;
                // 清空已解帧数据
                for(int i = 0; i < BEAM_COUNT; i++){
                    outputPtr[i] = parseProcessBlock -> data[i];
                }
                continue;
            }
#endif

            // 波束计数异常
            if(requiredBeamNum != frameBeamNum){
                // threadLogger("[Parse_Thread]: parse frame beam num error[0x%02X/0x%02X]\n", requiredBeamNum, frameBeamNum);

                if(!beamErrorPrintFlag){
                    sprintf(printBuffer, "[Parse_Thread]: parse frame beam num error[0x%02X/0x%02X]\n", requiredBeamNum, frameBeamNum);
                    for(int i = 0; i < 12; i++){
                        sprintf(printBuffer + strlen(printBuffer), "0x%02X ", curFrameStart[i]);
                    }
                    threadLogger("%s\n", printBuffer);
                    beamErrorPrintFlag = true;
                }

                if(frameBeamNum == BEAM_NUM[BEAM_COUNT - 1]){
                    requiredBeamNum = BEAM_NUM[0];
                } else {
                    requiredBeamNum = frameBeamNum + 1;
                }
                requiredDataPacketNum++;
                requiredImplusePacketNum = 0;
                parsedFrameCount = 0;
                // 清空已解帧数据
                for(int i = 0; i < BEAM_COUNT; i++){
                    outputPtr[i] = parseProcessBlock -> data[i];
                }
                continue;
            }

            // 脉冲包计数异常
            if(frameImplusePacketNum < 0 || frameImplusePacketNum >= PACKET_NUM[curWorkMode] 
                || requiredImplusePacketNum != frameImplusePacketNum){

                // threadLogger("[Parse_Thread]: parse frame impluse pcaket num error[%d/%d][0,%3d]\n", 
                //     requiredImplusePacketNum, frameImplusePacketNum, PACKET_NUM[curWorkMode] - 1);

                if(!implusePacketErrorPrintFlag){
                    sprintf(printBuffer, "[Parse_Thread]: parse frame impluse pcaket num error[0x%02X/0x%02X][0,0x%02X]\n", 
                        requiredImplusePacketNum, frameImplusePacketNum, PACKET_NUM[curWorkMode] - 1);
                    for(int i = 0; i < 12; i++){
                        sprintf(printBuffer + strlen(printBuffer), "0x%02X ", curFrameStart[i]);
                    }
                    threadLogger("%s\n", printBuffer);

                    implusePacketErrorPrintFlag = true;
                }
                    
                requiredBeamNum = BEAM_NUM[0];
                requiredDataPacketNum++;
                requiredImplusePacketNum = 0;
                parsedFrameCount = 0;
                // 清空已解帧数据
                for(int i = 0; i < BEAM_COUNT; i++){
                    outputPtr[i] = parseProcessBlock -> data[i];
                }
                continue;
            }

            // 解帧结果填充到输出矩阵
            memcpy(outputPtr[requiredBeamNum - BEAM_NUM[0]], curFrameStart + FRAME_DATA_OFFSET, FRAME_DATA_SIZE * sizeof(U08));
            outputPtr[requiredBeamNum - BEAM_NUM[0]] += FRAME_DATA_SIZE * sizeof(U08);
            // 解帧计数++
            parsedFrameCount++;
            // requiredBeamNum++;
            if(requiredBeamNum == BEAM_NUM[BEAM_COUNT - 1]){
                requiredImplusePacketNum = (requiredImplusePacketNum + 1) % PACKET_NUM[curWorkMode];
                requiredBeamNum = BEAM_NUM[0];
            } else {
                requiredBeamNum++;
            }
            requiredDataPacketNum++;

            dataPacketErrorPrintFlag = false;
            beamErrorPrintFlag = false;
            implusePacketErrorPrintFlag = false;


        } else {
            // if(parseResult == FIND_ONLY_HEADER){             // 找到头但未找到尾
            //     // threadLogger("[Parse_Thread]: find frameHead but find frameRear failed\n");

            //     sprintf(printBuffer, "[Parse_Thread]: find frameHead but find frameRear failed\n");
            //     for(int i = 0; i < 12; i++){
            //         sprintf(printBuffer + strlen(printBuffer), "0x%02X ", curFrameStart[i]);
            //     }
            //     threadLogger("%s\n", printBuffer);
                
            // } else if(parseResult == FIND_NO_FRAME){        // 未找到帧头
            //     threadLogger("[Parse_Thread]: find frameHead failed\n");
                
            // }

            threadLogger("[Parse_Thread]: find no frame\n");
            
            requiredBeamNum = BEAM_NUM[0];
            requiredImplusePacketNum = 0;
            requiredDataPacketNum++;
            parsedFrameCount = 0;
            for(int i = 0; i < BEAM_COUNT; i++){
                outputPtr[i] = parseProcessBlock -> data[i];
            }
            parsePtr = parseDataBuffer;
            remainFrameDataLen = 0;
            parseDataBufferWritePtr = parseDataBuffer;
            unparsedDataLen = 0;
            continue;
        }

        // 判断是否解满5 * 128/5 * 256帧
        if(parsedFrameCount == BEAM_COUNT * PACKET_NUM[curWorkMode]){
            parseCount++;

            // threadLogger("[Parse_Thread]: parse count[%ld], parsed[%ld]frames\n", parseCount, parsedFrameCount);
            // for(int i = 0; i < BEAM_COUNT; i++){
            //     parseProcessBlock[i] -> parseOutputSize = FRAME_PARSE_OUTPUT_SIZE[curWorkMode];
            //     parseProcessBlock[i] -> parseOutputPacks = PACKET_NUM[curWorkMode];
            //     parseProcessBlock[i] -> parseOutputMode = curWorkMode;
            //     parseProcessBlock[i] -> parseOutputBeamNum = BEAM_NUM[i];
            // }
            parseProcessBlock -> parseOutputSize = FRAME_PARSE_OUTPUT_SIZE[curWorkMode];
            parseProcessBlock -> parseOutputPacks = BEAM_COUNT * PACKET_NUM[curWorkMode];
            parseProcessBlock -> parseOutputMode = curWorkMode;

            // sprintf(printBuffer, "[Parse_Thread]: parse count[%ld], parsed[%ld]frames\n", parseCount, parsedFrameCount);
            // for (int j = 0; j < BEAM_COUNT; j++){
            //     sprintf(printBuffer + strlen(printBuffer), "beam[%d]:\n", j);
            //     for(int i = 0; i < 16; i++){
            //         sprintf(printBuffer + strlen(printBuffer), "0x%02X ", parseProcessBlock -> data[j][i]);
            //     }
            //     strcat(printBuffer, "\n");
            //     for(int i = 0; i < 16; i++){
            //         sprintf(printBuffer + strlen(printBuffer), "0x%02X ", parseProcessBlock -> data[j][(PACKET_NUM[curWorkMode] - 1) * FRAME_DATA_SIZE + i]);
            //     }
            //     strcat(printBuffer, "\n");
            // }
            // threadLogger("%s", printBuffer);

            // 20250427: 测试解帧过程
            // parse_process_pool -> push(parseProcessBlock);
            // for(int i = 0; i < BEAM_COUNT; i++){
            //     parse_process_pool -> push(parseProcessBlock[i]);
            // }
            
            if(parse_process_pool -> isEmpty()){
                threadLogger("[Parse_Thread]: process cost too long, drop parse data...\n");
                for(int i = 0; i < BEAM_COUNT; i++){
                    outputPtr[i] = parseProcessBlock -> data[i];
                }
            } else {
                // 数据块加入解帧-rsvd队列
                parse_process_queue -> push(parseProcessBlock);
                parseProcessBlock = nullptr;
                for(int i = 0; i < BEAM_COUNT; i++){
                    // parseProcessBlock[i] = nullptr;
                    outputPtr[i] = nullptr;
                }
            }

            // // 数据块加入解帧-rsvd队列
            // parse_process_queue -> push(parseProcessBlock);
            // // // for(int i = 0; i < BEAM_COUNT; i++){
            // // //     parse_process_queue[i] -> push(parseProcessBlock[i]);
            // // // }
            // parseProcessBlock = nullptr;
            // for(int i = 0; i < BEAM_COUNT; i++){
            //     // parseProcessBlock[i] = nullptr;
            //     outputPtr[i] = nullptr;
            // }
            
            parsedFrameCount = 0;

            // 重置脉冲包计数状态
            requiredImplusePacketNum = 0;
            // 如果完成解帧后还有剩余数据
            if(remainFrameDataLen > 0){
                memcpy(parseDataBuffer, remainFrameData, remainFrameDataLen * sizeof(U08));
                parseDataBufferWritePtr = parseDataBuffer + remainFrameDataLen * sizeof(U08);
                unparsedDataLen = remainFrameDataLen;
            } else {
                parseDataBufferWritePtr = parseDataBuffer;
                unparsedDataLen = 0;
            }
            parsePtr = parseDataBuffer;
            // threadLogger("[Parse_Thread]: parse count[%ld], unparsedDataLen[%ld]\n", parseCount, unparsedDataLen);

            parseEnd = std::chrono::high_resolution_clock::now();
            auto parseDuration = std::chrono::duration_cast<std::chrono::microseconds>(parseEnd - parseStart);
            threadLogger("[Parse_Thread]: parse count[%ld] cost[%ld]us\n", parseCount, parseDuration.count());

            parseStart = std::chrono::high_resolution_clock::now();
        }

        
        
    }
    // while(!read_parse_queue -> isEmpty()){
    //     read_parse_pool -> push(read_parse_queue -> pop());
    // }
    // while(!parse_process_queue -> isEmpty()){
    //     parse_process_pool -> push(parse_process_queue -> pop());
    // }
    if(read_parse_queue -> isEmpty()){
        read_parse_queue -> push(read_parse_pool -> pop());
    } else if(read_parse_pool -> isEmpty()){
        read_parse_pool -> push(read_parse_queue -> pop());
    }
    if(parse_process_queue -> isEmpty()){
        parse_process_queue -> push(parse_process_pool -> pop());
    } else if(parse_process_pool -> isEmpty()){
        parse_process_pool -> push(parse_process_queue -> pop());
    }
    
    free(parseDataBuffer);
    // free(simulatedData);
    printf("[Parse_Thread]: shutting down...\n");

    return nullptr;
}

/**
 * 中安锐达项目：处理线程
 * RSVD -> MTD -> CFAR
 */
void* process_pcie_data(void* args) {
    
    
    RSVDPocessParams* rsvdPocessParams = (RSVDPocessParams*) args;
    
    DoubleLinkedQueue* parse_process_pool = rsvdPocessParams -> parse_process_pool;
    DoubleLinkedQueue* parse_process_queue = rsvdPocessParams -> parse_process_queue;

    DoubleLinkedQueue* process_pack_pool = rsvdPocessParams -> process_pack_pool;
    DoubleLinkedQueue* process_pack_queue = rsvdPocessParams -> process_pack_queue;
    
    CommonStatusContrller* statusController = rsvdPocessParams -> statusController;
    // U08 threadId = rsvdPocessParams -> threadId;
    std::atomic<bool>* terminate = rsvdPocessParams -> terminate;

    
    // threadLogger("[process_thread]: process thread[%02d] started...\n", threadId);
    threadLogger("[process_thread]: process thread started...\n");


    // 20250425: 预分配cuda资源
    cudaFree(0);

//********************************************************128包资源分配**************************************************************************/
//goto
    const std::string cfaroutPath = "/home/nvidia/workspace/cuda/pcie_streamed/bin/cfarout_2_2.bin";
    const std::string mtdoutPath = "/home/nvidia/workspace/cuda/pcie_streamed/bin/mtdout.bin";
    const std::string inputPath = "/home/nvidia/workspace/cuda/pcie_streamed/bin/input_2_2.bin";
    const std::string inputPath1 = "/home/nvidia/workspace/cuda/pcie_streamed/bin/input_2_2.bin";





    size_t currentModePackets = PACKET_NUM[0];
    int all_bytes_num = SINGLE_PARSE_LENGTH[0];

    int rows = currentModePackets ;
    int cols = 2048;
    int numElements = rows * cols;

    U08* d_input_data1 ;
    U08* d_input_data2 ;
    U08* d_input_data3 ;
    U08* d_input_data4 ;
    U08* d_input_data5 ;
    cuFloatComplex * inputdata_1_1;
    cuFloatComplex * inputdata_1_2;
    cuFloatComplex * inputdata_2_1;
    cuFloatComplex * inputdata_2_2;
    cuFloatComplex * inputdata_3_1;
    cuFloatComplex * inputdata_3_2;
    cuFloatComplex * inputdata_4_1;
    cuFloatComplex * inputdata_4_2;
    cuFloatComplex * inputdata_5_1;
    cuFloatComplex * inputdata_5_2;
    cudaMallocHost(&d_input_data1,  all_bytes_num);
    cudaMallocHost(&d_input_data2,  all_bytes_num);
    cudaMallocHost(&d_input_data3,  all_bytes_num);
    cudaMallocHost(&d_input_data4,  all_bytes_num);
    cudaMallocHost(&d_input_data5,  all_bytes_num);
    cudaMalloc(&inputdata_1_1, TARGET_POINT_COUNT * currentModePackets * sizeof(cuFloatComplex));
    cudaMalloc(&inputdata_2_1, TARGET_POINT_COUNT * currentModePackets * sizeof(cuFloatComplex));
    cudaMalloc(&inputdata_3_1, TARGET_POINT_COUNT * currentModePackets * sizeof(cuFloatComplex));
    cudaMalloc(&inputdata_4_1, TARGET_POINT_COUNT * currentModePackets * sizeof(cuFloatComplex));
    cudaMalloc(&inputdata_5_1, TARGET_POINT_COUNT * currentModePackets * sizeof(cuFloatComplex));
    cudaMalloc(&inputdata_1_2, TARGET_POINT_COUNT * currentModePackets * sizeof(cuFloatComplex));
    cudaMalloc(&inputdata_2_2, TARGET_POINT_COUNT * currentModePackets * sizeof(cuFloatComplex));
    cudaMalloc(&inputdata_3_2, TARGET_POINT_COUNT * currentModePackets * sizeof(cuFloatComplex));
    cudaMalloc(&inputdata_4_2, TARGET_POINT_COUNT * currentModePackets * sizeof(cuFloatComplex));
    cudaMalloc(&inputdata_5_2, TARGET_POINT_COUNT * currentModePackets * sizeof(cuFloatComplex));


    // 维度转换相关资源分配
    cuFloatComplex* d_temp_transposed_1_1;
    cuFloatComplex* d_temp_transposed_1_2;
    cuFloatComplex* d_temp_transposed_2_1;
    cuFloatComplex* d_temp_transposed_2_2;
    cuFloatComplex* d_temp_transposed_3_1;
    cuFloatComplex* d_temp_transposed_3_2;
    cuFloatComplex* d_temp_transposed_4_1;
    cuFloatComplex* d_temp_transposed_4_2;
    cuFloatComplex* d_temp_transposed_5_1;
    cuFloatComplex* d_temp_transposed_5_2;
    cudaMalloc((void**)&d_temp_transposed_1_1, rows * cols * sizeof(cuFloatComplex));
    cudaMalloc((void**)&d_temp_transposed_1_2, rows * cols * sizeof(cuFloatComplex));
    cudaMalloc((void**)&d_temp_transposed_2_1, rows * cols * sizeof(cuFloatComplex));
    cudaMalloc((void**)&d_temp_transposed_2_2, rows * cols * sizeof(cuFloatComplex));
    cudaMalloc((void**)&d_temp_transposed_3_1, rows * cols * sizeof(cuFloatComplex));
    cudaMalloc((void**)&d_temp_transposed_3_2, rows * cols * sizeof(cuFloatComplex));
    cudaMalloc((void**)&d_temp_transposed_4_1, rows * cols * sizeof(cuFloatComplex));
    cudaMalloc((void**)&d_temp_transposed_4_2, rows * cols * sizeof(cuFloatComplex));
    cudaMalloc((void**)&d_temp_transposed_5_1, rows * cols * sizeof(cuFloatComplex));
    cudaMalloc((void**)&d_temp_transposed_5_2, rows * cols * sizeof(cuFloatComplex));

    // rsvd相关资源分配
     //RSVDDeClutter rsvd( rows, cols, 2, 3, 1, 1);
    RSVDDeClutter rsvd( rows, cols, 1, 3, 1, 1);

    cuFloatComplex* d_SVDout_1_1;
    cuFloatComplex* d_SVDout_2_1;
    cuFloatComplex* d_SVDout_3_1;
    cuFloatComplex* d_SVDout_4_1;
    cuFloatComplex* d_SVDout_5_1;
    cuFloatComplex* d_SVDout_1_2;
    cuFloatComplex* d_SVDout_2_2;
    cuFloatComplex* d_SVDout_3_2;
    cuFloatComplex* d_SVDout_4_2;
    cuFloatComplex* d_SVDout_5_2;
    cudaMalloc(&d_SVDout_1_1, sizeof(cuFloatComplex) * numElements);
    cudaMalloc(&d_SVDout_2_1, sizeof(cuFloatComplex) * numElements);
    cudaMalloc(&d_SVDout_3_1, sizeof(cuFloatComplex) * numElements);
    cudaMalloc(&d_SVDout_4_1, sizeof(cuFloatComplex) * numElements);
    cudaMalloc(&d_SVDout_5_1, sizeof(cuFloatComplex) * numElements);
    cudaMalloc(&d_SVDout_1_2, sizeof(cuFloatComplex) * numElements);
    cudaMalloc(&d_SVDout_2_2, sizeof(cuFloatComplex) * numElements);
    cudaMalloc(&d_SVDout_3_2, sizeof(cuFloatComplex) * numElements);
    cudaMalloc(&d_SVDout_4_2, sizeof(cuFloatComplex) * numElements);
    cudaMalloc(&d_SVDout_5_2, sizeof(cuFloatComplex) * numElements);



    // mtd资源分配
    FFTHandler fftHandler(rows, cols);
    FFTShift2DHandler fftShift2Dhandler(rows, cols);

    // cfar资源分配   配置 CFAR 参数（可自行调整）
    int guard_rows = 0, guard_cols = 3;
    int train_rows = 0, train_cols = 10;
    float pfa = pow(10.0f, -6.5f);
    float threshold_scale = (pow(pfa, -1.0 / (2.0 * 10)) - 1.0) * 10 * 2.0;

    //const std::string cfar_out_name = "/home/nvidia/workspace/cuda/pcie_streamed/bin/cfarout.bin";
    cuFloatComplex* d_cfar_out_1_1;
    cuFloatComplex* d_cfar_out_2_1;
    cuFloatComplex* d_cfar_out_3_1;
    cuFloatComplex* d_cfar_out_4_1;
    cuFloatComplex* d_cfar_out_5_1;
    cuFloatComplex* d_cfar_out_1_2;
    cuFloatComplex* d_cfar_out_2_2;
    cuFloatComplex* d_cfar_out_3_2;
    cuFloatComplex* d_cfar_out_4_2;
    cuFloatComplex* d_cfar_out_5_2;
    cudaMallocHost(&d_cfar_out_1_1, sizeof(cuFloatComplex) * numElements );
    cudaMallocHost(&d_cfar_out_2_1, sizeof(cuFloatComplex) * numElements );
    cudaMallocHost(&d_cfar_out_3_1, sizeof(cuFloatComplex) * numElements );
    cudaMallocHost(&d_cfar_out_4_1, sizeof(cuFloatComplex) * numElements );
    cudaMallocHost(&d_cfar_out_5_1, sizeof(cuFloatComplex) * numElements );
    cudaMallocHost(&d_cfar_out_1_2, sizeof(cuFloatComplex) * numElements );
    cudaMallocHost(&d_cfar_out_2_2, sizeof(cuFloatComplex) * numElements );
    cudaMallocHost(&d_cfar_out_3_2, sizeof(cuFloatComplex) * numElements );
    cudaMallocHost(&d_cfar_out_4_2, sizeof(cuFloatComplex) * numElements );
    cudaMallocHost(&d_cfar_out_5_2, sizeof(cuFloatComplex) * numElements );
    


    //测角相关资源分配：

    int angle_fft_num   = (rows == 128) ? 32 : 64;

    float theta1 = 2;
    float theta2 = 4;
    float theta3 = 8;

    FFTHandler fftHandler_angle(angle_fft_num, cols*3);
    FFTShift2DHandler fftShift2Dhandler_angle(angle_fft_num, cols*3);
    
    cuFloatComplex* d_angle_input_1_1;
    cuFloatComplex* d_angle_input_2_1;
    cuFloatComplex* d_angle_input_3_1;
    cuFloatComplex* d_angle_input_4_1;
    cuFloatComplex* d_angle_input_5_1;
    cuFloatComplex* d_angle_input_1_2;
    cuFloatComplex* d_angle_input_2_2;
    cuFloatComplex* d_angle_input_3_2;
    cuFloatComplex* d_angle_input_4_2;
    cuFloatComplex* d_angle_input_5_2;

    float* d_angle_out_1_1;
    float* d_angle_out_2_1;
    float* d_angle_out_3_1;
    float* d_angle_out_4_1;
    float* d_angle_out_5_1;
    float* d_angle_out_1_2;
    float* d_angle_out_2_2;
    float* d_angle_out_3_2;
    float* d_angle_out_4_2;
    float* d_angle_out_5_2;

    float* d_angle_temp_1;
    float* d_angle_temp_2;
    cudaMalloc(&d_angle_temp_1, sizeof(float) * angle_fft_num*3*cols);
    cudaMalloc(&d_angle_temp_2, sizeof(float) * angle_fft_num*3*cols);

    cudaMalloc(&d_angle_input_1_1, sizeof(cuFloatComplex) * angle_fft_num*3*cols);
    cudaMalloc(&d_angle_input_2_1, sizeof(cuFloatComplex) * angle_fft_num*3*cols);
    cudaMalloc(&d_angle_input_3_1, sizeof(cuFloatComplex) * angle_fft_num*3*cols);
    cudaMalloc(&d_angle_input_4_1, sizeof(cuFloatComplex) * angle_fft_num*3*cols);
    cudaMalloc(&d_angle_input_5_1, sizeof(cuFloatComplex) * angle_fft_num*3*cols);
    cudaMalloc(&d_angle_input_1_2, sizeof(cuFloatComplex) * angle_fft_num*3*cols);
    cudaMalloc(&d_angle_input_2_2, sizeof(cuFloatComplex) * angle_fft_num*3*cols);
    cudaMalloc(&d_angle_input_3_2, sizeof(cuFloatComplex) * angle_fft_num*3*cols);
    cudaMalloc(&d_angle_input_4_2, sizeof(cuFloatComplex) * angle_fft_num*3*cols);
    cudaMalloc(&d_angle_input_5_2, sizeof(cuFloatComplex) * angle_fft_num*3*cols);

    cudaMallocHost(&d_angle_out_1_1, sizeof(float) * numElements );
    cudaMallocHost(&d_angle_out_2_1, sizeof(float) * numElements );
    cudaMallocHost(&d_angle_out_3_1, sizeof(float) * numElements );
    cudaMallocHost(&d_angle_out_4_1, sizeof(float) * numElements );
    cudaMallocHost(&d_angle_out_5_1, sizeof(float) * numElements );
    cudaMallocHost(&d_angle_out_1_2, sizeof(float) * numElements );
    cudaMallocHost(&d_angle_out_2_2, sizeof(float) * numElements );
    cudaMallocHost(&d_angle_out_3_2, sizeof(float) * numElements );
    cudaMallocHost(&d_angle_out_4_2, sizeof(float) * numElements );
    cudaMallocHost(&d_angle_out_5_2, sizeof(float) * numElements );


    // 回送资源分配：
    cuFloatComplex* h_cfar_out_1_1 = (cuFloatComplex*)malloc( sizeof(cuFloatComplex) * numElements );
    cuFloatComplex* h_cfar_out_2_1 = (cuFloatComplex*)malloc( sizeof(cuFloatComplex) * numElements );
    cuFloatComplex* h_cfar_out_3_1 = (cuFloatComplex*)malloc( sizeof(cuFloatComplex) * numElements );
    cuFloatComplex* h_cfar_out_4_1 = (cuFloatComplex*)malloc( sizeof(cuFloatComplex) * numElements );
    cuFloatComplex* h_cfar_out_5_1 = (cuFloatComplex*)malloc( sizeof(cuFloatComplex) * numElements );
    cuFloatComplex* h_cfar_out_1_2 = (cuFloatComplex*)malloc( sizeof(cuFloatComplex) * numElements );  
    cuFloatComplex* h_cfar_out_2_2 = (cuFloatComplex*)malloc( sizeof(cuFloatComplex) * numElements );  
    cuFloatComplex* h_cfar_out_3_2 = (cuFloatComplex*)malloc( sizeof(cuFloatComplex) * numElements );  
    cuFloatComplex* h_cfar_out_4_2 = (cuFloatComplex*)malloc( sizeof(cuFloatComplex) * numElements );  
    cuFloatComplex* h_cfar_out_5_2 = (cuFloatComplex*)malloc( sizeof(cuFloatComplex) * numElements );  

    float* h_angle_out_1_1 = (float*)malloc( sizeof(float)* numElements);
    float* h_angle_out_2_1 = (float*)malloc( sizeof(float)* numElements);
    float* h_angle_out_3_1 = (float*)malloc( sizeof(float)* numElements);
    float* h_angle_out_4_1 = (float*)malloc( sizeof(float)* numElements);
    float* h_angle_out_5_1 = (float*)malloc( sizeof(float)* numElements);
    float* h_angle_out_1_2 = (float*)malloc( sizeof(float)* numElements);
    float* h_angle_out_2_2 = (float*)malloc( sizeof(float)* numElements);
    float* h_angle_out_3_2 = (float*)malloc( sizeof(float)* numElements);
    float* h_angle_out_4_2 = (float*)malloc( sizeof(float)* numElements);
    float* h_angle_out_5_2 = (float*)malloc( sizeof(float)* numElements);

    // 分辨参数配置 -> 根据所给参数于
    int distance_resolution = 6;
    float velocity_resolution = 0.755;
    int target_max = 60;

    // 封装需要的前置参数
    U08 parseOutputMode;
    U08 aerialAzimuthAngle[2];

    ThreadPool pool(5);

    U32 countProcess = 1;

    char printBuffer[MAX_LOG_LENGTH];


    // threadLogger("[process_thread]: read thread[%02d] started...\n", rsvdPocessParams -> threadId);
    
    // for(;;){

    //cuFloatComplex* temp = (cuFloatComplex*) malloc(sizeof(cuFloatComplex) * 128 * 2048);

    while (!terminate->load()) {
        PROFILE_START(process_start);
        // threadLogger("%d start\n", threadId);


        // threadLogger("[process_thread]: read thread[%02d] working...\n", rsvdPocessParams -> threadId);

        // 从解帧-处理队列中取1个数据模块
        RSVDParseProcessBlock* parseProcessBlock = (RSVDParseProcessBlock*)parse_process_queue -> pop();

        parseOutputMode = parseProcessBlock -> parseOutputMode;
        aerialAzimuthAngle[0] = parseProcessBlock -> aerialAzimuthAngle[0];
        aerialAzimuthAngle[1] = parseProcessBlock -> aerialAzimuthAngle[1];

        // sprintf(printBuffer, "[Process_Thread]: process count[%ld]\n", countProcess);
        // for (int j = 0; j < BEAM_COUNT; j++){
        //     sprintf(printBuffer + strlen(printBuffer), "beam[%d]:\n", j);
        //     for(int i = 0; i < 16; i++){
        //         sprintf(printBuffer + strlen(printBuffer), "0x%02X ", parseProcessBlock -> data[j][i]);
        //     }
        //     strcat(printBuffer, "\n");
        //     for(int i = 0; i < 16; i++){
        //         sprintf(printBuffer + strlen(printBuffer), "0x%02X ", parseProcessBlock -> data[j][(PACKET_NUM[1] - 1) * FRAME_DATA_SIZE + i]);
        //     }
        //     strcat(printBuffer, "\n");
        // }
        // threadLogger("%s", printBuffer);

        // threadLogger("Input:\n");
        // for(int i = 0; i < 128 * 2048 * 8; i += 2048 * 8){
        //     threadLogger("0x%02X %02X \n", parseProcessBlock -> data[0][i+4*63], parseProcessBlock -> data[0][i+4*63+1]);
        // }
 
        PROFILE_START(cpy_data);
        size_t processSize = parseProcessBlock -> parseOutputSize;
        cudaMemcpy(d_input_data1, parseProcessBlock -> data[0], processSize, cudaMemcpyHostToDevice);
        cudaMemcpy(d_input_data2, parseProcessBlock -> data[1], processSize, cudaMemcpyHostToDevice);
        // cudaMemcpy(d_input_data3, parseProcessBlock -> data[2], processSize, cudaMemcpyHostToDevice);
        // cudaMemcpy(d_input_data4, parseProcessBlock -> data[3], processSize, cudaMemcpyHostToDevice);
        // cudaMemcpy(d_input_data5, parseProcessBlock -> data[4], processSize, cudaMemcpyHostToDevice);
        PROFILE_END2(cpy_data, "cpy data to gpu");
        parse_process_pool -> push(parseProcessBlock);



        // usleep(1000);

#if 1

/*-------------------------------------------------拿到两路数据并做维度转换  -------------------------------------------------*/

/*?????????????????????????????????????????????????????????待优化，可放一个核函数????????????????????????????????????????????????????????????????????*/
        // PROFILE_START(get_data);
        transInt16ToFloatComplex(d_input_data1,  inputdata_1_1, inputdata_1_2, processSize);
        transInt16ToFloatComplex(d_input_data2,  inputdata_2_1, inputdata_2_2, processSize);
        // transInt16ToFloatComplex(d_input_data3,  inputdata_3_1, inputdata_3_2, processSize);
        // transInt16ToFloatComplex(d_input_data4,  inputdata_4_1, inputdata_4_2, processSize);
        // transInt16ToFloatComplex(d_input_data5,  inputdata_5_1, inputdata_5_2, processSize);
        rearrangeDualMatrices(d_temp_transposed_1_1,d_temp_transposed_1_2,inputdata_1_1,inputdata_1_2,cols,rows);
        rearrangeDualMatrices(d_temp_transposed_2_1,d_temp_transposed_2_2,inputdata_2_1,inputdata_2_2,cols,rows);
        // rearrangeDualMatrices(d_temp_transposed_3_1,d_temp_transposed_3_2,inputdata_3_1,inputdata_3_2,cols,rows);
        // rearrangeDualMatrices(d_temp_transposed_4_1,d_temp_transposed_4_2,inputdata_4_1,inputdata_4_2,cols,rows);
        // rearrangeDualMatrices(d_temp_transposed_5_1,d_temp_transposed_5_2,inputdata_5_1,inputdata_5_2,cols,rows);
        // PROFILE_END2(get_data, "trans");


//goto
        // cuFloatComplex* h_out = (cuFloatComplex*) malloc(numElements* sizeof(cuFloatComplex));
        // cudaMemcpy(h_out, inputdata_1_2, numElements* sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
        // WriteMatlabBin(inputPath,  h_out,  rows, cols);  
        // free(h_out);


        // cuFloatComplex* temp = (cuFloatComplex*) malloc(sizeof(cuFloatComplex) * 128 * 2048);
        // cudaMemcpy(temp, inputdata_2_1, sizeof(cuFloatComplex) * 128 * 2048, cudaMemcpyDeviceToHost);
        // //sprintf(printBuffer, "first mtd : \n");
        // for(int i = 0; i < 128; i++){
        //     printf("%d : %f + j%f \n", i, temp[i*2048 + 63].x, temp[i*2048 + 63].y);
        // }
        // free(temp);


/*-------------------------------------------------测角  -------------------------------------------------*/
        //   PROFILE_START(angle);
        

        
        launch_kernel_processColumns(d_temp_transposed_1_1,d_angle_input_1_1,d_temp_transposed_1_2,d_angle_input_1_2,rows);
        launch_kernel_processColumns(d_temp_transposed_2_1,d_angle_input_2_1,d_temp_transposed_2_2,d_angle_input_2_2,rows);
        // launch_kernel_processColumns(d_temp_transposed_3_1,d_angle_input_3_1,d_temp_transposed_3_2,d_angle_input_3_2,rows);
        // launch_kernel_processColumns(d_temp_transposed_4_1,d_angle_input_4_1,d_temp_transposed_4_2,d_angle_input_4_2,rows);
        // launch_kernel_processColumns(d_temp_transposed_5_1,d_angle_input_5_1,d_temp_transposed_5_2,d_angle_input_5_2,rows);


        fftHandler_angle.execute(d_angle_input_1_1,d_angle_input_1_2);
        fftShift2Dhandler_angle.executeAndABS(d_angle_input_1_1,d_angle_temp_1,d_angle_input_1_2,d_angle_temp_2);
        launch_kernel_angle(d_angle_temp_1,d_angle_out_1_1,d_angle_temp_2,d_angle_out_1_2,rows,cols,theta1,theta2,theta3);

        fftHandler_angle.execute(d_angle_input_2_1,d_angle_input_2_2);
        fftShift2Dhandler_angle.executeAndABS(d_angle_input_2_1,d_angle_temp_1,d_angle_input_2_2,d_angle_temp_2);
        launch_kernel_angle(d_angle_temp_1,d_angle_out_2_1,d_angle_temp_2,d_angle_out_2_2,rows,cols,theta1,theta2,theta3);

        // fftHandler_angle.execute(d_angle_input_3_1,d_angle_input_3_2);
        // fftShift2Dhandler_angle.executeAndABS(d_angle_input_3_1,d_angle_temp_1,d_angle_input_3_2,d_angle_temp_2);
        // launch_kernel_angle(d_angle_temp_1,d_angle_out_3_1,d_angle_temp_2,d_angle_out_3_2,rows,cols,theta1,theta2,theta3);

        // fftHandler_angle.execute(d_angle_input_4_1,d_angle_input_4_2);
        // fftShift2Dhandler_angle.executeAndABS(d_angle_input_4_1,d_angle_temp_1,d_angle_input_4_2,d_angle_temp_2);
        // launch_kernel_angle(d_angle_temp_1,d_angle_out_4_1,d_angle_temp_2,d_angle_out_4_2,rows,cols,theta1,theta2,theta3);

        // fftHandler_angle.execute(d_angle_input_5_1,d_angle_input_5_2);
        // fftShift2Dhandler_angle.executeAndABS(d_angle_input_5_1,d_angle_temp_1,d_angle_input_5_2,d_angle_temp_2);
        // launch_kernel_angle(d_angle_temp_1,d_angle_out_5_1,d_angle_temp_2,d_angle_out_5_2,rows,cols,theta1,theta2,theta3);

        // PROFILE_END2(angle, "angle");


        // int print_num=10;
        // float* temp = (float*) malloc(angle_fft_num*3*cols* sizeof(float));
        // cudaMemcpy(temp,d_angle_temp_1, angle_fft_num*3*cols * sizeof(float), cudaMemcpyDeviceToHost);
        // for (int i = 0; i < print_num; ++i) {
        //     threadLogger("    [%d] (%.6f)\n",angle_fft_num*3*cols-1-i,  temp[angle_fft_num*3*cols-1-i]);
        // }
        // free(temp);

/*-------------------------------------------------rsvd   -------------------------------------------------*/
        PROFILE_START(rsvd);

        // PROFILE_START(rsvd1_1);
       // rsvd.process(inputdata_1_1, d_SVDout_1_1);
        // PROFILE_END2(rsvd1_1, "rsvd1_1");
        // PROFILE_START(rsvd2_1);
       // rsvd.process(inputdata_2_1, d_SVDout_2_1);
        // PROFILE_END2(rsvd2_1, "rsvd2_1");
        // PROFILE_START(rsvd3_1);
        // rsvd.process(inputdata_3_1, d_SVDout_3_1);
        // // PROFILE_END2(rsvd3_1, "rsvd3_1");
        // // PROFILE_START(rsvd4_1);
        // rsvd.process(inputdata_4_1, d_SVDout_4_1);
        // // PROFILE_END2(rsvd4_1, "rsvd4_1");
        // // PROFILE_START(rsvd5_1);
        // rsvd.process(inputdata_5_1, d_SVDout_5_1);
        // // PROFILE_END2(rsvd5_1, "rsvd5_1");

        // PROFILE_START(rsvd1_2);
      //  rsvd.process(inputdata_1_2, d_SVDout_1_2);
        // PROFILE_END2(rsvd1_2, "rsvd1_2");
        // PROFILE_START(rsvd2_2);
       // rsvd.process(inputdata_2_2, d_SVDout_2_2);
        // PROFILE_END2(rsvd2_2, "rsvd3_2");
        // PROFILE_START(rsvd3_2);
        // rsvd.process(inputdata_3_2, d_SVDout_3_2);
        // // PROFILE_END2(rsvd3_2, "rsvd3_2");
        // // PROFILE_START(rsvd4_2);
        // rsvd.process(inputdata_4_2, d_SVDout_4_2);
        // // PROFILE_END2(rsvd4_2, "rsvd4_2");
        // // PROFILE_START(rsvd5_2);
        // rsvd.process(inputdata_5_2, d_SVDout_5_2);
        // // PROFILE_END2(rsvd5_2, "rsvd5_2");

        PROFILE_END2(rsvd, "rsvd all");

        // auto task_rsvd = pool.submit([&rsvd1, inputdata_1_2, d_SVDout1]() {
        // });
        // rsvd.process(inputdata_1_1, d_SVDout);
        // task_rsvd.wait();



/*-------------------------------------------------mtd  -------------------------------------------------*/
        // PROFILE_START(mtd);

        fftHandler.execute(inputdata_1_1,inputdata_1_2);
        ///fftShift2Dhandler.execute(inputdata_1_1,inputdata_1_2);
        fftHandler.execute(inputdata_2_1,inputdata_2_2);
        //fftShift2Dhandler.execute(d_SVDout_2_1,d_SVDout_2_2);
        // fftHandler.execute(d_SVDout_3_1,d_SVDout_3_2);
        // fftShift2Dhandler.execute(d_SVDout_3_1,d_SVDout_3_2);
        // fftHandler.execute(d_SVDout_4_1,d_SVDout_4_2);
        // fftShift2Dhandler.execute(d_SVDout_4_1,d_SVDout_4_2);
        // fftHandler.execute(d_SVDout_5_1,d_SVDout_5_2);
        // fftShift2Dhandler.execute(d_SVDout_5_1,d_SVDout_5_2);

        //    int print_num=5;
        // cuFloatComplex* temp = (cuFloatComplex*) malloc(numElements* sizeof(cuFloatComplex));
        // cudaMemcpy(temp,d_SVDout_2_2, numElements * sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
        // std::cout << "read result:\n";
        // for (int i = 0; i < print_num; ++i) {
        //   printf("    [%d] (%.6f, %.6f)\n", i, temp[i].x, temp[i].y);
        // }
        //   printf("    [%d] (%.6f, %.6f)\n", 0, temp[0].x, temp[0].y);
        //   printf("    [%d] (%.6f, %.6f)\n", 0, temp[0].x, temp[0].y);





        // threadLogger(printBuffer);
        
        
        // PROFILE_END2(mtd, "mtd and cfar");


        // cuFloatComplex* h_out = (cuFloatComplex*) malloc(numElements* sizeof(cuFloatComplex));
        // cudaMemcpy(h_out,inputdata_2_2 , numElements* sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
        // WriteMatlabBin(inputPath1,  h_out,  rows, cols);  
        // free(h_out);
  

// #if 0
/*-------------------------------------------------cfar  -------------------------------------------------*/
        // PROFILE_START(cfar);

        launch_ca_cfar(inputdata_1_1,d_cfar_out_1_1,inputdata_1_2,d_cfar_out_1_2, rows, cols , guard_rows, guard_cols, train_rows, train_cols, threshold_scale);
        launch_ca_cfar(inputdata_2_1,d_cfar_out_2_1,inputdata_2_2,d_cfar_out_2_2, rows, cols , guard_rows, guard_cols, train_rows, train_cols, threshold_scale);
        // launch_ca_cfar(d_SVDout_3_1,d_cfar_out_3_1,d_SVDout_3_1,d_cfar_out_3_2, rows, cols , guard_rows, guard_cols, train_rows, train_cols, threshold_scale);
        // launch_ca_cfar(d_SVDout_4_1,d_cfar_out_4_1,d_SVDout_4_1,d_cfar_out_4_2, rows, cols , guard_rows, guard_cols, train_rows, train_cols, threshold_scale);
        // launch_ca_cfar(d_SVDout_5_1,d_cfar_out_5_1,d_SVDout_5_1,d_cfar_out_5_2, rows, cols , guard_rows, guard_cols, train_rows, train_cols, threshold_scale);

        // PROFILE_END2(cfar, "cfar");
        // cuFloatComplex* temp = (cuFloatComplex*) malloc(sizeof(cuFloatComplex) * 128 * 2048);
        // cudaMemcpy(temp, d_cfar_out_1_1, sizeof(cuFloatComplex) * 128 * 2048, cudaMemcpyDeviceToHost);
        // sprintf(printBuffer, "cfar : \n");
        // int number = 0; 
        // for(int i = 0; i < numElements; i++){ 
        //     if( temp[i].x != 0 && temp[i].y != 0){
        //         number ++;
        //         if (number == 60) break;
        //         sprintf(printBuffer + strlen(printBuffer), " row = %d, col = %d,  val = %f + j%f \n", i/2048, i%2048, temp[i].x, temp[i].y);
        //     }
        // }
        // threadLogger(printBuffer);
        // free(temp);
/*-------------------------------------------------结果处理  -------------------------------------------------*/

        // PROFILE_START(out);
        PROFILE_START(copy);
        cudaMemcpyAsync(h_cfar_out_1_1, d_cfar_out_1_1, numElements*sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
        cudaMemcpyAsync(h_cfar_out_2_1, d_cfar_out_2_1, numElements*sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
        // cudaMemcpyAsync(h_cfar_out_3_1, d_cfar_out_3_1, numElements*sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
        // cudaMemcpyAsync(h_cfar_out_4_1, d_cfar_out_4_1, numElements*sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
        // cudaMemcpyAsync(h_cfar_out_5_1, d_cfar_out_5_1, numElements*sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);


        cudaMemcpyAsync(h_cfar_out_1_2, d_cfar_out_1_2, numElements*sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
        cudaMemcpyAsync(h_cfar_out_2_2, d_cfar_out_2_2, numElements*sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);



 

        // cudaMemcpyAsync(h_cfar_out_3_2, d_cfar_out_3_2, numElements*sizeof(float), cudaMemcpyDeviceToHost);
        // cudaMemcpyAsync(h_cfar_out_4_2, d_cfar_out_4_2, numElements*sizeof(float), cudaMemcpyDeviceToHost);
        // cudaMemcpyAsync(h_cfar_out_5_2, d_cfar_out_5_2, numElements*sizeof(float), cudaMemcpyDeviceToHost);

        // cudaMemcpyAsync(h_angle_out_1_1, d_angle_out_1_1, numElements*sizeof(float), cudaMemcpyDeviceToHost);
        // cudaMemcpyAsync(h_angle_out_2_1, d_angle_out_2_1, numElements*sizeof(float), cudaMemcpyDeviceToHost);
        // cudaMemcpyAsync(h_angle_out_3_1, d_angle_out_3_1, numElements*sizeof(float), cudaMemcpyDeviceToHost);
        // cudaMemcpyAsync(h_angle_out_4_1, d_angle_out_4_1, numElements*sizeof(float), cudaMemcpyDeviceToHost);
        // cudaMemcpyAsync(h_angle_out_5_1, d_angle_out_5_1, numElements*sizeof(float), cudaMemcpyDeviceToHost);

        // cudaMemcpyAsync(h_angle_out_1_2, d_angle_out_1_2, numElements*sizeof(float), cudaMemcpyDeviceToHost);
        // cudaMemcpyAsync(h_angle_out_2_2, d_angle_out_2_2, numElements*sizeof(float), cudaMemcpyDeviceToHost);
        // cudaMemcpyAsync(h_angle_out_3_2, d_angle_out_3_2, numElements*sizeof(float), cudaMemcpyDeviceToHost);
        // cudaMemcpyAsync(h_angle_out_4_2, d_angle_out_4_2, numElements*sizeof(float), cudaMemcpyDeviceToHost);
        // cudaMemcpyAsync(h_angle_out_5_2, d_angle_out_5_2, numElements*sizeof(float), cudaMemcpyDeviceToHost);

        PROFILE_END2(copy,"copy");
        //cpu任务  多线程回送
        RSVDProcessPackBlock* processPackBlock;
        processPackBlock = (RSVDProcessPackBlock*) process_pack_pool -> pop();

        // auto task_resend_1 = pool.submit([h_cfar_out_1_1,h_cfar_out_1_2, h_angle_out_1_1, h_angle_out_1_2, h_cfar_out_2_1, h_cfar_out_2_2, numElements, parseOutputMode, aerialAzimuthAngle, target_max, processPackBlock, process_pack_queue, rows, cols, distance_resolution, velocity_resolution]() {//要用到的变量全部弄进去

        //     U08 count = 0;
        //     for(int i = 0; i < numElements; i++){
        //         if( abs(h_cfar_out_1_1[i].x) > 100 && abs(h_cfar_out_1_1[i].y) > 100  && i% rows !=0 ){
        //             if (count == target_max) break;
        //             float cfar_power = std::pow(h_cfar_out_1_1[i].x, 2) + std::pow(h_cfar_out_1_1[i].y, 2);
        //             processPackBlock -> targetDistanceInfo[0][count] = i / rows ;
        //             processPackBlock -> targetSpeedInfo[0][count] = i % rows ;

        //             // processPackBlock -> targetOrientCentroidAngle[0][count] = h_angle_out_1_1[i];
        //             processPackBlock -> targetSNR[0][count] = 10 * std::log10(cfar_power) ;
        //             processPackBlock -> targetEnergyExp[0][count] = (static_cast<U32>(cfar_power) >> 16);
                    
        //             processPackBlock -> targetSumChannelDataI[0][count] =abs( (h_cfar_out_1_1 + i)->x);
        //             processPackBlock -> targetSumChannelDataQ[0][count] = abs((h_cfar_out_1_1 + i)->y);

        //             // processPackBlock -> targetPitchChannel2DataI[0][count] = (h_cfar_out_2_1 + i)->x;
        //             // processPackBlock -> targetPitchChannel2DataQ[0][count] = (h_cfar_out_2_1 + i)->y;

        //             // processPackBlock -> targetPitchChannel1DataI[0][count] = 0;
        //             // processPackBlock -> targetPitchChannel1DataQ[0][count] = 0;
        //             // printf("1-1 ---------------%d-------------------------%d,(%f,%f)(%d,%d)\n",count,i,h_cfar_out_1_1[i].x,h_cfar_out_1_1[i].y,i % rows,i / rows);
        //             // printf("1-1 cfarpower: %f ,SNR:%f\n",cfar_power,processPackBlock -> targetSNR[0][count]);
        //             // printf("1-1 exp:%f\n",processPackBlock -> targetEnergyExp[0][count]);
        //             // printf("1-2DataI:%f,DataQ:%f\n",(h_cfar_out_1_1 + i)->x,(h_cfar_out_1_1 + i)->y);
        //             count++;


        //         }

        //     }
        //     processPackBlock -> processOutputTargetCount[0] = count;
        //     processPackBlock -> aerialAzimuthAngle[0][0] = aerialAzimuthAngle[0];
        //     processPackBlock -> aerialAzimuthAngle[0][1] = aerialAzimuthAngle[1];
        //     processPackBlock -> processOutputMode[0] = (0x12 + parseOutputMode * 2);
        //     // threadLogger("[Process_Thread]: processOutputTargetCount[0]=[%d]\n", count);


        //     count = 0;
        //     for(int i = 0; i < numElements; i++){
        //         if(abs(h_cfar_out_1_2[i].x) > 100 && abs(h_cfar_out_1_2[i].y) > 100 && i% rows !=0){
        //             //第一个波束远
        //             if (count == target_max) break;
        //             processPackBlock -> targetDistanceInfo[1][count] = i / rows ;
        //             processPackBlock -> targetSpeedInfo[1][count] = i % rows;
                    

        //             // processPackBlock -> targetOrientCentroidAngle[1][count] = h_angle_out_1_2[i];

        //             float cfar_power = std::pow(h_cfar_out_1_2[i].x, 2) + std::pow(h_cfar_out_1_2[i].y, 2);
        //             processPackBlock -> targetSNR[1][count] = std::log10(cfar_power) ;
        //             processPackBlock -> targetEnergyExp[1][count] = (static_cast<U32>(cfar_power) >> 16);

        //             processPackBlock -> targetSumChannelDataI[1][count] = abs((h_cfar_out_1_2 + i)->x);
        //             processPackBlock -> targetSumChannelDataQ[1][count] = abs((h_cfar_out_1_2 + i)->y);
        //             // processPackBlock -> targetPitchChannel2DataI[1][count] = (h_cfar_out_2_2 + i)->x;
        //             // processPackBlock -> targetPitchChannel2DataQ[1][count] = (h_cfar_out_2_2 + i)->y;
        //             // processPackBlock -> targetPitchChannel1DataI[1][count] = 0;
        //             // processPackBlock -> targetPitchChannel1DataQ[1][count] = 0;
                    
        //             // printf("1-2-------------- %d--------------------------%d,(%f,%f)(%d,%d)\n",count,i,h_cfar_out_1_2[i].x,h_cfar_out_1_2[i].y,i % rows,i / rows);
        //             // printf("1-2 cfarpower: %f ,SNR:%f\n",cfar_power,processPackBlock -> targetSNR[1][count]);
        //             // printf("1-2 exp:%f\n",processPackBlock -> targetEnergyExp[1][count]);
        //             // printf("1-2DataI:%f,DataQ:%f\n",(h_cfar_out_1_2 + i)->x,(h_cfar_out_1_2 + i)->y);
        //             count++;

        //         }
        //     }
        //     processPackBlock -> processOutputTargetCount[1] = count;
        //     processPackBlock -> aerialAzimuthAngle[1][0] = aerialAzimuthAngle[0];
        //     processPackBlock -> aerialAzimuthAngle[1][1] = aerialAzimuthAngle[1];
        //     processPackBlock -> processOutputMode[1] = (0x12 + parseOutputMode * 2 + 1);
        //     // threadLogger("[Process_Thread]: processOutputTargetCount[1]=[%d]\n", count);
        // });

        auto task_resend_2 = pool.submit([h_cfar_out_2_1, h_cfar_out_2_2, h_angle_out_2_1, h_angle_out_2_2, h_cfar_out_1_1, h_cfar_out_1_2, h_cfar_out_3_1, h_cfar_out_3_2, numElements, parseOutputMode, aerialAzimuthAngle, target_max, process_pack_queue, processPackBlock,  rows, cols, distance_resolution, velocity_resolution]() {
            U08 count = 0;
            // count = 0;
            for(int i = 0; i < numElements; i++){
                if( abs(h_cfar_out_2_1[i].x) > 100 && abs( h_cfar_out_2_1[i].y) > 100 && i% rows !=0){
                    if (count == target_max) break;
                    processPackBlock -> targetDistanceInfo[2][count] = i / rows ;
                    processPackBlock -> targetSpeedInfo[2][count] = i % rows ;
                    // processPackBlock -> targetOrientCentroidAngle[2][count] = h_angle_out_2_1[i];

                    
                    float cfar_power =  std::pow(h_cfar_out_2_1[i].x, 2) + std::pow(h_cfar_out_2_1[i].y, 2);
                    processPackBlock -> targetSNR[2][count] = std::log10(cfar_power) ;
                    processPackBlock -> targetEnergyExp[2][count] = static_cast<U32>(cfar_power) >> 16;//可能为负无穷

                    processPackBlock -> targetSumChannelDataI[2][count] = abs((h_cfar_out_2_1 + i)->x);
                    processPackBlock -> targetSumChannelDataQ[2][count] = abs((h_cfar_out_2_1 + i)->y);
                    // processPackBlock -> targetPitchChannel1DataI[2][count] = (h_cfar_out_1_1 + i)->x;
                    // processPackBlock -> targetPitchChannel1DataQ[2][count] = (h_cfar_out_1_1 + i)->y;
                    // processPackBlock -> targetPitchChannel2DataI[2][count] = (h_cfar_out_3_1 + i)->x;
                    // processPackBlock -> targetPitchChannel2DataQ[2][count] = (h_cfar_out_3_1 + i)->y;

                    // printf("2-1---------------%d-------------------------%d,(%f,%f)(%d,%d)\n",count,i,h_cfar_out_2_1[i].x,h_cfar_out_2_1[i].y,i % rows,i / rows);
                    // printf("2-1 cfarpower: %f ,SNR:%f\n",cfar_power,processPackBlock -> targetSNR[2][count]);
                    // printf("2-1 exp:%f\n",processPackBlock -> targetEnergyExp[2][count]);
                    // printf("2-1DataI:%f,DataQ:%f\n",(h_cfar_out_2_1 + i)->x,(h_cfar_out_2_1 + i)->y);


                    count++;

                }

            }
            processPackBlock -> processOutputTargetCount[2] = count;
            processPackBlock -> aerialAzimuthAngle[2][0] = aerialAzimuthAngle[0];
            processPackBlock -> aerialAzimuthAngle[2][1] = aerialAzimuthAngle[1];
            processPackBlock -> processOutputMode[2] = (0x12 + parseOutputMode * 2);
            // threadLogger("[Process_Thread]: processOutputTargetCount[2]=[%d]\n", count);

            count = 0;
            for(int i = 0; i < numElements; i++){
                if(abs(h_cfar_out_2_2[i].x) > 100 && abs(h_cfar_out_2_2[i].y) > 100 && i% rows !=0){
                    //第一个波束远
                    if (count == target_max) break;
                    //printf("2-2----------------------------------------%d,(%f,%f)\n",i,h_cfar_out_2_2[i].x,h_cfar_out_2_2[i].y);

                    processPackBlock -> targetDistanceInfo[3][count] = i / rows;
                    processPackBlock -> targetSpeedInfo[3][count] = i % rows;

        
                    // processPackBlock -> targetOrientCentroidAngle[3][count] = h_angle_out_2_2[i];

                    float cfar_power =  std::pow(h_cfar_out_2_2[i].x, 2) + std::pow(h_cfar_out_2_2[i].y, 2);
                    processPackBlock -> targetSNR[3][count] = std::log10(cfar_power) ;
                    processPackBlock -> targetEnergyExp[3][count] = static_cast<U32>(cfar_power) >> 16 +1;

                    processPackBlock -> targetSumChannelDataI[3][count] = abs((h_cfar_out_2_2 + i)->x);
                    processPackBlock -> targetSumChannelDataQ[3][count] = abs((h_cfar_out_2_2 + i)->y);
                    // processPackBlock -> targetPitchChannel1DataI[3][count] = (h_cfar_out_1_2 + i)->x;
                    // processPackBlock -> targetPitchChannel1DataQ[3][count] = (h_cfar_out_1_2 + i)->y;
                    // processPackBlock -> targetPitchChannel2DataI[3][count] = (h_cfar_out_3_2 + i)->x;
                    // processPackBlock -> targetPitchChannel2DataQ[3][count] = (h_cfar_out_3_2 + i)->y;

                    //printf("2-2-------------- %d--------------------------%d,(%f,%f)(%d,%d)\n",count,i,h_cfar_out_2_2[i].x,h_cfar_out_2_2[i].y,i % rows,i / rows);

                    
                    count++;
                    //threadLogger("3 : I_value: %f, Q_value: %f\n", (h_cfar_out_2_2 + i)->x, (h_cfar_out_2_2 + i)->y);

                }
            }
            processPackBlock -> processOutputTargetCount[3] = count;
            processPackBlock -> aerialAzimuthAngle[3][0] = aerialAzimuthAngle[0];
            processPackBlock -> aerialAzimuthAngle[3][1] = aerialAzimuthAngle[1];
            processPackBlock -> processOutputMode[3] = (0x12 + parseOutputMode * 2 + 1);
            // threadLogger("[Process_Thread]: processOutputTargetCount[3]=[%d]\n", count);
        });

         auto task_resend_3 = pool.submit([h_cfar_out_3_1, h_cfar_out_3_2, h_angle_out_3_1, h_angle_out_3_2, h_cfar_out_2_1, h_cfar_out_2_2, h_cfar_out_4_1, h_cfar_out_4_2, numElements, parseOutputMode, aerialAzimuthAngle, target_max, process_pack_queue, processPackBlock, rows, cols, distance_resolution, velocity_resolution]() {
             U08 count = 0;
             for(int i = 0; i < numElements; i++){
                 if( abs(h_cfar_out_3_1[i].x) > 1 && abs(h_cfar_out_3_1[i].y) > 1 != 0 && i% rows !=0 ){
                     if (count == target_max) break;
                     processPackBlock -> targetDistanceInfo[4][count] = i / rows ;
                     processPackBlock -> targetSpeedInfo[4][count] = i % rows ;
        //             processPackBlock -> targetOrientCentroidAngle[4][count] = h_angle_out_3_1[i];

                    float cfar_power =  std::pow(h_cfar_out_3_1[i].x, 2) + std::pow(h_cfar_out_3_1[i].y, 2);
                    processPackBlock -> targetSNR[4][count] = std::log10(cfar_power);
                    processPackBlock -> targetEnergyExp[4][count] = static_cast<U32>(cfar_power) >> 16;

                     //processPackBlock -> targetPitchChannel1DataI[4][count] = (h_cfar_out_2_1 + i)->x;
                     //processPackBlock -> targetPitchChannel1DataQ[4][count] = (h_cfar_out_2_1 + i)->y;
                    processPackBlock -> targetSumChannelDataI[4][count] =abs( (h_cfar_out_3_1 + i)->x);
                    processPackBlock -> targetSumChannelDataQ[4][count] = abs((h_cfar_out_3_1 + i)->y);
        //             processPackBlock -> targetPitchChannel2DataI[4][count] = (h_cfar_out_4_1 + i)->x;
        //             processPackBlock -> targetPitchChannel2DataQ[4][count] = (h_cfar_out_4_1 + i)->y;
                    printf("3-1-------------- %d--------------------------%d,(%f,%f)(%d,%d)\n",count,i,h_cfar_out_3_1[i].x,h_cfar_out_3_1[i].y,i % rows,i / rows);


                     count++;
                 }

            }
            processPackBlock -> processOutputTargetCount[4] = count;
            processPackBlock -> aerialAzimuthAngle[4][0] = aerialAzimuthAngle[0];
            processPackBlock -> aerialAzimuthAngle[4][1] = aerialAzimuthAngle[1];
            processPackBlock -> processOutputMode[4] = (0x12 + parseOutputMode * 2);

             count = 0;
             for(int i = 0; i < numElements; i++){
                if( abs(h_cfar_out_3_2[i].x) > 100 && abs(h_cfar_out_3_2[i].y) > 100 != 0 && i% rows !=0 ){

        //             //第一个波束远
                    if (count == target_max) break;
                    processPackBlock -> targetDistanceInfo[5][count] = i / rows ;
                    processPackBlock -> targetSpeedInfo[5][count] = i % rows ;
        //             processPackBlock -> targetOrientCentroidAngle[5][count] = h_angle_out_3_2[i];

                    float cfar_power =  std::pow(h_cfar_out_3_2[i].x, 2) + std::pow(h_cfar_out_3_2[i].y, 2);
                    processPackBlock -> targetSNR[5][count] = std::log10(cfar_power) - 10;
                    processPackBlock -> targetEnergyExp[5][count] = static_cast<U32>(cfar_power) >> 16;

        //             processPackBlock -> targetPitchChannel1DataI[5][count] = (h_cfar_out_2_2 + i)->x;
        //             processPackBlock -> targetPitchChannel1DataQ[5][count] = (h_cfar_out_2_2 + i)->y;
                    processPackBlock -> targetSumChannelDataI[5][count] = abs((h_cfar_out_3_2 + i)->x);
                    processPackBlock -> targetSumChannelDataQ[5][count] = abs((h_cfar_out_3_2 + i)->y);
        //             processPackBlock -> targetPitchChannel2DataI[5][count] = (h_cfar_out_4_2)->x;
        //             processPackBlock -> targetPitchChannel2DataQ[5][count] = (h_cfar_out_4_2)->y;

                    count++;
                }
            }
            processPackBlock -> processOutputTargetCount[5] = count;
            processPackBlock -> aerialAzimuthAngle[5][0] = aerialAzimuthAngle[0];
            processPackBlock -> aerialAzimuthAngle[5][1] = aerialAzimuthAngle[1];
            processPackBlock -> processOutputMode[5] = (0x12 + parseOutputMode * 2+1);

        });

        // auto task_resend_4 = pool.submit([h_cfar_out_4_1, h_cfar_out_4_2, h_angle_out_4_1, h_angle_out_4_2, h_cfar_out_3_1, h_cfar_out_3_2, h_cfar_out_5_1, h_cfar_out_5_2, numElements, parseOutputMode,aerialAzimuthAngle, target_max, process_pack_queue, processPackBlock, rows, cols, distance_resolution, velocity_resolution]() {
        //     U08 count = 0;
        //     for(int i = 0; i < numElements; i++){
        //         if( h_cfar_out_4_1[i].x != 0 && h_cfar_out_4_1[i].y != 0 ){
        //             if (count == target_max) break;
        //             processPackBlock -> targetDistanceInfo[6][count] = i % rows * distance_resolution;
        //             processPackBlock -> targetSpeedInfo[6][count] = i / rows * velocity_resolution;
        //             processPackBlock -> targetOrientCentroidAngle[6][count] = h_angle_out_4_1[i];

        //             float cfar_power =  std::pow(h_cfar_out_4_1[i].x, 2) + std::pow(h_cfar_out_4_1[i].y, 2);
        //             processPackBlock -> targetSNR[6][count] = std::log10(cfar_power) - 10;
        //             processPackBlock -> targetEnergyExp[6][count] = static_cast<U32>(cfar_power) >> 16;

        //             processPackBlock -> targetPitchChannel1DataI[6][count] = (h_cfar_out_3_1 + i)->x;
        //             processPackBlock -> targetPitchChannel1DataQ[6][count] = (h_cfar_out_3_1 + i)->y;
        //             processPackBlock -> targetSumChannelDataI[6][count] = (h_cfar_out_4_1 + i)->x;
        //             processPackBlock -> targetSumChannelDataQ[6][count] = (h_cfar_out_4_1 + i)->y;
        //             processPackBlock -> targetPitchChannel2DataI[6][count] = (h_cfar_out_5_1 + i)->x;
        //             processPackBlock -> targetPitchChannel2DataQ[6][count] = (h_cfar_out_5_1 + i)->y;

        //             count++;
        //         }

        //     }
        //     processPackBlock -> processOutputTargetCount[6] = count;
        //     processPackBlock -> aerialAzimuthAngle[6][0] = aerialAzimuthAngle[0];
        //     processPackBlock -> aerialAzimuthAngle[6][1] = aerialAzimuthAngle[1];
        //     processPackBlock -> processOutputMode[6] = parseOutputMode * 2;

        //     count = 0;
        //     for(int i = 0; i < numElements; i++){
        //         if(h_cfar_out_4_2[i].x != 0 && h_cfar_out_4_2[i].y != 0){
        //             //第一个波束远
        //             if (count == target_max) break;
        //             processPackBlock -> targetDistanceInfo[7][count] = i % rows * distance_resolution;
        //             processPackBlock -> targetSpeedInfo[7][count] = i / rows * velocity_resolution;
        //             processPackBlock -> targetOrientCentroidAngle[7][count] = h_angle_out_4_2[i];

        //             float cfar_power =  std::pow(h_cfar_out_4_2[i].x, 2) + std::pow(h_cfar_out_4_2[i].y, 2);
        //             processPackBlock -> targetSNR[7][count] = std::log10(cfar_power) - 10;
        //             processPackBlock -> targetEnergyExp[7][count] = static_cast<U32>(cfar_power) >> 16;

        //             processPackBlock -> targetPitchChannel1DataI[7][count] = (h_cfar_out_3_2 + i)->x;
        //             processPackBlock -> targetPitchChannel1DataQ[7][count] = (h_cfar_out_3_2 + i)->y;
        //             processPackBlock -> targetSumChannelDataI[7][count] = (h_cfar_out_4_2 + i)->x;
        //             processPackBlock -> targetSumChannelDataQ[7][count] = (h_cfar_out_4_2 + i)->y;
        //             processPackBlock -> targetPitchChannel2DataI[7][count] = (h_cfar_out_5_2 + i)->x;
        //             processPackBlock -> targetPitchChannel2DataQ[7][count] = (h_cfar_out_5_2 + i)->y;

        //             count++;
        //         }
        //     }
        //     processPackBlock -> processOutputTargetCount[7] = count;
        //     processPackBlock -> aerialAzimuthAngle[7][0] = aerialAzimuthAngle[0];
        //     processPackBlock -> aerialAzimuthAngle[7][1] = aerialAzimuthAngle[1];
        //     processPackBlock -> processOutputMode[7] = parseOutputMode * 2 + 1;

        // });

        // auto task_resend_5 = pool.submit([h_cfar_out_5_1, h_cfar_out_5_2, h_angle_out_5_1, h_angle_out_5_2, h_cfar_out_4_1, h_cfar_out_4_2, numElements, parseOutputMode, aerialAzimuthAngle, target_max, process_pack_queue, processPackBlock, rows, cols, distance_resolution, velocity_resolution]() {

        //     U08 count = 0;
        //     for(int i = 0; i < numElements; i++){
        //         if( h_cfar_out_5_1[i].x != 0 && h_cfar_out_5_1[i].y != 0 ){
        //             if (count == target_max) break;
        //             processPackBlock -> targetDistanceInfo[8][count] = i % rows * distance_resolution;
        //             processPackBlock -> targetSpeedInfo[8][count] = i / rows * velocity_resolution;
        //             processPackBlock -> targetOrientCentroidAngle[8][count] = h_angle_out_5_1[i];

                    
        //             float cfar_power =  std::pow(h_cfar_out_5_1[i].x, 2) + std::pow(h_cfar_out_5_1[i].y, 2);
        //             processPackBlock -> targetSNR[8][count] = std::log10(cfar_power) - 10;
        //             processPackBlock -> targetEnergyExp[8][count] = static_cast<U32>(cfar_power) >> 16;

        //             processPackBlock -> targetPitchChannel1DataI[8][count] = (h_cfar_out_4_1 + i)->x;
        //             processPackBlock -> targetPitchChannel1DataQ[8][count] = (h_cfar_out_4_1 + i)->y;
        //             processPackBlock -> targetSumChannelDataI[8][count] = (h_cfar_out_5_1 + i)->x;
        //             processPackBlock -> targetSumChannelDataQ[8][count] = (h_cfar_out_5_1 + i)->y;
        //             processPackBlock -> targetPitchChannel2DataI[8][count] = 0;
        //             processPackBlock -> targetPitchChannel2DataQ[8][count] = 0;
                   
        //             count++;
        //         }

        //     }
        //     processPackBlock -> processOutputTargetCount[8] = count;
        //     processPackBlock -> aerialAzimuthAngle[8][0] = aerialAzimuthAngle[0];
        //     processPackBlock -> aerialAzimuthAngle[8][1] = aerialAzimuthAngle[1];
        //     processPackBlock -> processOutputMode[8] = parseOutputMode * 2;

        //     count = 0;
        //     for(int i = 0; i < numElements; i++){
        //         if( h_cfar_out_5_2[i].x != 0 && h_cfar_out_5_2[i].y != 0 ){
        //             //第一个波束远
        //             if (count == target_max) break;
        //             processPackBlock -> targetDistanceInfo[9][count] = i % rows * distance_resolution;
        //             processPackBlock -> targetSpeedInfo[9][count] = i / rows * velocity_resolution;
        //             processPackBlock -> targetOrientCentroidAngle[9][count] = h_angle_out_5_2[i];

        //             float cfar_power =  std::pow(h_cfar_out_5_2[i].x, 2) + std::pow(h_cfar_out_5_2[i].y, 2);
        //             processPackBlock -> targetSNR[9][count] = std::log10(cfar_power) - 10;
        //             processPackBlock -> targetEnergyExp[9][count] = static_cast<U32>(cfar_power) >> 16;

        //             processPackBlock -> targetPitchChannel1DataI[9][count] = (h_cfar_out_4_2 + i)->x;
        //             processPackBlock -> targetPitchChannel1DataQ[9][count] = (h_cfar_out_4_2 + i)->y;
        //             processPackBlock -> targetSumChannelDataI[9][count] = (h_cfar_out_5_2 + i)->x;
        //             processPackBlock -> targetSumChannelDataQ[9][count] = (h_cfar_out_5_2 + i)->y;
        //             processPackBlock -> targetPitchChannel2DataI[9][count] = 0;
        //             processPackBlock -> targetPitchChannel2DataQ[9][count] = 0;

        //             count++;
        //         }
        //     }
        //     processPackBlock -> processOutputTargetCount[9] = count;
        //     processPackBlock -> aerialAzimuthAngle[9][0] = aerialAzimuthAngle[0];
        //     processPackBlock -> aerialAzimuthAngle[9][1] = aerialAzimuthAngle[1];
        //     processPackBlock -> processOutputMode[9] = parseOutputMode * 2 + 1;

        // });

        // task_resend_1.wait();
        // task_resend_2.wait();
        // task_resend_3.wait();
        // task_resend_4.wait();
        // task_resend_5.wait();

        for( int i = 0; i < 2 * (BEAM_COUNT - 3); i++ ){
            if( i >= 2 ){
                memcpy(processPackBlock -> targetPitchChannel1DataI[i], processPackBlock ->targetSumChannelDataI[i-2], sizeof(float) * MAX_TARGET );
                memcpy(processPackBlock -> targetPitchChannel1DataQ[i], processPackBlock ->targetSumChannelDataQ[i-2], sizeof(float) * MAX_TARGET );
            }
            if( i < 2 * (BEAM_COUNT - 3) - 2 ){
                memcpy(processPackBlock -> targetPitchChannel2DataI[i], processPackBlock ->targetSumChannelDataI[i+2], sizeof(float) * MAX_TARGET );
                memcpy(processPackBlock -> targetPitchChannel2DataQ[i], processPackBlock ->targetSumChannelDataQ[i+2], sizeof(float) * MAX_TARGET );
            }
        }


        process_pack_queue -> push(processPackBlock);
        // process_pack_pool -> push(processPackBlock);

        // PROFILE_END2(out, "out");

        
        // threadLogger("%d end\n", threadId);
        // sprintf(printBuffer, "processCost[%d][%lld]", threadId, countProcess);
        sprintf(printBuffer, "[Process_Thread]: processCost[%lld]", countProcess);
        PROFILE_END2(process_start, printBuffer);
        // PROFILE_END2(process_start, "processCost");
        countProcess++;     

#endif


    }

    // while(!parse_process_queue->isEmpty()){
    //     parse_process_pool -> push(parse_process_queue -> pop());
    // }
    if(parse_process_queue -> isEmpty()){
        parse_process_queue -> push(parse_process_pool -> pop());
    } else if(parse_process_pool -> isEmpty()){
        parse_process_pool -> push(parse_process_queue -> pop());
    }
    if(process_pack_queue -> isEmpty()){
        process_pack_queue -> push(process_pack_pool -> pop());
    } else if(process_pack_pool -> isEmpty()){
        process_pack_pool -> push(process_pack_queue -> pop());
    }

//************************************************************资源释放************************************************************/

    //free(temp);


    cudaFreeHost(d_input_data1);
    cudaFreeHost(d_input_data2);
    cudaFreeHost(d_input_data3);
    cudaFreeHost(d_input_data4);
    cudaFreeHost(d_input_data5);

    cudaFree(inputdata_1_1);
    cudaFree(inputdata_2_1);
    cudaFree(inputdata_2_1);
    cudaFree(inputdata_2_1);
    cudaFree(inputdata_2_1);
    cudaFree(inputdata_1_2);
    cudaFree(inputdata_2_2);
    cudaFree(inputdata_3_2);
    cudaFree(inputdata_4_2);
    cudaFree(inputdata_5_2);

    cudaFree(d_temp_transposed_1_1);
    cudaFree(d_temp_transposed_2_1);
    cudaFree(d_temp_transposed_3_1);
    cudaFree(d_temp_transposed_4_1);
    cudaFree(d_temp_transposed_5_1);
    cudaFree(d_temp_transposed_1_2);
    cudaFree(d_temp_transposed_2_2);
    cudaFree(d_temp_transposed_3_2);
    cudaFree(d_temp_transposed_4_2);
    cudaFree(d_temp_transposed_5_2);


    cudaFree(d_SVDout_1_1);
    cudaFree(d_SVDout_2_1);
    cudaFree(d_SVDout_3_1);
    cudaFree(d_SVDout_4_1);
    cudaFree(d_SVDout_5_1);
    cudaFree(d_SVDout_1_2);
    cudaFree(d_SVDout_2_2);
    cudaFree(d_SVDout_3_2);
    cudaFree(d_SVDout_4_2);
    cudaFree(d_SVDout_5_2);
    cudaFree(d_SVDout_1_2);

    cudaFreeHost(d_cfar_out_1_1);
    cudaFreeHost(d_cfar_out_2_1);
    cudaFreeHost(d_cfar_out_3_1);
    cudaFreeHost(d_cfar_out_4_1);
    cudaFreeHost(d_cfar_out_5_1);
    cudaFreeHost(d_cfar_out_1_2);
    cudaFreeHost(d_cfar_out_2_2);
    cudaFreeHost(d_cfar_out_3_2);
    cudaFreeHost(d_cfar_out_4_2);
    cudaFreeHost(d_cfar_out_5_2);



    cudaFree(d_angle_input_1_1);
    cudaFree(d_angle_input_2_1);
    cudaFree(d_angle_input_3_1);
    cudaFree(d_angle_input_4_1);
    cudaFree(d_angle_input_5_1);
    cudaFree(d_angle_input_1_2);
    cudaFree(d_angle_input_2_2);
    cudaFree(d_angle_input_3_2);
    cudaFree(d_angle_input_4_2);
    cudaFree(d_angle_input_5_2);
    cudaFreeHost(d_angle_out_1_1);
    cudaFreeHost(d_angle_out_2_1);
    cudaFreeHost(d_angle_out_3_1);
    cudaFreeHost(d_angle_out_4_1);
    cudaFreeHost(d_angle_out_5_1);
    cudaFreeHost(d_angle_out_1_2);
    cudaFreeHost(d_angle_out_2_2);
    cudaFreeHost(d_angle_out_3_2);
    cudaFreeHost(d_angle_out_4_2);
    cudaFreeHost(d_angle_out_5_2);

    cudaFree(d_angle_temp_1);
    cudaFree(d_angle_temp_2);

    cudaFree(h_cfar_out_1_1);
    cudaFree(h_cfar_out_2_1);
    cudaFree(h_cfar_out_3_1);
    cudaFree(h_cfar_out_4_1);
    cudaFree(h_cfar_out_5_1);
    cudaFree(h_cfar_out_1_2);
    cudaFree(h_cfar_out_2_2);
    cudaFree(h_cfar_out_3_2);
    cudaFree(h_cfar_out_4_2);
    cudaFree(h_cfar_out_5_2);

    free(h_angle_out_1_1);
    free(h_angle_out_2_1);
    free(h_angle_out_3_1);
    free(h_angle_out_4_1);
    free(h_angle_out_5_1);
    free(h_angle_out_1_2);
    free(h_angle_out_2_2);
    free(h_angle_out_3_2);
    free(h_angle_out_4_2);
    free(h_angle_out_5_2);

    // printf("[Process_Thread]: thread[%d] shutting down...\n", threadId);
    printf("[Process_Thread]: shutting down...\n");

    return nullptr;
}


void* pack_resend_data(void* args){
    RSVDPackParams* rsvdPackParams = (RSVDPackParams*)args;
    DoubleLinkedQueue* process_pack_pool = rsvdPackParams -> process_pack_pool;
    // DoubleLinkedQueue* process_pack_queue[BEAM_COUNT];
    // for(int i = 0; i < BEAM_COUNT; i++){
    //     process_pack_queue[i] = rsvdPackParams -> process_pack_queue[i];
    // }
    DoubleLinkedQueue* process_pack_queue = rsvdPackParams -> process_pack_queue;
    CommonStatusContrller* status = rsvdPackParams -> statusController;
    UDPConfig* config = rsvdPackParams -> udpConfig;
    std::atomic<bool>* terminate = rsvdPackParams -> terminate;

    int sockfd;
    struct sockaddr_in target_addr;

    // Create socket
    if ((sockfd = socket(AF_INET, SOCK_DGRAM, 0)) < 0) {
        perror("Socket creation failed");
        return nullptr;
    }

    // Set up server address
    memset(&target_addr, 0, sizeof(target_addr));
    target_addr.sin_family = AF_INET;
    target_addr.sin_port = htons(config->target_port);
    target_addr.sin_addr.s_addr = inet_addr(config->target_ip);

    // Bind local port
    struct sockaddr_in local_addr;
    memset(&local_addr, 0, sizeof(local_addr));
    local_addr.sin_family = AF_INET;
    local_addr.sin_port = htons(config->local_port);
    local_addr.sin_addr.s_addr = INADDR_ANY;

    if (bind(sockfd, (struct sockaddr*)&local_addr, sizeof(local_addr)) < 0) {
        perror("Bind failed");
        close(sockfd);
        return nullptr;
    }

    // 发送数据
    RSVDResendPecket1 packet1;
    U16 packetLen1 = 0;
    RSVDResendPecket2 packet2;
    U16 packetLen2 = 0;
    U16 resendCount = 1;

    U08 targetNum = 0;
    U08 radarWorkMode = 1;

    U16 FreeTime = 0;
    auto ResendStart = std::chrono::high_resolution_clock::now();

    // udp发送
    ssize_t sentBytes = 0;

    while (!terminate->load()) {

        RSVDProcessPackBlock* processPackBlock = (RSVDProcessPackBlock*) process_pack_queue -> pop();

        // 20250524: 适配2个波束的情况
        for(int num = 0; num < (BEAM_COUNT - 3) * 2; num++){
        // for(int num = 0; num < BEAM_COUNT * 2; num++){
            targetNum = processPackBlock -> processOutputTargetCount[num];
            
            // threadLogger("[Resend_Thread]: get [%d] target points[%ld]...\n", targetNum, resendCount);
            // printf("[Resend_Thread]: get [%d] target points[%ld]...\n", targetNum, resendCount);
            // 填充数据
            memset(&packet1, 0, sizeof(packet1));
            if(targetNum > SPLIT_PACKET_NUM){
                memset(&packet2, 0, sizeof(packet2));
            }
            for(int i = 0; i < 6; i++){
                packet1.destAddress[i] = 0xFF;
            }
            packet1.srcAddress[0] = 0x5A;
            packet1.srcAddress[1] = 0x5A;
            packet1.srcAddress[2] = 0x00;
            packet1.srcAddress[3] = 0x08;
            packet1.srcAddress[4] = 0x06;
            packet1.srcAddress[5] = 0x06;
            packet1.dataLenPacketType[0] = 0x35;
            packet1.dataLenPacketType[1] = 0x05;
            packet1.aerialAzimuthAngle[0] = processPackBlock -> aerialAzimuthAngle[num][0];
            packet1.aerialAzimuthAngle[1] = processPackBlock -> aerialAzimuthAngle[num][1];
    
            packet1.aerialPitchAngle = BEAM_NUM[num / 2];
            packet1.surfaceNum = 0x00;
            packet1.targetNum = targetNum;
            packet1.radarWorkMode = processPackBlock->processOutputMode[num];

            packet1.turnSpeed[0] = processPackBlock -> aerialAzimuthAngle[num][0];
            packet1.turnSpeed[1] = processPackBlock -> aerialAzimuthAngle[num][1];

            packet1.turnTableSpeed[0] = (9000 >> 8) & 0xFF;
            packet1.turnTableSpeed[1] = 9000 & 0xFF;


            packet1.fpgaTemperature[0] = 0x10;
            packet1.fpgaTemperature[1] = 0x11;
            packet1.gpuTemperature[0] = 0x12;
            packet1.gpuTemperature[1] = 0x13;

            packet1.resendCount[0] = (resendCount >> 8) & 0xFF;
            packet1.resendCount[1] = resendCount & 0xFF;

            auto ResendLastTime = ResendStart;
            ResendStart = std::chrono::high_resolution_clock::now();
            auto ResendDuration = std::chrono::duration_cast<std::chrono::milliseconds>(ResendStart - ResendLastTime);
            packet1.freeTime[0] = ( static_cast<U16>(ResendDuration.count() * 5) >> 8 ) & 0xFF;
            packet1.freeTime[1] = ( static_cast<U16>(ResendDuration.count() * 5) ) & 0xFF;

            // 目标数<=32，只需要发1包
            if(targetNum <= SPLIT_PACKET_NUM) {
                for(int i = 0; i < targetNum; i++){
                    // 距离信息
                    packet1.targetInfo[i].targetDistanceInfo[0] = (processPackBlock -> targetDistanceInfo[num][i] >> 8) & 0xFF;
                    packet1.targetInfo[i].targetDistanceInfo[1] = (processPackBlock -> targetDistanceInfo[num][i]) & 0xFF;
                    // 角度信息
                    float int_angle;
                    float part_angle = std::modf(processPackBlock -> targetOrientCentroidAngle[num][i], &int_angle);
                    packet1.targetInfo[i].targetOrientCentroidAngle[0] = static_cast<U08>(part_angle * 256);
                    packet1.targetInfo[i].targetOrientCentroidAngle[1] = static_cast<U08>(int_angle) & 0x0F;
                    // 速度信息
                    U16 temp_speed = static_cast<U16>(processPackBlock -> targetSpeedInfo[num][i]);
                    U16 temp_snr = static_cast<U16>(processPackBlock -> targetSNR[num][i]);
                    U16 temp_energyExp = static_cast<U16>(std::log2(processPackBlock -> targetEnergyExp[num][i]));
                    packet1.targetInfo[i].speedInfoLow = temp_speed & 0xFF;
                    packet1.targetInfo[i].energyExpSpeedInfoHigh = ((temp_speed >> 8) & 0x03) + ((temp_energyExp & 0x1F) << 3);
                     // 能量信息                   
                    packet1.targetInfo[i].targetSNR[0] = (temp_snr >> 8) & 0xFF;
                    packet1.targetInfo[i].targetSNR[1] = (temp_snr) & 0xFF;
                    // I , Q 没有考虑指数溢出的问题？？？？？？？？？？？？？？？？？？？？？？？？？？？？？？？？？？？
                    S16 temp_I = static_cast<S16>(processPackBlock -> targetSumChannelDataI[num][i]);
                    S16 temp_Q = static_cast<S16>(processPackBlock -> targetSumChannelDataQ[num][i]);
                    packet1.targetInfo[i].targetSumChannelDataI[0] = (temp_I >> 8) & 0xFF;
                    packet1.targetInfo[i].targetSumChannelDataI[1] = temp_I & 0xFF;
                    packet1.targetInfo[i].targetSumChannelDataQ[0] = (temp_Q >> 8) & 0xFF;
                    packet1.targetInfo[i].targetSumChannelDataQ[1] = temp_Q & 0xFF;

                    // 相邻波束情况 没有考虑指数溢出的问题？？？？？？？？？？？？？？？？？？？？？？？？？？？？？？？？？？？
                    U16 temp1_I = static_cast<U16>(processPackBlock -> targetPitchChannel1DataI[num][i]);
                    U16 temp1_Q = static_cast<U16>(processPackBlock -> targetPitchChannel1DataQ[num][i]);
                    U16 temp2_I = static_cast<U16>(processPackBlock -> targetPitchChannel2DataI[num][i]);
                    U16 temp2_Q = static_cast<U16>(processPackBlock -> targetPitchChannel2DataQ[num][i]);
                    packet1.targetInfo[i].targetPitchChannel1DataI[0] = (temp1_I >> 8) & 0xFF;
                    packet1.targetInfo[i].targetPitchChannel1DataI[1] = temp1_I & 0xFF;
                    packet1.targetInfo[i].targetPitchChannel1DataQ[0] = (temp1_Q >> 8) & 0xFF;
                    packet1.targetInfo[i].targetPitchChannel1DataQ[1] = temp1_Q & 0xFF;

                    packet1.targetInfo[i].targetPitchChannel2DataI[0] = (temp2_I >> 8) & 0xFF;
                    packet1.targetInfo[i].targetPitchChannel2DataI[1] = temp2_I & 0xFF;      
                    packet1.targetInfo[i].targetPitchChannel2DataQ[0] = (temp2_Q >> 8) & 0xFF;
                    packet1.targetInfo[i].targetPitchChannel2DataQ[1] = temp2_Q & 0xFF; 

                    U32 cfar_power1 = static_cast<U32>(std::pow(temp1_I, 2) + std::pow(temp1_Q, 2));
                    U32 cfar_power2 = static_cast<U32>(std::pow(temp2_I, 2) + std::pow(temp2_Q, 2));
                    packet1.targetInfo[i].pitchExp1[0] = static_cast<U08>(std::log2((cfar_power1 >> 16))) & 0xF;
                    packet1.targetInfo[i].pitchExp2[0] = static_cast<U08>(std::log2((cfar_power2 >> 16))) & 0xF;         
                }
                packetLen1 = PACKET1_HAED_LEN + targetNum * sizeof(TargetInfo);
                // udp发送
                sentBytes = sendto(sockfd, &packet1, packetLen1, 0,
                                        (const struct sockaddr*)&target_addr, sizeof(target_addr));
                if (sentBytes < 0) {
                    threadLogger("[Resend_Thread]: sendto failed...\n");
                }
                resendCount++;
                // if(resendCount % 1000 == 0){
                    // threadLogger("[Resend_Thread]: sent packet1 [%d]\n", resendCount);

                // }
    
            } else {    // 否则发2包
                for(int i = 0; i < SPLIT_PACKET_NUM; i++){
                    // 距离信息
                    packet1.targetInfo[i].targetDistanceInfo[0] = (processPackBlock -> targetDistanceInfo[num][i] >> 8) & 0xFF;
                    packet1.targetInfo[i].targetDistanceInfo[1] = (processPackBlock -> targetDistanceInfo[num][i]) & 0xFF;
                    // 角度信息
                    float int_angle;
                    float part_angle = std::modf(processPackBlock -> targetOrientCentroidAngle[num][i], &int_angle);
                    packet1.targetInfo[i].targetOrientCentroidAngle[0] = static_cast<U08>(part_angle * 256);
                    packet1.targetInfo[i].targetOrientCentroidAngle[1] = static_cast<U08>(int_angle) & 0x07;
                    // 速度信息
                    U16 temp_speed = static_cast<U16>(processPackBlock -> targetSpeedInfo[num][i]);
                    U16 temp_snr = static_cast<U16>(processPackBlock -> targetSNR[num][i]);
                    U16 temp_energyExp = static_cast<U16>(processPackBlock -> targetEnergyExp[num][i]);
                    packet1.targetInfo[i].speedInfoLow = temp_speed & 0xFF;
                    packet1.targetInfo[i].energyExpSpeedInfoHigh = ((temp_speed >> 8) & 0x03) + ((temp_energyExp & 0x1F) << 3);
                     // 能量信息                   
                    packet1.targetInfo[i].targetSNR[0] = (temp_snr >> 8) & 0xFF;
                    packet1.targetInfo[i].targetSNR[1] = (temp_snr) & 0xFF;

                    U16 temp_I = static_cast<U16>(processPackBlock -> targetSumChannelDataI[num][i]);
                    U16 temp_Q = static_cast<U16>(processPackBlock -> targetSumChannelDataQ[num][i]);
                    packet1.targetInfo[i].targetSumChannelDataI[0] = (temp_I >> 8) & 0xFF;
                    packet1.targetInfo[i].targetSumChannelDataI[1] = temp_I & 0xFF;
                    packet1.targetInfo[i].targetSumChannelDataQ[0] = (temp_Q >> 8) & 0xFF;
                    packet1.targetInfo[i].targetSumChannelDataQ[1] = temp_Q & 0xFF;

                    // 相邻波束情况
                    U16 temp1_I = static_cast<U16>(processPackBlock -> targetPitchChannel1DataI[num][i]);
                    U16 temp1_Q = static_cast<U16>(processPackBlock -> targetPitchChannel1DataQ[num][i]);
                    U16 temp2_I = static_cast<U16>(processPackBlock -> targetPitchChannel2DataI[num][i]);
                    U16 temp2_Q = static_cast<U16>(processPackBlock -> targetPitchChannel2DataQ[num][i]);
                    packet1.targetInfo[i].targetPitchChannel1DataI[0] = (temp1_I >> 8) & 0xFF;
                    packet1.targetInfo[i].targetPitchChannel1DataI[1] = temp1_I & 0xFF;
                    packet1.targetInfo[i].targetPitchChannel1DataQ[0] = (temp1_Q >> 8) & 0xFF;
                    packet1.targetInfo[i].targetPitchChannel1DataQ[1] = temp1_Q & 0xFF;

                    packet1.targetInfo[i].targetPitchChannel2DataI[0] = (temp2_I >> 8) & 0xFF;
                    packet1.targetInfo[i].targetPitchChannel2DataI[1] = temp2_I & 0xFF;      
                    packet1.targetInfo[i].targetPitchChannel2DataQ[0] = (temp2_Q >> 8) & 0xFF;
                    packet1.targetInfo[i].targetPitchChannel2DataQ[1] = temp2_Q & 0xFF; 

                    U32 cfar_power1 = static_cast<U32>(std::pow(temp1_I, 2) + std::pow(temp1_Q, 2));
                    U32 cfar_power2 = static_cast<U32>(std::pow(temp2_I, 2) + std::pow(temp2_Q, 2));
                    packet1.targetInfo[i].pitchExp1[0] = static_cast<U08>(std::log2((cfar_power1 >> 16))) & 0xF;
                    packet1.targetInfo[i].pitchExp2[0] = static_cast<U08>(std::log2((cfar_power2 >> 16))) & 0xF;
                }
                // udp发送
                sentBytes = sendto(sockfd, &packet1, sizeof(packet1), 0,
                                        (const struct sockaddr*)&target_addr, sizeof(target_addr));
                if (sentBytes < 0) {
                    threadLogger("[Resend_Thread]: sendto failed...\n");
                    // break;
                }
                // resendCount++;
                // if(resendCount % 1000 == 0){
                    // threadLogger("[Resend_Thread]: sent packet1 [%d]\n", resendCount);
                // }
                
                packetLen2 = PACKET2_HAED_LEN + (targetNum - SPLIT_PACKET_NUM) * sizeof(TargetInfo);
                for(int i = 0; i < 6; i++){
                    packet2.destAddress[i] = 0xFF;
                }
                packet2.srcAddress[0] = 0x5A;
                packet2.srcAddress[1] = 0x5A;
                packet2.srcAddress[2] = 0x00;
                packet2.srcAddress[3] = 0x08;
                packet2.srcAddress[4] = 0x06;
                packet2.srcAddress[5] = 0x06;
                packet2.dataLenPacketType[0] = 0x35;
                packet2.dataLenPacketType[1] = 0x06;
                
                for(int i = SPLIT_PACKET_NUM; i < targetNum; i++){
                    // 距离信息
                    packet2.targetInfo[i - SPLIT_PACKET_NUM].targetDistanceInfo[0] = (processPackBlock -> targetDistanceInfo[num][i] >> 8) & 0xFF;
                    packet2.targetInfo[i - SPLIT_PACKET_NUM].targetDistanceInfo[1] = (processPackBlock -> targetDistanceInfo[num][i]) & 0xFF;
                    // 角度信息
                    float int_angle;
                    float part_angle = std::modf(processPackBlock -> targetOrientCentroidAngle[num][i], &int_angle);
                    packet2.targetInfo[i - SPLIT_PACKET_NUM].targetOrientCentroidAngle[0] = static_cast<U08>(part_angle * 256);
                    packet2.targetInfo[i - SPLIT_PACKET_NUM].targetOrientCentroidAngle[1] = static_cast<U08>(int_angle) & 0x07;
                    // 速度信息
                    U16 temp_speed = static_cast<U16>(processPackBlock -> targetSpeedInfo[num][i]);
                    U16 temp_snr = static_cast<U16>(processPackBlock -> targetSNR[num][i]);
                    U16 temp_energyExp = static_cast<U16>(processPackBlock -> targetEnergyExp[num][i]);
                    packet2.targetInfo[i - SPLIT_PACKET_NUM].speedInfoLow = temp_speed & 0xFF;
                    packet2.targetInfo[i - SPLIT_PACKET_NUM].energyExpSpeedInfoHigh = ((temp_speed >> 8) & 0x03) + ((temp_energyExp & 0x1F) << 3);
                     // 能量信息                   
                    packet2.targetInfo[i - SPLIT_PACKET_NUM].targetSNR[0] = (temp_snr >> 8) & 0xFF;
                    packet2.targetInfo[i - SPLIT_PACKET_NUM].targetSNR[1] = (temp_snr) & 0xFF;

                    U16 temp_I = static_cast<U16>(processPackBlock -> targetSumChannelDataI[num][i]);
                    U16 temp_Q = static_cast<U16>(processPackBlock -> targetSumChannelDataQ[num][i]);
                    packet2.targetInfo[i - SPLIT_PACKET_NUM].targetSumChannelDataI[0] = (temp_I >> 8) & 0xFF;
                    packet2.targetInfo[i - SPLIT_PACKET_NUM].targetSumChannelDataI[1] = temp_I & 0xFF;
                    packet2.targetInfo[i - SPLIT_PACKET_NUM].targetSumChannelDataQ[0] = (temp_Q >> 8) & 0xFF;
                    packet2.targetInfo[i - SPLIT_PACKET_NUM].targetSumChannelDataQ[1] = temp_Q & 0xFF;

                    // 相邻波束情况
                    U16 temp1_I = static_cast<U16>(processPackBlock -> targetPitchChannel1DataI[num][i]);
                    U16 temp1_Q = static_cast<U16>(processPackBlock -> targetPitchChannel1DataQ[num][i]);
                    U16 temp2_I = static_cast<U16>(processPackBlock -> targetPitchChannel2DataI[num][i]);
                    U16 temp2_Q = static_cast<U16>(processPackBlock -> targetPitchChannel2DataQ[num][i]);
                    packet2.targetInfo[i - SPLIT_PACKET_NUM].targetPitchChannel1DataI[0] = (temp1_I >> 8) & 0xFF;
                    packet2.targetInfo[i - SPLIT_PACKET_NUM].targetPitchChannel1DataI[1] = temp1_I & 0xFF;
                    packet2.targetInfo[i - SPLIT_PACKET_NUM].targetPitchChannel1DataQ[0] = (temp1_Q >> 8) & 0xFF;
                    packet2.targetInfo[i - SPLIT_PACKET_NUM].targetPitchChannel1DataQ[1] = temp1_Q & 0xFF;

                    packet2.targetInfo[i - SPLIT_PACKET_NUM].targetPitchChannel2DataI[0] = (temp2_I >> 8) & 0xFF;
                    packet2.targetInfo[i - SPLIT_PACKET_NUM].targetPitchChannel2DataI[1] = temp2_I & 0xFF;      
                    packet2.targetInfo[i - SPLIT_PACKET_NUM].targetPitchChannel2DataQ[0] = (temp2_Q >> 8) & 0xFF;
                    packet2.targetInfo[i - SPLIT_PACKET_NUM].targetPitchChannel2DataQ[1] = temp2_Q & 0xFF; 

                    U32 cfar_power1 = static_cast<U32>(std::pow(temp1_I, 2) + std::pow(temp1_Q, 2));
                    U32 cfar_power2 = static_cast<U32>(std::pow(temp2_I, 2) + std::pow(temp2_Q, 2));
                    packet2.targetInfo[i - SPLIT_PACKET_NUM].pitchExp1[0] = static_cast<U08>(std::log2((cfar_power1 >> 16))) & 0xF;
                    packet2.targetInfo[i - SPLIT_PACKET_NUM].pitchExp2[0] = static_cast<U08>(std::log2((cfar_power2 >> 16))) & 0xF;
                }
                // udp发送
                sentBytes = sendto(sockfd, &packet2, packetLen2, 0,
                                        (const struct sockaddr*)&target_addr, sizeof(target_addr));
                if (sentBytes < 0) {
                    threadLogger("[Resend_Thread]: sendto failesd...\n");
                    // break;
                }
                
                // if(resendCount % 1000 == 0){
                    // threadLogger("[Resend_Thread]: sent packet2 [%d]\n", resendCount);
                    // threadLogger("2*****************************send : %d",targetNum);
                // }
                resendCount++;
            }

        }
        
        process_pack_pool->push(processPackBlock);

        // usleep(200);
        // sleep(2);

    }
    printf("[Resend_Thread]: shutting down...\n");
    if(process_pack_queue -> isEmpty()){
        process_pack_queue -> push(process_pack_pool -> pop());
    } else if(process_pack_pool -> isEmpty()){
        process_pack_pool -> push(process_pack_queue -> pop());
    }
    close(sockfd);
    return nullptr;

}


int main(){

    // 注册信号处理函数
    std::signal(SIGINT, signalHandler);

#ifdef COMMON_WORK_MODE

    DEVICES_INF *dev_inf = (DEVICES_INF *)malloc(sizeof(DEVICES_INF));
    int tmp_id = 0;

    Dev_linux_find(dev_inf);
    if(dev_inf -> dev_num < 1){
        printf("Can not find xdma devices\n");
        return -1;
    }

    if(Dev_linux_open(tmp_id) < 0){
        printf("Failed to open devices\n");
        return -1;
    }
#endif
    
    UDPConfig udpConfig;
    if(!load_udp_config(UDP_CONFIG_FILE, &udpConfig)){
        return -1;
    }
    

    // 创建运行状态控制块
    CommonStatusContrller statusController(RSVD_WORK_MODE[1]);
    // CommonStatusContrller statusController(RSVD_WORK_MODE[2]);

    // 创建内存池及处理队列
    DoubleLinkedQueue read_parse_pool(RSVD_READ_PARSE_POOL_SIZE);
    for(int i = 0; i < RSVD_READ_PARSE_POOL_SIZE; i++){
        read_parse_pool.push(new RSVDReadParseBlock(i));
    }
    DoubleLinkedQueue parse_process_pool(RSVD_PARSE_PROCESS_POOL_SIZE);
    for(int i = 0; i < RSVD_PARSE_PROCESS_POOL_SIZE; i++){
        parse_process_pool.push(new RSVDParseProcessBlock(i));
    }
    DoubleLinkedQueue process_pack_pool(RSVD_PROCESS_PACK_POOL_SIZE);
    for(int i = 0; i < RSVD_PROCESS_PACK_POOL_SIZE; i++){
        process_pack_pool.push(new RSVDProcessPackBlock(i));
    }

    DoubleLinkedQueue read_parse_queue(RSVD_READ_PARSE_QUEUE_SIZE);
    DoubleLinkedQueue parse_process_queue(RSVD_PARSE_PROCESS_QUEUE_SIZE);
    // DoubleLinkedQueue* parse_process_queue[BEAM_COUNT];
    // for(int i = 0; i < BEAM_COUNT; i++){
    //     parse_process_queue[i] = new DoubleLinkedQueue(RSVD_PARSE_PROCESS_QUEUE_SIZE);
    // }

    DoubleLinkedQueue process_pack_queue(RSVD_PROCESS_PACK_QUEUE_SIZE);
    // DoubleLinkedQueue* process_pack_queue[BEAM_COUNT];
    // for(int i = 0; i < BEAM_COUNT; i++){
    //     process_pack_queue[i] = new DoubleLinkedQueue(RSVD_PROCESS_PACK_QUEUE_SIZE);
    // }

    // 创建线程参数
    // 模拟数据源线程参数
    RSVDSimulatedDataSourceParams simulatedDataSourceParams;
    simulatedDataSourceParams.write_device_name = DEVICE_NAME_WRITE0;
    simulatedDataSourceParams.simulatedFileName = SIMULATED_DATA_MODE2_256;
    simulatedDataSourceParams.simulatedDataLen = SINGLE_PARSE_LENGTH[2];
    simulatedDataSourceParams.writeDelayUS = 500;                           // 延时500us
    simulatedDataSourceParams.terminate = &terminate;

    // 模拟读线程参数
    RSVDSimulatedReadParams simulatedReadParams;
    simulatedReadParams.read_parse_pool = &read_parse_pool;
    simulatedReadParams.read_parse_queue = &read_parse_queue;
    simulatedReadParams.statusController = &statusController;
    // // simulatedReadParams.simulatedFileName = SIMULATED_DATA_FILE_256;
    // simulatedReadParams.simulatedFileName = SIMULATED_DATA_MODE2_256;
    // simulatedReadParams.simulatedDataLen = SINGLE_PARSE_LENGTH[2];
    // simulatedReadParams.simulatedFileName = SIMULATED_DATA_MODE0_128;
    // simulatedReadParams.simulatedDataLen = SINGLE_PARSE_LENGTH[0];
    // simulatedReadParams.simulatedFileName = SIMULATED_DATA_STREAM_128_512M;
    simulatedReadParams.simulatedFileName = SIMUALTED_DATA_128;
    simulatedReadParams.simulatedDataLen = SIMULATED_DATA_MAX_LEN;
    simulatedReadParams.simulatedReadDelayUS = 12000;                        // 延时5ms
    simulatedReadParams.terminate = &terminate;

    // 读线程参数
    RSVDReadParams readParams;
    readParams.read_parse_pool = &read_parse_pool;
    readParams.read_parse_queue = &read_parse_queue;
    readParams.read_device_name = DEVICE_NAME_READ0;
    readParams.statusController = &statusController;
    readParams.terminate = &terminate;


    // 解帧线程参数
    RSVDParseParams parseParams;
    parseParams.read_parse_pool = &read_parse_pool;
    parseParams.read_parse_queue = &read_parse_queue;
    parseParams.parse_process_pool = &parse_process_pool;
    // for(int i = 0; i < BEAM_COUNT; i++){
    //     parseParams.parse_process_queue[i] = parse_process_queue[i];
    // }
    parseParams.parse_process_queue = &parse_process_queue;
    parseParams.statusController = &statusController;
    parseParams.terminate = &terminate;

    
    // 处理线程参数
    RSVDPocessParams processParams;
    processParams.parse_process_pool = &parse_process_pool;
    processParams.parse_process_queue = &parse_process_queue;
    processParams.process_pack_pool = &process_pack_pool;
    processParams.process_pack_queue = &process_pack_queue;
    processParams.statusController = &statusController;
    // processParams.threadId = i;
    processParams.terminate = &terminate;

    // RSVDPocessParams processParams[BEAM_COUNT];
    // for(int i = 0; i < BEAM_COUNT; i++){
    //     processParams[i].parse_process_pool = &parse_process_pool;
    //     processParams[i].parse_process_queue = parse_process_queue[i];
    //     processParams[i].statusController = &statusController;
    //     processParams[i].threadId = i;
    //     processParams[i].terminate = &terminate;
    // }

    LoggerParams loggerParams;
    loggerParams.terminate = &terminate;
    
    // 打包线程参数
    RSVDPackParams packParams;
    packParams.process_pack_pool = &process_pack_pool;
    // for(int i = 0; i < BEAM_COUNT; i++){
    //     packParams.process_pack_queue[i] = process_pack_queue[i];
    // }
    packParams.process_pack_queue = &process_pack_queue;
    packParams.udpConfig = &udpConfig;
    packParams.terminate = &terminate;
    packParams.statusController = &statusController;

    // 日志线程
    pthread_t loggerThread;
    // 模拟读线程
    pthread_t simulatedReadThread;
    // 模拟数据源线程
    pthread_t simulatedDataSourceThread;
    // 模拟数据源线程
    pthread_t readThread;
    // 解帧线程
    pthread_t parseThread;
    // 处理线程
    // pthread_t processThread[BEAM_COUNT];
    pthread_t processThread;
    // 打包线程
    pthread_t packThread;

    // 日志线程初始化
    init_log_queue();

    // 创建线程
    pthread_create(&loggerThread, nullptr, logger_thread, &loggerParams);
#ifdef WRITE_PCIE_DATA_MODE
    pthread_create(&simulatedDataSourceThread, nullptr, simulated_data_source, &simulatedDataSourceParams);
    pthread_create(&readThread, nullptr, read_pcie_data, &readParams);
#endif
#ifdef SIMULATED_DATA_STREAM_MODE
    pthread_create(&simulatedReadThread, nullptr, simulated_read_pcie_data, &simulatedReadParams);
#endif
#ifdef COMMON_WORK_MODE
    pthread_create(&readThread, nullptr, read_pcie_data, &readParams);
#endif
    pthread_create(&parseThread, nullptr, parse_pcie_data, &parseParams);
    // for(int i = 0; i < BEAM_COUNT; i++){
    //     pthread_create(&processThread[i], nullptr, process_pcie_data, &processParams[i]);
    // }
    pthread_create(&processThread, nullptr, process_pcie_data, &processParams);

    pthread_create(&packThread, nullptr, pack_resend_data, &packParams);



    pthread_join(loggerThread, nullptr);
#ifdef WRITE_PCIE_DATA_MODE
    pthread_join(simulatedDataSourceThread, nullptr);
    pthread_join(readThread, nullptr);
#endif
#ifdef SIMULATED_DATA_STREAM_MODE
    pthread_join(simulatedReadThread, nullptr);
#endif
#ifdef COMMON_WORK_MODE
    pthread_join(readThread, nullptr);
#endif
    pthread_join(parseThread, nullptr);
    // for(int i = 0; i < BEAM_COUNT; i++){
    //     pthread_join(processThread[i], nullptr);
    // }
    pthread_join(processThread, nullptr);
    pthread_join(packThread, nullptr);
    
#ifdef COMMON_WORK_MODE
    Dev_linux_close(tmp_id);
    free(dev_inf);
#endif

    printf("[Main_Thread]: all thread have been shut down...\n");

    return 0;
}