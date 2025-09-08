/*
 * This file is part of the Xilinx DMA IP Core driver tool for Linux
 *
 * Copyright (c) 2016-present,  Xilinx, Inc.
 * All rights reserved.
 *
 * This source code is licensed under BSD-style license (found in the
 * LICENSE file in the root directory of this source tree)
 */

/**
 * 20240827: 参考xdma官方驱动中的dma_from_device和dma_to_device工具
 */
#define _BSD_SOURCE
#define _XOPEN_SOURCE 500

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
#include <pthread.h>
#include <semaphore.h>


#include "cdev_sgdma.h"

#include "dma_utils.c"

#include "ThreadLogger.h"
#include "DataTypeDef.h"

#define DEVICE_NAME_DEFAULT_READ "/dev/xdma0_c2h_0"
#define DEVICE_NAME_DEFAULT_WRITE "/dev/xdma0_h2c_0"
// #define TEST_TIMES 10000

#define WRITE_OUT_FILE "/home/nvidia/workspace/cuda/pcie_streamed/tests/xdma_circle_test/write_file.bin"
#define READ_OUT_FILE "/home/nvidia/workspace/cuda/pcie_streamed/tests/xdma_circle_test/read_file.bin"

#define USER_DEVICE "/dev/xdma0_user"

#define SIZE_DEFAULT (32)
#define COUNT_DEFAULT (1)

#define  READ_DATA32( addr)		(*(volatile int *)(addr))

#define  WRITE_DATA32( addr,data)	(*(volatile int*)(addr) = data)

#define MAP_SIZE (64*1024UL)

#define SEND_LEN  1024
#define SEND_CNT_MAX    1
#define CIRCLE_BUFFER_SIZE (64 * 1024)

typedef struct
{
	// long times;
	char *device_r;
	sem_t sem_read_ready;
	// sem_t sem_full;
}ReadParams;

typedef struct
{
	// long times;
	char *device_w;
	sem_t sem_read_ready;
	// sem_t sem_full;
}WriteParams;

typedef struct 
{
	uint32_t total;
	uint32_t err;
	uint32_t delay;
	uint32_t err_cnt;
}write2fpga_t;

static struct option const long_opts[] = {
	{"device", required_argument, NULL, 'd'},
	{"address", required_argument, NULL, 'a'},
	{"aperture", required_argument, NULL, 'k'},
	{"size", required_argument, NULL, 's'},
	{"offset", required_argument, NULL, 'o'},
	{"count", required_argument, NULL, 'c'},
	{"file", required_argument, NULL, 'f'},
	{"help", no_argument, NULL, 'h'},
	{"verbose", no_argument, NULL, 'v'},
	{0, 0, 0, 0}
};
static int eop_flush = 0;

// static int test_dma(char *devname, uint64_t addr, uint64_t aperture, 
// 					uint64_t size, uint64_t offset, uint64_t count,
// 					char *ofname);
static int no_write = 0;

// 计算时间差
void timespec_sub2(struct timespec *result, const struct timespec *x, const struct timespec *y) {
    result->tv_sec = x->tv_sec - y->tv_sec;
    result->tv_nsec = x->tv_nsec - y->tv_nsec;

    // 处理纳秒借位
    if (result->tv_nsec < 0) {
        result->tv_sec -= 1;
        result->tv_nsec += 1000000000L; // 1 秒 = 10^9 纳秒
    }
}

/**
 * 读线程，持续读取FPGA回环返回的数据，每次读4K
 */
