#include <assert.h>
#include <errno.h>
#include <fcntl.h>
#include <getopt.h>
#include <limits.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <time.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/mman.h>
#include <math.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <chrono>

#include "cdev_sgdma.h"

#include <pthread.h>



#include "xdma_api_linux.h"

#define READ_DATA_LOG_FILE   	"/home/nvidia/workspace/storage/readDataLog.bin"



void* read_thread(void* arg){
	XW_BUFF recv_buf[64];
	int recv_buf_size;
	size_t recv_counter;
	size_t recv_overflow = 0;
	int chan = 0;
	int devId = 0;
	int status = 0;
	int i = 0;
	int j = 0;
	unsigned int registerData;

	size_t redvLen = 0;
	size_t recordLen = 512 * 1024 * 1024;
	char* recordBuffer = NULL;
	char* recordPtr;
	FILE* readLogFile;
    
    recordBuffer = (char*)malloc(recordLen);
    if(recordBuffer == NULL){
        printf("failed to malloc recordBuffer...\n");
    }
    recordPtr = recordBuffer;

	Dev_linux_read_bar0(0, 0x2030, &registerData);
	printf("reg[0x2030]: [0x%04X]...\n", registerData);

    Dev_linux_write_bar0(0, 0x2030, 1);
	
	Dev_linux_read_bar0(0, 0x2030, &registerData);
	printf("reg[0x2030]: [0x%04X]...\n", registerData);
	
    if(Dev_linux_dma_start(0, 0)){
        printf("Failed to start dma \n");
        // free buffer
        // return -1;
        return nullptr;
    }
    printf("call Dev_linux_dma_start end\n");
    
	auto readStart = std::chrono::high_resolution_clock::now();
	auto readEnd = std::chrono::high_resolution_clock::now();
    recv_counter = 0;
	for(;;){
		if(redvLen == 0){
			readStart = std::chrono::high_resolution_clock::now();
		}
		if(redvLen >= recordLen){
			readEnd = std::chrono::high_resolution_clock::now();
            readLogFile = fopen(READ_DATA_LOG_FILE, "wb");
			if(!readLogFile) {
				printf("[Read_Thread]: failed to open READ_DATA_LOG_FILE...\n");
				fclose(readLogFile);
			}
			fwrite(recordBuffer, 1, redvLen, readLogFile);
			fclose(readLogFile);
            fflush(readLogFile);
			auto readDuration = std::chrono::duration_cast<std::chrono::microseconds>(readEnd - readStart);
			printf("record [%lld] bytes data [%ld]us...\n", redvLen, readDuration.count());

            recordPtr = recordBuffer;
            redvLen = 0;
            //sleep(2);
			break;
		}

		for(chan = 0; chan < 1; chan++){
			recv_buf_size = 64;
			status = Dev_linux_recv(devId, chan, recv_buf, (unsigned int *)&recv_buf_size);
            switch(status){
				case XW_API_STATUS_OK:
					recv_counter++;
					for(i = 0; i < recv_buf_size; i++){
						// 收到的数据和长度为recv_buf[i].pData,长度为recv_buf[i].len
						printf("recv_buf[%d/%d], %d bytes\n", i, recv_buf_size, recv_buf[i].len);
						// for(j = 0; j < 32; j++){
						// 	printf("0x%02X ", (char*)recv_buf[i].pData + j);
						// }
						// printf("\n");

						if (redvLen + recv_buf[i].len <= recordLen) {
							redvLen += recv_buf[i].len;
                            // printf("===%p %p, len %d\n", recordPtr, (char*)recv_buf[i].pData, recv_buf[i].len);
							memcpy(recordPtr, (char*)recv_buf[i].pData, recv_buf[i].len);
                            // printf("after memcpy\n");
							recordPtr += recv_buf[i].len;
						} else {
							// 开始存储
						}
					}
					break;
				case XW_API_STATUS_RING_OVERFLOW:
					recv_counter++;
			        recv_overflow++;
                   for(i = 0; i < recv_buf_size; i++){
						// 收到的数据和长度为recv_buf[i].pData,长度为recv_buf[i].len
						printf("recv_buf[%d/%d], %d bytes, overflow %d\n", i, recv_buf_size, recv_buf[i].len, recv_overflow);
						// for(j = 0; j < 32; j++){
						// 	printf("0x%02X ", (char*)recv_buf[i].pData + j);
						// }
						// printf("\n");
						
						if (redvLen + recv_buf[i].len <= recordLen) {
							redvLen += recv_buf[i].len;
                            // printf("===%p %p, len %d\n", recordPtr, (char*)recv_buf[i].pData, recv_buf[i].len);
							memcpy(recordPtr, (char*)recv_buf[i].pData, recv_buf[i].len);
                            // printf("after memcpy\n");
							recordPtr += recv_buf[i].len;
						} else {
							// 开始存储
						}
					}
					break;
				case XW_API_STATUS_RING_PENDING:
					break;

				default:
					break;
			}

		}

		// 如果没有数据，则出让CPU，避免死循环
		if(recv_counter == 0){
			usleep(500);
		}
	}

    Dev_linux_dma_stop(0, 0);
}



int main(){
	DEVICES_INF *dev_inf = (DEVICES_INF *)malloc(sizeof(DEVICES_INF));

	int tmp_id = 0;
    pthread_t readThread;

	Dev_linux_find(dev_inf);
	if(dev_inf -> dev_num < 1){
		printf("Can not find xdma devices\n");
		return -1;
	}

	// 打开PCIE板卡
	if(Dev_linux_open(tmp_id) < 0){
		printf("Failed to open devices \n");
		return -1;
	} else {
        printf("open devices success \n");
    }

	// 此处创建一个接收线程，循环调用函数Dev_linux_recv
	pthread_create(&readThread, NULL, read_thread, NULL);
	pthread_join(readThread, NULL);

	Dev_linux_close(tmp_id);

    free(dev_inf);
	return 0;
}