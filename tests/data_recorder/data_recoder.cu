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

#include <chrono>
#include <poll.h>

#include "cdev_sgdma.h"
#include "dma_utils.c"
#include "utils.h"
#include "DataPool.h"
#include "printf.h"
#include "test.h"
#include "prepareData.h"
#include "StatusController.h"
#include "SimulatedStream.h"


#define DEVICE_NAME_READ0           "/dev/xdma0_c2h_0"
#define DEVICE_NAME_WRITE0          "/dev/xdma0_h2c_0"
#define DEVICE_NAME_READ1           "/dev/xdma0_c2h_1"
#define DEVICE_NAME_WRITE1          "/dev/xdma0_h2c_1"

#define READ_DATA_LOG_FILE_PREFIX   "/home/nvidia/workspace/cuda/pcie_streamed/tests/data_recorder/readDataLog"

const size_t RECORD_BUFFER_LENGTH = (80 + 1) * 1024 * 1024;     // 81M
const size_t RECODR_LENGTH = 80 * 1024 * 1024;

void record_pcie_data(){

    U08 curWorkMode = 0;

    char* readDevice = DEVICE_NAME_READ0;

    // 单次解帧需要的数据长度
    size_t singleParseSize = SINGLE_PARSE_SIZE[curWorkMode];

    int fpga_fd;
    fpga_fd = open(readDevice, O_RDWR);
    if(fpga_fd < 0){
        fprintf(stderr, "unable to open device %s, %d.\n", readDevice, fpga_fd);
        perror("open device");
    }

    char *allocated = NULL;
    char* readBuffer;

    // 分配内存
    posix_memalign((void **)&allocated, 4096 /*alignment*/, 4096 + RECORD_BUFFER_LENGTH);
    if (!allocated) {
        fprintf(stderr, "OOM %lu.\n", 4096 + RECORD_BUFFER_LENGTH);
    }
	readBuffer = allocated;
    char* readPtr = readBuffer;

    // char* readPtr = nullptr;
    size_t curReadDataLen = 0;

    // 20250511: 测试读取数据是否正确，将PCIE读取到的数据写入.bin文件
    char logFileNme[128];
    auto now = std::chrono::high_resolution_clock::now();
    auto timestamp = std::chrono::duration_cast<std::chrono::milliseconds>(now.time_since_epoch()).count();
    sprintf(logFileNme, "%s_%lld.bin", READ_DATA_LOG_FILE_PREFIX, timestamp);

    for(;;){
        // printf("[Read_Thread]: read thread working...\n");

        // 从PCIE读取数据
        ssize_t rc = read_to_buffer_v2(readDevice, fpga_fd, readPtr, SINGLE_PCIE_READ_LENGTH * sizeof(U08), 0x0);
        size_t bytes_done = rc;
        if(bytes_done != SINGLE_PCIE_READ_LENGTH){
            // fprintf(stderr, "#%lu: underflow %ld/%lu.\n", i, bytes_done, SINGLE_PCIE_READ_LENGTH);
            printf("[Read_Thread]: read [%lld/%lu]bytes data...\n", bytes_done, SINGLE_PCIE_READ_LENGTH);
        }
        curReadDataLen += bytes_done;
        readPtr += bytes_done;

        if(curReadDataLen >= RECODR_LENGTH){
            // 20250511: 测试读取数据是否正确，将PCIE读取到的数据写入.bin文件
            FILE* readLogFile = fopen(logFileNme, "ab");
            if(!readLogFile) {
                printf("[Read_Thread]: failed to open READ_DATA_LOG_FILE...\n");
                fclose(readLogFile);
            }
            fwrite(readBuffer, 1, curReadDataLen, readLogFile);
            fclose(readLogFile);
            printf("record [%ld]bytes data...\n", curReadDataLen);
            readPtr = readBuffer;
            curReadDataLen = 0;
            break;
        }

    }
    free(allocated);
    close(fpga_fd);
}

int main(){
    record_pcie_data();
    return 0;
}