void* read_xdma_data(void* arg)
{
	ssize_t rc = 0;
    size_t out_offset = 0;
    size_t bytes_done = 0;
    uint64_t i;
    char *buffer = NULL;
    char *allocated = NULL;
    struct timespec ts_start, ts_end;
    int fpga_fd;
    long total_time = 0;
    float result;
    float avg_time = 0;
    int underflow = 0;

	// long test_times = 0;
	long test_counts = 0;
    long print_ctrl = 0;

    long total_time_ns = 0;
    float avg_time_ms = 0;
    float bandwidth_mb_s = 0;

    ReadParams *readParams = (ReadParams*)arg;
	// test_times = readParams -> times;
    char *readDevice = readParams -> device_r;
	sem_t sem_read_ready = readParams -> sem_read_ready;
	// sem_t sem_full = readParams -> sem_full;
    // print_ctrl = test_times / 10;

	bool read_data_recorded = false;

	// 打开设备
    // fpga_fd = open(DEVICE_NAME_DEFAULT_READ, O_RDWR);
    fpga_fd = open(readDevice, O_RDWR);
    if (fpga_fd < 0) {
        fprintf(stderr, "unable to open device %s, %d.\n", readDevice, fpga_fd);
        perror("open device");
		return NULL;
    }

	// 分配内存
    posix_memalign((void **)&allocated, 4096 /*alignment*/, 4096 + CIRCLE_BUFFER_SIZE);
    if (!allocated) {
        fprintf(stderr, "OOM %lu.\n", 4096 + CIRCLE_BUFFER_SIZE);
		return NULL;
    }

	buffer = allocated;

	threadLogger("read thread test started...\n");
	rc = clock_gettime(CLOCK_MONOTONIC, &ts_start);
    // for(test_counts = 1; test_counts <= test_times; test_counts++) 
    for(test_counts = 1; ; test_counts++) 
	{
		// threadLogger("read thread wait sem_full[%d]...\n", test_counts);
		// sem_wait(&sem_full);
		// threadLogger("read thread get sem_full[%d]...\n", test_counts);
            
		// sem_post(&sem_read_ready);
		// threadLogger("read thread post sem_read_ready[%d]...\n", test_counts);
		rc = read_to_buffer_v2(readDevice, fpga_fd, buffer, CIRCLE_BUFFER_SIZE, 0x0);
		// rc = read_to_buffer(DEVICE_NAME_DEFAULT_READ, fpga_fd, buffer, BLOCK_SIZE, 0x0);

		// sem_post(&sem_read_ready);
		// threadLogger("read thread post sem_read_ready[%d]...\n", test_counts);

		bytes_done = rc;

		// clock_gettime(CLOCK_MONOTONIC, &ts_end);

		// if(test_counts % 100 == 0){
		// 	threadLogger("read thread running...\n");
		// }

		if (bytes_done < CIRCLE_BUFFER_SIZE) {
			// fprintf(stderr, "#%lu: underflow %ld/%lu.\n", i, bytes_done, CIRCLE_BUFFER_SIZE);
			threadLogger("read [%ld/%ld] bytes data count[%d]...\n", bytes_done, CIRCLE_BUFFER_SIZE, test_counts);
		} else {
			char printBuffer[128]; 
			sprintf(printBuffer, "read  count[%ld]:", test_counts);
			for(int countByte = 0; countByte < 16; countByte++){
				sprintf(printBuffer + strlen(printBuffer), "0x%02X ", buffer[countByte]);
			}
			strcat(printBuffer, "\n");
			threadLogger("%s", printBuffer);
		}

		// if(bytes_done == CIRCLE_BUFFER_SIZE && !read_data_recorded){
		// 	FILE *outFile = fopen(READ_OUT_FILE, "wb");
		// 	if (!outFile) {
		// 		threadLogger("Failed to create output file!");
		// 		fclose(outFile);
		// 	}
		// 	fwrite(buffer, 1, bytes_done, outFile);
		// 	fclose(outFile);
		// 	read_data_recorded = true;
		// }
		
		FILE *outFile = fopen(READ_OUT_FILE, "ab");
		if (!outFile) {
			threadLogger("Failed to create output file!");
			fclose(outFile);
		}
		fwrite(buffer, 1, bytes_done, outFile);
		fclose(outFile);
		read_data_recorded = true;

		// if(test_counts % print_ctrl == 0){
		// 	threadLogger("read thread running, count[%ld/%ld]\n", test_counts, test_times);
		// }

    }
	// rc = clock_gettime(CLOCK_MONOTONIC, &ts_end);
	// timespec_sub(&ts_end, &ts_start);
	// total_time += ts_end.tv_nsec;
	// total_time /= (1000 * 1000);
	// avg_time = (float)total_time / (float)test_counts;
	// result = CIRCLE_BUFFER_SIZE * 1000  / (avg_time * 1024 * 1024);
	// threadLogger("** Avg read time device %s, total time %ld ms, avg_time = %f ms, BW = %f MB/s \n",
	// 	readDevice, total_time, avg_time, result);

	// 记录结束时间
    rc = clock_gettime(CLOCK_MONOTONIC, &ts_end);
    if (rc != 0) {
        perror("clock_gettime");
        return NULL;
    }

#if 0
    // 计算总时间（纳秒）
    struct timespec ts_diff;
    timespec_sub2(&ts_diff, &ts_end, &ts_start);
    total_time_ns = ts_diff.tv_sec * 1000000000L + ts_diff.tv_nsec;

    // 计算平均时间（毫秒）
    avg_time_ms = (float)total_time_ns / (test_times * 1000000.0f);

    // 计算带宽（MB/s）
    bandwidth_mb_s = (float)(CIRCLE_BUFFER_SIZE * test_times) / (total_time_ns / 1000000000.0f) / (1024 * 1024);

    // 输出结果
    threadLogger("** Avg read time device %s, total time %.3f ms, avg_time = %.3f ms, BW = %.3f MB/s \n",
           readDevice, (float)total_time_ns / 1000000.0f, avg_time_ms, bandwidth_mb_s);
#endif
    
	close(fpga_fd);
    free(allocated);
    // delete[] data;

    return NULL;
}


