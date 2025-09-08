#include <iostream>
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
#include <unistd.h>
#include "cdev_sgdma.h"
#include "dma_utils.c"

#include "prepareData.h"
#include "utils.h"
#include "ThreadLogger.h"

#define DEVICE_NAME_READ0  "/dev/xdma0_c2h_0"
#define DEVICE_NAME_WRITE0 "/dev/xdma0_h2c_0"
const size_t PCIE_READ_SIZE = 1024 * 1024;          // 1M
const size_t PCIE_WRITE_SIZE = PCIE_READ_SIZE;      // 1M


void* write_xdma_simulated_data(void* arg) {

    uint64_t i;
    ssize_t rc;
    size_t bytes_done = 0;
    size_t out_offset = 0;
    U08 *buffer = NULL;
    U08 *allocated = NULL;
    struct timespec ts_start, ts_end;
    int fpga_fd;
    long total_time = 0;
    float result;
    float avg_time = 0;
    int underflow = 0;
    size_t count_write = 0;

    // 模拟数据流
    // char simulated_data[PCIE_SIMULATED_DATA_SIZE];
    const size_t SIMULATED_DATA_LEN = SINGLE_FRAME_LENGTH * PACKET_NUM[0];
    char *simulated_data = NULL;
    simulated_data = (char*)malloc(SIMULATED_DATA_LEN * sizeof(U08));
    
    // 写指针
    char* simulate_write_ptr;
    simulate_write_ptr = simulated_data;

    // WriteParams *params = (WriteParams*)arg;
    // char* writeDevice = params -> writeDevice;
    // char* simulatedFileName = params -> writeFileName;    
    // mqd_t queue = params->pcie_queue;

    FILE* simulatedFile = fopen(SIMULATED_DATA_FILE_128, "rb");
    if (simulatedFile == NULL) {
        perror("Failed to open file");
        return nullptr;
    }
    size_t bytes_read = fread(simulated_data, 1, SIMULATED_DATA_LEN * sizeof(U08), simulatedFile);
    // if(bytes_read != PCIE_SIMULATED_DATA_SIZE){
    //     perror("Failed to read 50MB data from file");
    //     fclose(simulatedFile);
    //     return nullptr;
    // }
    fclose(simulatedFile);

    // 打开设备
    fpga_fd = open(DEVICE_NAME_WRITE0, O_RDWR);
    if (fpga_fd < 0) {
        fprintf(stderr, "unable to open device %s, %d.\n",
            DEVICE_NAME_WRITE0, fpga_fd);
        perror("open device");
        return nullptr;
    }

    // 分配内存(含4K对齐)
    posix_memalign((void **)&allocated, 4096 /*alignment*/, SIMULATED_DATA_LEN + 4096);
    if (!allocated) {
        fprintf(stderr, "OOM %lu.\n", SIMULATED_DATA_LEN  + 4096);
        return nullptr;
    }
    buffer = allocated;

    for(;;)
    {
        // 判断数据是否有截断
        if(simulate_write_ptr + PCIE_WRITE_SIZE >= simulated_data + SIMULATED_DATA_LEN) {
            long size1 = simulated_data + SIMULATED_DATA_LEN - simulate_write_ptr;
            long size2 = PCIE_WRITE_SIZE - size1;
            memcpy(buffer, simulate_write_ptr, size1);
            memcpy(buffer + size1, simulated_data, size2);
            simulate_write_ptr = simulated_data + size2;
        } else {
            memcpy(buffer, simulate_write_ptr, PCIE_WRITE_SIZE);
            // 写指针后移1M
            simulate_write_ptr += PCIE_WRITE_SIZE;
        }

        rc = write_from_buffer(DEVICE_NAME_WRITE0, fpga_fd, (char*)buffer, PCIE_WRITE_SIZE, 0x0);
        bytes_done = rc;

        if(bytes_done < PCIE_WRITE_SIZE){
            fprintf(stderr, "#%lu: underflow %ld/%lu.\n", i, bytes_done, PCIE_WRITE_SIZE);
        }
        count_write++;

        threadLogger("write thread: write [%ld]bytes data, write count[%ld]\n", bytes_done, count_write);


        usleep(2500);
        // usleep(100);

    }
    free(simulated_data);
    simulated_data = NULL;

    close(fpga_fd);
    free(allocated);
    allocated = NULL;

    return nullptr;
}


void* read_xdma_data(void* args) {
    ssize_t rc = 0;
    size_t bytes_done = 0;
    uint64_t i;

    int fpga_fd;
    U08 *buffer = NULL;
    U08 *allocated = NULL;

    // ReadParams* readParams = (ReadParams*)args;
    // char* read_device = readParams -> read_device;
    // DoubleLinkedQueue* read_parse_pool = readParams -> read_parse_pool;
    // DoubleLinkedQueue* read_parse_queue = readParams -> read_parse_queue;

    
    pthread_t pt = pthread_self();
    size_t count_read = 0;

    // // 写指针
    // char* simluate_read_ptr;
    // simluate_read_ptr = simulated_data;
    // char* simulatedFileName = readParams -> simulatedFileName;
    // // 从.bin文件中读取50M数据作为模拟数据流
    // FILE* simulatedFile = fopen(simulatedFileName, "rb");
    // if (simulatedFile == NULL) {
    //     perror("Failed to open file");
    //     return nullptr;
    // }
    // size_t bytes_read = fread(simulated_data, 1, PCIE_SIMULATED_DATA_SIZE, simulatedFile);
    // if(bytes_read != PCIE_SIMULATED_DATA_SIZE){
    //     perror("Failed to read 50MB data from file");
    //     fclose(simulatedFile);
    //     return nullptr;
    // }
    // fclose(simulatedFile);

    // 打开设备
    fpga_fd = open(DEVICE_NAME_READ0, O_RDWR);
    if (fpga_fd < 0) {
        fprintf(stderr, "unable to open device %s, %d.\n", DEVICE_NAME_READ0, fpga_fd);
        perror("open device");
        return nullptr;
    }

    // 分配内存(含4K对齐)
    posix_memalign((void **)&allocated, 4096 /*alignment*/, PCIE_READ_SIZE + 4096);
    if (!allocated) {
        fprintf(stderr, "OOM %lu.\n", PCIE_READ_SIZE  + 4096);
        return nullptr;
    }
    buffer = allocated;

    for(;;) {


        // 单次PCIE读取
        auto read_start = std::chrono::high_resolution_clock::now();
        rc = read_to_buffer(DEVICE_NAME_READ0, fpga_fd, (char*)buffer, PCIE_READ_SIZE, 0x0);
        auto read_end = std::chrono::high_resolution_clock::now();

        bytes_done = rc;
        if (bytes_done < PCIE_READ_SIZE) {
            fprintf(stderr, "#%lu: underflow %ld/%lu.\n", i, bytes_done, PCIE_READ_SIZE);
        }
        count_read++;
		auto duration = std::chrono::duration_cast<std::chrono::microseconds>(read_end - read_start);
		threadLogger("read thread: read time[%ld]us, read[%ld]bytes data, read count[%ld]\n", duration.count(), bytes_done, count_read);
    }

    close(fpga_fd);
    free(allocated);
    allocated = NULL;

    return nullptr;
}


int main(){

    pthread_t loggerThread;
    pthread_t readThread;
    pthread_t writeThread;

	pthread_create(&loggerThread, nullptr, logger_thread, nullptr);
    pthread_create(&readThread, nullptr, read_xdma_data, nullptr);
    pthread_create(&writeThread, nullptr, write_xdma_simulated_data, nullptr);

    pthread_join(loggerThread, nullptr);
    pthread_join(readThread, nullptr);
    pthread_join(writeThread, nullptr);

    return 0;
}