/**
 * 写线程，持续向pcie写入数据，每次写入4K
 */
void* write_xdma_data(void* arg)
{
	uint64_t i;
	ssize_t rc = 0;
	size_t bytes_done = 0;
	size_t out_offset = 0;
	char *buffer = NULL;
	char *allocated = NULL;
	struct timespec ts_start, ts_end;
	int infile_fd = -1;
	int outfile_fd = -1;
	int fpga_fd;
	long total_time = 0;
	float result;
	float avg_time = 0;
	int underflow = 0;

    // long test_times = 0;
	long test_counts = 0;
    long print_ctrl = 0;

    long total_time_ns = 0;
    float avg_time_ms = 0;
    float bandwidth_mb_s = 0;

    WriteParams *writeParams = (WriteParams*)arg;
    // test_times = writeParams -> times;
    char *writeDevice = writeParams -> device_w;
	sem_t sem_read_ready = writeParams -> sem_read_ready;
	// sem_t sem_full = writeParams -> sem_full;
    // print_ctrl = test_times / 10;

    fpga_fd = open(writeDevice, O_RDWR);

	if (fpga_fd < 0) {
		fprintf(stderr, "unable to open device %s, %d.\n",
			writeDevice, fpga_fd);
		perror("open device");
		return NULL;
	}


	// 分配内存
    posix_memalign((void **)&allocated, 4096 /*alignment*/, 4096 + CIRCLE_BUFFER_SIZE);
    if (!allocated) {
        fprintf(stderr, "OOM %lu.\n", 4096 + CIRCLE_BUFFER_SIZE);
		return NULL;
    }

	buffer = allocated;
    // for(i = 0; i < CIRCLE_BUFFER_SIZE; i++){
	// 	buffer[i] = i;
    // }
	U32 *ptr = (U32*)buffer;
	for(i = 0; i < CIRCLE_BUFFER_SIZE / sizeof(U32); i++){
		ptr[i] = i;
	}
	
	FILE *outFile = fopen(WRITE_OUT_FILE, "wb");
	if (!outFile) {
		threadLogger("Failed to create output file!");
		fclose(outFile);
	}
	fwrite(buffer, 1, CIRCLE_BUFFER_SIZE, outFile);
	fclose(outFile);

	sleep(2);

    threadLogger("write thread test started...\n");
	rc = clock_gettime(CLOCK_MONOTONIC, &ts_start);
    // for(test_counts = 1; test_counts <= test_times; test_counts++) 
    for(test_counts = 1; ; test_counts++) 
	{
		// threadLogger("write thread wait sem_read_ready[%d]...\n", test_counts);
		// sem_wait(&sem_read_ready);
		// threadLogger("write thread get sem_read_ready[%d]...\n", test_counts);

        

		// threadLogger("write thread wait sem_read_ready[%d]...\n", test_counts);
		// sem_wait(&sem_read_ready); 
		// threadLogger("write thread get sem_read_ready[%d]...\n", test_counts);
        rc = write_from_buffer(writeDevice, fpga_fd, buffer, CIRCLE_BUFFER_SIZE, 0x0);

		// sem_post(&sem_full);
		// threadLogger("write thread post sem_full[%d]...\n", test_counts);

		bytes_done = rc;

        if (bytes_done < CIRCLE_BUFFER_SIZE) {
			fprintf(stderr, "#%lu: underflow %ld/%lu.\n", i, bytes_done, CIRCLE_BUFFER_SIZE);
		} 

		char printBuffer[128]; 
		// threadLogger("write thread running, count[%ld/%ld]\n", test_counts, test_times);
		// strcpy(printBuffer, "writeBuffer:  ");
		sprintf(printBuffer, "write count[%ld]:", test_counts);
		for(int countByte = 0; countByte < 16; countByte++){
			// threadLogger("0x%02X ", buffer[countByte]);
			sprintf(printBuffer + strlen(printBuffer), "0x%02X ", buffer[countByte]);
		}
		strcat(printBuffer, "\n");
		// threadLogger("\n");
		threadLogger("%s", printBuffer);

		// buffer[0]++;

		U32* ptr = (U32*)buffer;
		ptr[0]++;
		// threadLogger("%d\n", *ptr);
		
		usleep(1000);
    }
	// rc = clock_gettime(CLOCK_MONOTONIC, &ts_end);
	// timespec_sub(&ts_end, &ts_start);
	// total_time += ts_end.tv_nsec;
	// total_time /= (1000 * 1000);
	// avg_time = (float)total_time / (float)test_counts;
	// result = CIRCLE_BUFFER_SIZE * 1000  / (avg_time * 1024 * 1024);
	// threadLogger("** Avg read time device %s, total time %ld ms, avg_time = %f ms, BW = %f MB/s \n",
	// 	writeDevice, total_time, avg_time, result);

#if 0
    // 记录结束时间
    rc = clock_gettime(CLOCK_MONOTONIC, &ts_end);
    if (rc != 0) {
        perror("clock_gettime");
        return NULL;
    }

    // 计算总时间（纳秒）
    struct timespec ts_diff;
    timespec_sub2(&ts_diff, &ts_end, &ts_start);
    total_time_ns = ts_diff.tv_sec * 1000000000L + ts_diff.tv_nsec;

    // 计算平均时间（毫秒）
    avg_time_ms = (float)total_time_ns / (test_times * 1000000.0f);

    // 计算带宽（MB/s）
    bandwidth_mb_s = (float)(CIRCLE_BUFFER_SIZE * test_times) / (total_time_ns / 1000000000.0f) / (1024 * 1024);

    // 输出结果
    threadLogger("** Avg write time device %s, total time %.3f ms, avg_time = %.3f ms, BW = %.3f MB/s \n",
           writeDevice, (float)total_time_ns / 1000000.0f, avg_time_ms, bandwidth_mb_s);
#endif


	close(fpga_fd);
	free(allocated);

	// if (rc < 0)
	// 	return rc;
	// /* treat underflow as error */
	// return underflow ? -EIO : 0;

	return NULL;
}

#if 0
void* write_xdma_data2(void* arg)
{


	register uint64_t i;
	ssize_t rc;
	// uint64_t apt_loop = aperture ? (size + aperture - 1) / aperture : 0;
	char *buffer = NULL;
	char *allocated = NULL;
	struct timespec ts_start, ts_end;
	// int infile_fd = -1;
	// int outfile_fd = -1;
	// int fpga_fd = open(devname, O_RDWR);
	int fpga_fd;

	long total_time = 0;
	float result;
	float avg_time = 0;
	int xdma_user_fd = open(USER_DEVICE, O_RDWR);
	void *map_base;
	void *write_base;
	uint64_t j;
	// uint64_t len = size;
	char *buf = buffer;
	int k;
	static uint32_t write_buf[SEND_LEN];
	char *pstr = "1212113131";
	register uint32_t tmp =  0;
	char *file_name = "cnt";
	FILE *fs;
	int send_cnt;
	volatile write2fpga_t fpga_val,last_fpga_val;
	int pagesize = getpagesize();
	long test_times = 0;
	long test_counts = 0;

	ReadParams *readParams = (ReadParams*)arg;
	test_times = readParams -> times;
	fpga_fd = open(readParams -> device_r, O_RDWR);

	if (fpga_fd < 0) 
	{
		fprintf(stderr, "unable to open device %s, %d.\n",
			readParams -> device_r, fpga_fd);
		perror("open device");
		return NULL;
	}
	if (xdma_user_fd < 0) 
	{
		fprintf(stderr, "unable to open device %s, %d.\n",
		USER_DEVICE, xdma_user_fd);
		perror("open device");
		return NULL;
	}
	map_base = mmap(0, MAP_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED, xdma_user_fd, 0);
	if (map_base == (void *)-1)
	{
		perror("map_base err\n");
		return NULL;
	}



	
   WRITE_DATA32(map_base + 4,1);
//    threadLogger("read control reg:%x\n",READ_DATA32(map_base + 4));

	// if (infname) 
	// {
	// 	infile_fd = open(infname, O_RDONLY);
	// 	if (infile_fd < 0) 
	// 	{
	// 		fprintf(stderr, "unable to open input file %s, %d.\n",
	// 			infname, infile_fd);
	// 		perror("open input file");
	// 		rc = -EINVAL;
	// 		goto out;
	// 	}
	// }
	// if (ofname) 
	// {
	// 	outfile_fd = open(ofname, O_RDWR | O_CREAT | O_TRUNC | O_SYNC,
	// 		 0666);
	// 	if (outfile_fd < 0) 
	// 	{
	// 		fprintf(stderr, "unable to open output file %s, %d.\n",ofname, outfile_fd);
	// 		perror("open output file");
	// 		rc = -EINVAL;
	// 		goto out;
	// 	}
	// }
	posix_memalign((void **)&allocated, pagesize  /*alignment */ , SEND_LEN * 4);
	if (!allocated) 
	{
		// fprintf(stderr, "OOM %lu.\n", size + 4096);
		rc = -ENOMEM;
		// goto out;
	}
	threadLogger(".....allocated:%lx\n",(long)allocated);

	// buffer = allocated + offset;
	// if (verbose)
	// 	fprintf(stdout, "host buffer 0x%lx = %p\n",
	// 	size + 4096, buffer); 

	// if (infile_fd >= 0) 
	// {
	// 	rc = read_to_buffer(infname, infile_fd, buffer, size, 0);
	// 	if (rc < 0)
	// 		goto out;
	// }
	// buf = buffer;
	
	rc = 0;

	char *ptr = write_buf;
	for (int lp = 0; lp < SEND_LEN/2; lp++) {
		memcpy(ptr, "ab4321cd", 8);
		ptr += 8;
	}

	threadLogger("write thread test started...\n");
	rc = clock_gettime(CLOCK_MONOTONIC, &ts_start);
	for(test_counts = 1; test_counts <= test_times; test_counts++)
	{

		fpga_val.err = 0;

		// for(i = 0;i < SEND_LEN;i++)
		// {
		// 	write_buf[i] = tmp;
		// 	tmp++;
		// }
		// threadLogger("begin to write data to %s, fd %d, len %d\n", devname, fpga_fd, SEND_LEN * 4);
		rc = write(fpga_fd, write_buf, SEND_LEN * 4);
		// threadLogger("write return %d\n", rc);
		if(rc < 0)
		{
			perror("fpga_fd write err\n");
			return -1;
		}

		if(test_counts % 1000 == 0){
			threadLogger("write thread running, count[%ld/%ld]\n", test_counts, test_times);
		}
	// 	last_fpga_val.total =  fpga_val.total ;
	// 	last_fpga_val.err =  fpga_val.err ;
	// 	last_fpga_val.delay =  fpga_val.delay ;
	// //	threadLogger("####last fpag info errr....total:%x,err:%x,delay:%x\n",last_fpga_val.total,last_fpga_val.err,last_fpga_val.delay);

	// 	fpga_val.total = READ_DATA32(map_base + 0x44);
	// 	fpga_val.err = READ_DATA32(map_base + 0x54);
	// 	fpga_val.delay = READ_DATA32(map_base + 0x64);

	// 	if((fpga_val.total - last_fpga_val.total != SEND_LEN) || \
	// 		( fpga_val.delay - last_fpga_val.delay != 1) || \
	// 		(fpga_val.err != last_fpga_val.err)
	// 		)
	// 	{
	// 			//threadLogger("####fpag info errr....total:%x,err:%x,delay:%x\n",fpga_val.total,fpga_val.err,fpga_val.delay);
	// 			//threadLogger("####last fpag info errr....total:%x,err:%x,delay:%x\n",last_fpga_val.total,last_fpga_val.err,last_fpga_val.delay);
	// 		fpga_val.err++;
	// 		if(fpga_val.err >= SEND_CNT_MAX)
	// 			fpga_val.err = SEND_CNT_MAX;
	// 	} 


	// 	//threadLogger("fpga_fd write success\n");
	// 	threadLogger("err_cnt:%u,send_cnt:%u,err rate:%f\n",fpga_val.err_cnt,SEND_CNT_MAX,\
	// 				(float)(fpga_val.err_cnt / SEND_CNT_MAX));
	// 	threadLogger("####last       fpag info....total:%x,err:%x,delay:%x\n",last_fpga_val.total,last_fpga_val.err,last_fpga_val.delay);
	// 	threadLogger("####fpag info....total:%x,err:%x,delay:%x\n",fpga_val.total,fpga_val.err,fpga_val.delay);
		
	}
	rc = clock_gettime(CLOCK_MONOTONIC, &ts_end);
	timespec_sub(&ts_end, &ts_start);
	total_time += ts_end.tv_nsec;
	total_time /= (1000 * 1000);
	avg_time = (float)total_time / (float)test_counts;
	result = (sizeof(write_buf[0]) * SEND_LEN * 1000) / (avg_time * 1024 * 1024);
	threadLogger("** Avg write time device %s, total time %ld ms, avg_time = %f ms, BW = %f MB/s \n",
		readParams -> device_r, total_time, avg_time, result);

	//goto todo;


	close(fpga_fd);
	close(xdma_user_fd);
	// if (infile_fd >= 0)
	// 	close(infile_fd);
	// if (outfile_fd >= 0)
	// 	close(outfile_fd);
	free(allocated);
	threadLogger("write thread test ended...\n");

	return rc;
}
#endif



/**
 * demo: 从pcie读取4096 Bytes的数据，再写回PCIE
 */
// int main(int argc, char *argv[])
int main()
{
    // long times;
    // times = atol(argv[1]);

	sem_t sem_read_ready;
	// sem_t sem_full;

	sem_init(&sem_read_ready, 0, 0);
	// sem_init(&sem_read_ready, 0, 1);
	// sem_init(&sem_full, 0, 0);

	ReadParams readParams;
	WriteParams writeParams;

	readParams.device_r = DEVICE_NAME_DEFAULT_READ;
	// readParams.times = times;
	readParams.sem_read_ready = sem_read_ready;
	// readParams.sem_full = sem_full;

	writeParams.device_w = DEVICE_NAME_DEFAULT_WRITE;
	// writeParams.times = times;
	writeParams.sem_read_ready = sem_read_ready;
	// writeParams.sem_full = sem_full;

    uint64_t address = 0;
    uint64_t aperture = 0;
	// uint64_t size = SIZE_DEFAULT;
	uint64_t size = 4096;
	uint64_t offset = 0;
	uint64_t count = COUNT_DEFAULT;
    int ret = 0;
    int i = 0;

	// threadLogger("version: sem_t v2...\n");
	printf("version: sem_t + 4K data v4...\n");

	pthread_t writeThread;
	pthread_t readThread;
	pthread_t loggerThread;

    init_log_queue();

    pthread_create(&loggerThread, nullptr, logger_thread, nullptr);
	pthread_create(&writeThread, NULL, write_xdma_data, &writeParams);
	pthread_create(&readThread, NULL, read_xdma_data, &readParams);
	
    pthread_join(loggerThread, nullptr);
    pthread_join(writeThread, NULL);
    pthread_join(readThread, NULL);

	sem_destroy(&sem_read_ready);
	// sem_destroy(&sem_full);


    return 0;
}