// linux 版本 XDMA驱动封装，避免windows编译出错
#ifndef _WIN32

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

#include "cdev_sgdma.h"
#include "xdma_api_linux.h"

#include <pthread.h>
#if 0
//#include "cdev_sgdma.h"

#include "ss_api.h"
#include "xdma_api.h"
#include "xdma_func.h"

/*bob 20191017 for C2H revice ring buffer function*/
enum xdma_ring_trans_state {
    RING_TRANS_OK = 0,          //返回有效的数据块
    RING_TRANS_INITIALIZING,    //DMA初始化中
    RING_TRANS_FAILED,          //DMA错误
    RING_TRANS_OVERRUN,         //DMA缓存已满，有数据将被覆盖
    RING_TRANS_PENDING          //DMA运行中，但没有接收到数据
};
 
#define XDMA_TRANSFER_MAX_DESC (2048)
struct ring_xdma_result {
    uint32_t status;
    uint32_t length;
} __packed;
struct xdma_ring_trans_ioctl
{
    uint32_t version;
    uint32_t block_size;
    uint32_t rx_index;
    uint32_t invalid_index;
    uint32_t ready_count;
    uint32_t free_count;
    uint32_t invalid_count;
    uint32_t pending_count;
    uint32_t block_count;

    // 添加以适应新的xdma驱动版本
    uint32_t last_completed_sesc_count;
    uint32_t completed_desc_count;

    enum xdma_ring_trans_state status;  //defined from xdma_ring_trans_state
    struct ring_xdma_result results[XDMA_TRANSFER_MAX_DESC];
};
/*bob 20191017*/

/*bob 20191017 for C2H revice ring buffer function*/
#define IOCTL_XDMA_TRANS_START   _IOW('q', 7, struct xdma_ring_trans_ioctl *)
#define IOCTL_XDMA_TRANS_STOP    _IOW('q', 8, struct xdma_ring_trans_ioctl *)
#define IOCTL_XDMA_TRANS_GET     _IOR('q', 9, struct xdma_ring_trans_ioctl *)
#define IOCTL_XDMA_TRANS_SET     _IOW('q', 10, struct xdma_ring_trans_ioctl *)
#define IOCTL_XDMA_STATUS        _IOW('q', 11, struct xdma_ring_trans_ioctl *)
#define IOCTL_XDMA_INIT_BUFF	 _IOW('q', 12, struct xdma_ring_trans_ioctl *)
/*bob 20191017*/
#endif

// /* ltoh: little to host */
// /* htol: little to host */
// #if __BYTE_ORDER == __LITTLE_ENDIAN
// #define ltohl(x)       (x)
// #define ltohs(x)       (x)
// #define htoll(x)       (x)
// #define htols(x)       (x)
// #elif __BYTE_ORDER == __BIG_ENDIAN
// #define ltohl(x)     __bswap_32(x)
// #define ltohs(x)     __bswap_16(x)
// #define htoll(x)     __bswap_32(x)
// #define htols(x)     __bswap_16(x)
// #endif

// #define CHANNEL_BUFFER_SIZE (0x10000000*2)  // 256M

// // 注意：光纤卡项目要用2M，创信特使用的是2M接收buffer，1M会有问题
// #define CHANNEL_BLOCK_SIZE  (1048576*2)     // 1M
// #define MAP_SIZE            (64*1024UL)     // 要读写0xF004寄存器，由32K扩展到64K
// #define MAP_MASK            (MAP_SIZE - 1)

// #define XDMA_DEVICE_MAX     (2)
// #define XDMA_CHANNELS_MAX   (4)
// #define DEV_PATH_LEN        (128)


// static int c2h_fd[XDMA_DEVICE_MAX][XDMA_CHANNELS_MAX];
// static int h2c_fd[XDMA_DEVICE_MAX][XDMA_CHANNELS_MAX];
// static int user_fd[XDMA_DEVICE_MAX];
// static int control_fd[XDMA_DEVICE_MAX];

// static unsigned char *c2h_rx_buffer_map[XDMA_DEVICE_MAX][XDMA_CHANNELS_MAX][CHANNEL_BUFFER_SIZE/CHANNEL_BLOCK_SIZE];
// //static unsigned char *c2h_map_base[XDMA_DEVICE_MAX*XDMA_CHANNELS_MAX];
// //static unsigned char *h2c_map_base[XDMA_DEVICE_MAX*XDMA_CHANNELS_MAX];
// static unsigned char *user_map_base[XDMA_DEVICE_MAX];
// static unsigned char *control_map_base[XDMA_DEVICE_MAX];
// static int xdma_opened[XDMA_DEVICE_MAX] = {0, 0};

// static void dev_linux_api_init(int id);

// //xdma工作状态
// enum xdma_status {
//     XDMA_STATUS_STOP = 0,    //DMA停止状态
//     XDMA_STATUS_BUSY,        //DMA工作忙状态
//     XDMA_STATUS_IDLE,        //DMA空闲状态
//     XDMA_STATUS_ERROR        //DMA出错误状态
// };

// //xdma信息
// typedef struct XDMA_INFO{
//     unsigned int ring_num_blocks[4];
//     unsigned int ring_block_size[4];
//     unsigned int descriptor_bytes[4];

//     unsigned int h2c_enable[4];     // enable标识
//     unsigned int c2h_enable[4];     // enable标识
    
//     char version[8];        // v2020.1.06
//     char compiled_date[32]; // compiled date: Nov  8 2019, 10:02:30

//     // PCIE information
//     unsigned long busNumber;
//     unsigned long slotNumber;
//     unsigned short funcNumber;
//     unsigned short devNumber;
// }xdma_info;

// #if 1
// #define MAX_PATH            (260)

// //数据结构
// typedef struct {
//     void *pData;                                    // 该指针不用考虑空间分配和释放
//     unsigned int len;
// }XW_BUFF;

// #define XW_DATA_MAX_SIZE 64
// typedef struct {
//     int status;         // xdma ring 当前状态
//     unsigned int num;   // 传入时指定表明要获取的个数，付出时表明实际有效数目
//     XW_BUFF data[XW_DATA_MAX_SIZE];  // 数目由num来指定
// }XW_MULTI_BUFF;

// typedef struct {
//     int dev_num;                                    //设备个数
//     char dev_path[XDMA_DEVICE_MAX][MAX_PATH + 1];    //设备路径
// } DEVICES_INF;
// #endif

#define XW_API_STATUS_OK 				0
#define XW_API_STATUS_RING_OVERFLOW 	8
#define XW_API_STATUS_RING_PENDING 		9
#define XW_API_STATUS_RING_ERROR 		10
#define READ_DATA_LOG_FILE   			"/home/nvidia/workspace/storage/readDataLog.bin"

//static uint32_t ready_count = 0;
//static uint32_t pending_count = 0;


static struct option const long_opts[] = {
    {"read", no_argument, NULL, 'r'},
    {"write", no_argument, NULL, 'w'},
    {0, 0, 0, 0}
};

static inline void write_register_32bit(void *addr, uint32_t value)
{
    /* swap 32-bit endianess if host is not little-endian */
    value = htoll(value);
    *((uint32_t *) addr) = value;
}

static inline uint32_t read_register_32bit(void *addr)
{
    uint32_t read_result = 0;
    read_result = *((uint32_t *) addr);
    /* swap 32-bit endianess if host is not little-endian */
    read_result = ltohl(read_result);
    return read_result;
}

/*
    查找设备
    获取PCIE设备个数及设备路径。    
    实际实现中设备路径未用，主要是获取当前PCIE设备个数。
*/
void Dev_linux_find(DEVICES_INF *dev_inf)
{
    dev_inf->dev_num = 0;
    
    if (access("/dev/xdma0_c2h_0", F_OK) == 0) {
        dev_inf->dev_num = 1;    // /dev/xdma0_*对应目前只使用一张采集卡状态
    }
    
    if (access("/dev/xdma1_c2h_0", F_OK) == 0) {
        dev_inf->dev_num = 2;    // 最多支持两张卡，后面再完善
    }
printf("enter Dev_linux_find, found num %d XDMA.\n", dev_inf->dev_num);
}

/*
    打开设备
    windows是通过CreateFile()函数打开各c2h、h2c、user、control句柄，方便后续的IO操作。
    linux的话需要确认怎么进行c2h、h2c、user、control的操作。
*/
int Dev_linux_open(int id)
{
    char dev_path_c2h[DEV_PATH_LEN];
    char dev_path_h2c[DEV_PATH_LEN];
    char dev_path_user[DEV_PATH_LEN];
    char dev_path_ctl[DEV_PATH_LEN];
    int channel = 0;
    int rc = 0;
    int pagesize = getpagesize();
    struct xdma_ring_trans_ioctl ring_trans;

    if ( xdma_opened[id]) return 0;
    dev_linux_api_init(id);

    /* open c2h */
    for(channel=0; channel<XDMA_CHANNELS_MAX; channel++)
    {
        snprintf(dev_path_c2h, sizeof(dev_path_c2h), "/dev/xdma%d_c2h_%d", id, channel);
        c2h_fd[id][channel] = open(dev_path_c2h, O_RDWR | O_NONBLOCK);
        if(c2h_fd[id][channel]  < 0)
        {
            printf("open device %d chan %d dev_path_c2h %s fail.\n", id, channel, dev_path_c2h);
            //return XW_API_STATUS_OPEN_ERROR;
        } else {
        #if 0
            c2h_map_base[id+channel] = (unsigned char *)mmap(0, CHANNEL_BUFFER_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED, c2h_fd[id][channel], 0);
            if(c2h_map_base[id+channel] == (void *)-1){
                printf("Failed to mmap c2h device id %d chan %d\n", id, channel);
                //return XW_API_STATUS_OPEN_ERROR;
            }
        #endif

            // 初始化xdma rx buffer
            memset(&ring_trans, 0, sizeof(struct xdma_ring_trans_ioctl));
            ring_trans.block_size = CHANNEL_BLOCK_SIZE;
            ring_trans.block_count = CHANNEL_BUFFER_SIZE / CHANNEL_BLOCK_SIZE;

            rc = ioctl(c2h_fd[id][channel], IOCTL_XDMA_INIT_BUFF, &ring_trans);  //close时释放
            if (rc == 0) {
                printf("IOCTL_XDMA_INIT_BUFF succesful.\n");
            } else {
                printf("ioctl(IOCTL_XDMA_INIT_BUFF) failed= %d\n", rc);
                //return XW_API_STATUS_OPEN_ERROR;
            }

            //pDMABufBase = (unsigned char *)mmap(0, dma_buf_size, PROT_READ | PROT_WRITE, MAP_SHARED,dev_fd, DMA_BUFF_OFFSET);
            //printf("pDMABufBase %p.\n", pDMABufBase);
            // 只需要初始化一次
            if (c2h_rx_buffer_map[id][channel][0] == (void *)-1) {
                for(int i = 0; i < ring_trans.block_count; i++) {
                    // c2h_rx_buffer_map[id][channel][i] = (char *)mmap(0, ring_trans.block_size, PROT_READ | PROT_WRITE, MAP_SHARED, c2h_fd[id][channel], i * pagesize);
                    c2h_rx_buffer_map[id][channel][i] = (unsigned char *)mmap(0, ring_trans.block_size, PROT_READ | PROT_WRITE, MAP_SHARED, c2h_fd[id][channel], i * pagesize);
                    //printf("pDMAResult %p.\n", c2h_rx_buffer_map[id][i]);
                    // if (c2h_rx_buffer_map[id][channel][i] == MAP_FAILED) {
					// 	printf("c2h_rx_buffer_map[id][channel][i]: chan %d, i %d mmap fail\n", channel, i);
                   	// }
                    // printf("c2h_rx_buffer_map[id][channel][i]: chan %d, i %d value %p\n", channel, i, c2h_rx_buffer_map[id][channel][0]);
                }
            }
        }
    }

    /* open h2c */
    for(channel=0; channel<XDMA_CHANNELS_MAX; channel++)
    {
        snprintf(dev_path_h2c, sizeof(dev_path_h2c), "/dev/xdma%d_h2c_%d", id, channel);
        h2c_fd[id][channel] = open(dev_path_h2c, O_RDWR | O_NONBLOCK);
        if(h2c_fd[id][channel]  < 0)
        {
            printf("open device %d chan %d dev_path_h2c %s fail.\n", id, channel, dev_path_h2c);
            //return XW_API_STATUS_OPEN_ERROR;
        }
    }
    
    /* open user */
    snprintf(dev_path_user, sizeof(dev_path_user), "/dev/xdma%d_user", id);
    user_fd[id] = open(dev_path_user, O_RDWR | O_NONBLOCK);
    if(user_fd[id] < 0)
    {
        printf("open device %d chan %d dev_path_user %s fail.\n", id, channel, dev_path_user);
        //return XW_API_STATUS_OPEN_ERROR;
    }
    user_map_base[id] = (unsigned char *)mmap(0, MAP_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED, user_fd[id], 0);
    if(user_map_base[id] == (void *)-1){
        printf("Failed to mmap user register\n");
        //return XW_API_STATUS_OPEN_ERROR;
    }

    /* open control */
    snprintf(dev_path_ctl, sizeof(dev_path_ctl), "/dev/xdma%d_control", id);
    control_fd[id] = open(dev_path_ctl, O_RDWR | O_NONBLOCK);
    if(control_fd[id] < 0)
    {
        printf("open device %d chan %d dev_path_ctl %s fail.\n", id, channel, dev_path_ctl);
        //return XW_API_STATUS_OPEN_ERROR;
    }
    control_map_base[id] = (unsigned char *)mmap(0, MAP_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED, control_fd[id], 0);
    if(control_map_base[id] == (void *)-1){
        printf("Failed to mmmap control register\n");
        //return XW_API_STATUS_OPEN_ERROR;
    }
        
    xdma_opened[id] = 1;
    
    return 0;
}

static void dev_linux_api_init(int id)
{
    int channel = 0;
    int i = 0;
    
    for(channel=0; channel<XDMA_CHANNELS_MAX; channel++) {
        h2c_fd[id][channel] = -1;
        c2h_fd[id][channel] = -1;
        //c2h_map_base[id+channel] = (void *)-1;

        for (i=0; i<CHANNEL_BUFFER_SIZE/CHANNEL_BLOCK_SIZE; i++) {
            // c2h_rx_buffer_map[id][channel][i] = (void *)-1;
            c2h_rx_buffer_map[id][channel][i] = (unsigned char *)-1;
        }        
    }

    user_fd[id] = -1;
    // user_map_base[id] = (void *)-1;
    user_map_base[id] = (unsigned char *)-1;
    control_fd[id] = -1;
    // control_map_base[id] = (void *)-1;
    control_map_base[id] = (unsigned char *)-1;
}

/*
    关闭设备
*/
int Dev_linux_close(int id)
{
    int channel = 0;
    int i = 0;

    if (!xdma_opened[id]) return 0;

    for(channel=0; channel<XDMA_CHANNELS_MAX; channel++)
    {
        if (c2h_fd[id][channel] != -1) close(c2h_fd[id][channel]);
        if (h2c_fd[id][channel] != -1) close(h2c_fd[id][channel]);
        //if (c2h_map_base[id+channel] != -1) munmap(c2h_map_base[id+channel], CHANNEL_BUFFER_SIZE);
//        munmap(h2c_map_base[id+channel], MAP_SIZE);

        for (i=0; i<CHANNEL_BUFFER_SIZE/CHANNEL_BLOCK_SIZE; i++) {
            if (c2h_rx_buffer_map[id][channel][i] != (void *)-1) munmap(c2h_rx_buffer_map[id][channel][i], CHANNEL_BLOCK_SIZE);
        }
    }

    if (user_map_base[id] != (void *)-1) munmap(user_map_base[id], MAP_SIZE);
    if (control_map_base[id] != (void *)-1) munmap(control_map_base[id], MAP_SIZE);
    if (user_fd[id] != -1) close(user_fd[id]);
    if (control_fd[id] != -1) close(control_fd[id]);

    dev_linux_api_init(id);
    
    xdma_opened[id] = 0;

    return 0;
}

/*
    重置设备
    
    先Dev_close()，再Dev_open()
*/
int Dev_linux_reset(int id)
{
printf("enter Dev_linux_reset\n");
    if (0) {//is_open) {
        Dev_linux_close(id);
        usleep(1000);
    }
    
    return Dev_linux_open(id);
}

/*
    读、写XDMA user寄存器
    int id--多个设备的设备序号
    int offset--寄存器地址
    unsigned int *pdata--存放寄存器值的指针
    返回值--执行结果
*/
int Dev_linux_read_bar0(int id, int offset, unsigned int *pdata)
{
    if(user_map_base[id] == (void *)-1 || user_map_base[id]== NULL) {
        Dev_linux_open(id);
    }

    if(user_map_base[id] == (void *)-1 || user_map_base[id]== NULL) {
        printf("ERROR user_map_base is NULL, id = %d, offset = 0x%x.\n", id, offset);
        return -1;
    }

    // 用光纤卡来测试非光纤卡
    #if 0
    if (offset == 0x0014) {
        *pdata = 0x01;
        return 0;
    } else if (offset == 0x0008) {
        *pdata = 0x11;
        return 0;
    }
    #endif
    
    *pdata = read_register_32bit(user_map_base[id] + offset);

    return 0;
}
int Dev_linux_write_bar0(int id, int offset, unsigned int data)
{
    write_register_32bit(user_map_base[id] + offset, data);
    
    return 0;
}

/*
    读写XDMA control寄存器
    int id--多个设备的设备序号
    int offset--寄存器地址
    unsigned int data--数据值
    返回值--执行结果
*/
int Dev_linux_read_control(int id, int offset, unsigned int *pdata)
{
    *pdata = read_register_32bit(control_map_base[id] + offset);
    
    return 0;
}
int Dev_linux_write_control(int id, int offset, unsigned int data)
{
    write_register_32bit(control_map_base[id] + offset, data);
    
    return 0;
}

int Dev_linux_dma_stop(int id, int channel)
{
    uint32_t block_size = CHANNEL_BLOCK_SIZE;//8388608;  //8M
    uint32_t dma_buf_size = CHANNEL_BUFFER_SIZE;
    int ret = 0;
    struct xdma_ring_trans_ioctl ring_trans;

    memset(&ring_trans, 0, sizeof(struct xdma_ring_trans_ioctl));
    ring_trans.block_size = block_size;
    ring_trans.block_count = dma_buf_size / block_size;

    ret = ioctl(c2h_fd[id][channel], IOCTL_XDMA_TRANS_STOP, &ring_trans);
    if (ret != 0)
        printf("Dev_linux_dma_stop devId %d chan %d, return %d.\n", id, channel, ret);

    return ret;
}

/*
    启停xdma引擎
    XDMA c2h引擎的启停由用户可控制。
    启动时会先初始化引擎的ring，并启动引擎；
    停止时只需关闭引擎即可。
*/
int Dev_linux_dma_start(int id, int channel)
{
    uint32_t block_size = CHANNEL_BLOCK_SIZE;
    uint32_t dma_buf_size = CHANNEL_BUFFER_SIZE;
    int ret = 0;
    struct xdma_ring_trans_ioctl ring_trans;

    // 多次dma start会返回出错，此处先stop
    Dev_linux_dma_stop(id, channel);

    memset(&ring_trans, 0, sizeof(struct xdma_ring_trans_ioctl));
    ring_trans.block_size = block_size;
    ring_trans.block_count = dma_buf_size / block_size;

    ret = ioctl(c2h_fd[id][channel], IOCTL_XDMA_TRANS_START, &ring_trans);
    if (ret != 0)
        printf("Dev_linux_dma_start devId %d chan %d, c2h%d_fd %d, block_size %d, block_count %d,  return %d.\n", id, channel, channel, c2h_fd[id][channel], ring_trans.block_size, ring_trans.block_count, ret);

    return ret;
}

/*
    驱动接收数据信息    
    windows xdma result是没有映射到用户空间，所以是通过ioctl来获取有数据的描述符数据指针，可一次获取多个。
    linux如果将xdma result及描述符映射了的话，可直接在应用层操作。
*/
int Dev_linux_recv(int id, int channel, XW_BUFF *pData, unsigned int *pSize)
{
    int ret = 0;
    int rs = 0;
    int i = 0;
    uint32_t data_size = *pSize;
    struct xdma_ring_trans_ioctl ring_trans;

    *pSize = 0;
    if (c2h_fd[id][channel] == -1) {
        return XW_API_STATUS_RING_ERROR;
    }

    rs = ioctl(c2h_fd[id][channel], IOCTL_XDMA_TRANS_GET, &ring_trans);
    if (rs) {
        printf("ioctl(IOCTL_XDMA_TRANS_GET) failed %d, devId %d chan %d.\n", rs, id, channel);
        return XW_API_STATUS_RING_ERROR;
    }
//printf("Dev_linux_recv status %d, ready_count %d.\n", ring_trans.status, ring_trans.ready_count);
    
    switch (ring_trans.status) {
        case RING_TRANS_FAILED:
            return XW_API_STATUS_RING_ERROR;
    
        case RING_TRANS_OK:
            ret = XW_API_STATUS_OK;
            break;
            
        case RING_TRANS_OVERRUN:
            ret = XW_API_STATUS_RING_OVERFLOW;
            break;
        
        case RING_TRANS_PENDING:
            return XW_API_STATUS_RING_PENDING;
            
        case RING_TRANS_INITIALIZING:
            printf("RING_TRANS_INITIALIZING.\n");
            return XW_API_STATUS_RING_ERROR;
        
        default:
            return XW_API_STATUS_RING_ERROR;
    }

    if(ring_trans.ready_count <= 0) {
        //printf("ready_count %d ERROR.\n", ring_trans.ready_count);
        return ret;
    }
    
    if (ring_trans.ready_count > data_size) {
        //printf("#########ring_trans.ready_count %d > pSize %d.#################\n", ring_trans.ready_count, data_size);
        ring_trans.ready_count = data_size; // 最多取64个
    }
    
    for(i=0; i<ring_trans.ready_count; i++) {
        int index = (ring_trans.rx_index + i) % ring_trans.block_count;
        pData[i].pData = (void *)c2h_rx_buffer_map[id][channel][index];
        pData[i].len = ring_trans.results[index].length;
//        ring_trans.results[index].status = 0;
//        ring_trans.results[index].length = 0;
//printf("## i %d, ready_count %d, block_count %d, data_size %d, len %d, rx_index %d ######\n", i, ring_trans.ready_count, ring_trans.block_count, data_size, pData[i].len, ring_trans.rx_index);
        // printf("## %p\n", c2h_rx_buffer_map[id][channel][index]);
        // printf("## i %d, ready_count %d, block_count %d, data_size %d, len %d, rx_index %d ######\n", i, ring_trans.ready_count, ring_trans.block_count, data_size, pData[i].len, ring_trans.rx_index);
    }
    *pSize = i;
    
    ring_trans.invalid_index = ring_trans.rx_index;
    ring_trans.invalid_count = ring_trans.ready_count;
    rs = ioctl(c2h_fd[id][channel], IOCTL_XDMA_TRANS_SET, &ring_trans);
    if (rs) {
        printf("ioctl(IOCTL_XDMA_TRANS_SET) failed:%d\n", rs);
    }

    return ret;
}

/*
    驱动发送缓存buffer获取    
    获取各描述符的映射地址，方便发送时API接口先填充数据，然后通过xdma驱动直接发送。
    void *pBuffer，用户空间，比如用户定义的void *pBuffer[1024];信息，用以存放驱动分配的空间
    pSize，pBuffer数组个数，同时返回实际获得的buffer个数；
*/
int Dev_linux_send_buf_get(int id, int channel, void *pBuffer, unsigned int *pSize)
{
    uint32_t dma_buf_size = CHANNEL_BUFFER_SIZE;
    uint32_t block_size = CHANNEL_BLOCK_SIZE;  //1M
    char **ptr = (char **)pBuffer;
    char *pmap = NULL;
    unsigned int size_max = dma_buf_size / block_size;
    unsigned int i = 0;

//    pmap = (char *)mmap(0, dma_buf_size, PROT_READ | PROT_WRITE, MAP_SHARED, h2c_fd[id][channel], 0);
//    if (pmap == NULL) printf("pmap is NULL\n"); 
    
    // 按最小的算
    if (size_max > *pSize) {
        size_max = *pSize;
    }
    for (i=0; i<size_max; i++) {
        // 使用mmap()函数获取连续物理内存
        // ptr[i] = mmap(NULL, CHANNEL_BLOCK_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANON, -1, 0);
        ptr[i] = (char *)mmap(NULL, CHANNEL_BLOCK_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANON, -1, 0);
        //ptr[i] = malloc(CHANNEL_BLOCK_SIZE);
//        ptr[i] = pmap + i*block_size;
//        printf("%d 0x%x\n", i, ptr[i]);
    }
    *pSize = i;
    
    return 0;
}

/*
    驱动发送数据信息
    前面已获取了描述符的映射地址，填充后，通知xdma发送。    
    XW_MULTI_BUFF *pData--存放发送数据，其中：status不用，num表示data个数，
    data[]里存储具体要发送的数据指针及数据长度，数据指针为由驱动获取到的buffer
    返回值--执行结果
*/

int Dev_linux_send_ext(int id, int channel, void *data)
{
    int i = 0;
    int rc = 0;
    XW_MULTI_BUFF *pData = (XW_MULTI_BUFF *)data;

    for (i=0; i<pData->num; i++) {
        // 注：write 函数返回实际写入的字节数
        rc = write(h2c_fd[id][channel], pData->data[i].pData, pData->data[i].len);
        //printf("Dev_linux_send_ext total num %d, write[%d] len %d rc=%d\n", pData->num, i, pData->data[i].len, rc);
        if(rc < 0)
        {
            printf("Dev_linux_send_ext write ERROR, total num %d, write[%d] len %d rc=%d\n", pData->num, i, pData->data[i].len, rc);
            return -1; 
        }    
    }    
    
    return 0;
}

/*
    获取驱动信息
    具体信息参见XDMA_INFO结构，主要有描述符个数、块大小、驱动版本及编译日期、总线号、slot号等。
*/
int Dev_linux_info_get(int id, void *pInfo)
{
    // xdma_info *pinfo = pInfo;
    xdma_info *pinfo = (xdma_info *)pInfo;
    unsigned int xdma_chan_enable = 0;
    
    snprintf(pinfo->compiled_date, sizeof(pinfo->compiled_date), "%s", "2021.07.16");
    snprintf(pinfo->version, sizeof(pinfo->version), "%s", "1.06");
    pinfo->busNumber = 0;
    pinfo->funcNumber = 0;
    pinfo->slotNumber = 0;

    Dev_linux_read_bar0(id, 0x0008, &xdma_chan_enable);
    printf("devId %d: read register 0x0008, xdma_chan_enable 0x%x.\n", id, xdma_chan_enable);    

    // 兼容处理，对于没有读到0x08值的情况，一般是测试时，此处也假定有
    if (xdma_chan_enable == 0) {
        xdma_chan_enable = 0xff;
    }

{
int sn = 0;
// Dev_linux_read_bar0(id, 0x0014, &sn);
Dev_linux_read_bar0(id, 0x0014, (unsigned int *)&sn);
printf("devId %d: read register 0x0014, sn 0x%x.\n", id, sn);    

if (sn == 0 || sn == -1) {
//xdma_chan_enable = 0xFF;
}
sn = 0;
// Dev_linux_read_bar0(id, 0x0018, &sn);
Dev_linux_read_bar0(id, 0x0018, (unsigned int *)&sn);
printf("devId %d: read register 0x0018, sn 0x%x.\n", id, sn);    
}

printf("xdma_chan_enable 0x%x.\n", xdma_chan_enable);    
    for (int i=0; i<4; i++) {
        pinfo->descriptor_bytes[i] = 0;

        if (xdma_chan_enable & (1<<(i+4)))
            pinfo->h2c_enable[i] = 1;
        else
            pinfo->h2c_enable[i] = 0;
        
        if (xdma_chan_enable & (1<<i))
            pinfo->c2h_enable[i] = 1;
        else
            pinfo->c2h_enable[i] = 0;
        pinfo->ring_block_size[i] = CHANNEL_BLOCK_SIZE;
        pinfo->ring_num_blocks[i] = CHANNEL_BUFFER_SIZE / pinfo->ring_block_size[i];
    }
    
    return 0;
}

/*
    不需要支持
    写user，写可非sizeof(int)长度数据
*/
int Dev_linux_write_user(int id, int offset, unsigned int *pdata, unsigned int *plen)
{
    return 0;
}

#if 0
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

	size_t redvLen = 0;
	size_t recordLen = 160 * 1024 * 1024;
	char* recordBuffer = NULL;
	char* recordPtr;
	FILE* readLogFile;
    
    recordBuffer = (char*)malloc(recordLen);
    if(recordBuffer == NULL){
        printf("failed to malloc recordBuffer...\n");
    }
    recordPtr = recordBuffer;

    // Dev_linux_write_bar0(0, 0x2030, 1);
    if(Dev_linux_dma_start(0, 0)){
        printf("Failed to start dma \n");
        // free buffer
        return -1;
    }
    printf("call Dev_linux_dma_start end\n");
    
    recv_counter = 0;
	for(;;){
		if(redvLen >= recordLen){
            readLogFile = fopen(READ_DATA_LOG_FILE, "wb");
			if(!readLogFile) {
				printf("[Read_Thread]: failed to open READ_DATA_LOG_FILE...\n");
				fclose(readLogFile);
			}
			fwrite(recordBuffer, 1, redvLen, readLogFile);
			fclose(readLogFile);
            fflush(readLogFile);
			printf("record [%lld] bytes data...\n", redvLen);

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
#endif


#if 0
void Dev_linux_init(dev_func_t *funcs)
{
    int id = 0;
printf("enter Dev_linux_init\n");

    for (id=0; id<XDMA_DEVICE_MAX; id++) {
        xdma_opened[id] = 0;
        dev_linux_api_init(id);
    }    

    funcs->Dev_find = Dev_linux_find;
    funcs->Dev_open = Dev_linux_open;
    funcs->Dev_close = Dev_linux_close;
    funcs->Dev_read_bar0 = Dev_linux_read_bar0;
    funcs->Dev_reset = Dev_linux_reset;
    funcs->Dev_write_bar0 = Dev_linux_write_bar0;
    funcs->Dev_read_control = Dev_linux_read_control;
    funcs->Dev_write_control = Dev_linux_write_control;
    funcs->Dev_dma_start = Dev_linux_dma_start;
    funcs->Dev_dma_stop = Dev_linux_dma_stop;
    funcs->Dev_recv = Dev_linux_recv;
    funcs->Dev_send_buf_get = Dev_linux_send_buf_get;
    funcs->Dev_send_ext = Dev_linux_send_ext;
    funcs->Dev_info_get = Dev_linux_info_get;
    funcs->Dev_write_user = Dev_linux_write_user;
    funcs->Dev_register_unload = NULL;
printf("exit Dev_linux_init\n");
}
#endif


#if 0
//============test=================
void *xdma_buffer[1024];
int xdma_buffer_size = 1024;
int Api_send_data_test(int id, int channel)
{
    int psize = 1024;
    void **pbuffer = xdma_buffer;
    unsigned int test_buf[64] = {0x01, 0x02, 0x03};
    
    Dev_linux_send_buf_get(id, channel, pbuffer, &xdma_buffer_size);

    Dev_linux_dma_start(id, channel);

    XW_MULTI_BUFF send_data;
    memset(&send_data, 0, sizeof(XW_MULTI_BUFF));
    send_data.num = 64;
    for (int i=0; i<send_data.num; i++) {
        memset(xdma_buffer[i], (unsigned char)i, 1048576);
        send_data.data[i].pData = xdma_buffer[i];
//        printf("send %d 0x%x\n", i, send_data.data[i].pData);
        send_data.data[i].len = 1048576;
    }
    
    Dev_linux_send_ext(id, channel, &send_data);

    Dev_linux_dma_stop(id, channel);
    
    return 0;
}

int SetupDevice(int dev_fd, int channel, int rate)
{
    uint32_t value = 0;

    /*set data tran rate*/
    Dev_linux_write_bar0(0, PCIE_USER_RATE_OFFSET, rate);
    
    /*set force ready mode*/
    Dev_linux_read_bar0(0, PCIE_USER_MODE_OFFSET, &value);
    value |=  0x1 << channel;
    Dev_linux_write_bar0(0, PCIE_USER_MODE_OFFSET, value);

    /*stop trans data*/
    Dev_linux_read_bar0(0, PCIE_USER_SWITCH_OFFSET, &value);
    printf("read switch value:%x, channel:%d\n",value, channel);
    value &= ~(0x1 << channel);
    printf("write switch value:%x\n",value);
    Dev_linux_write_bar0(0, PCIE_USER_SWITCH_OFFSET, value);

    return 0;
}

int WaitDeviceReady(int dev_fd)
{
    int ret = 0;
    int isReady = 0;
    int timeout = DEVICE_READY_TIMEOUT;
    enum xdma_status status;
    memset(&ring_trans, 0, sizeof(struct xdma_ring_trans_ioctl));

    while(timeout--)
    {
        ret = ioctl(dev_fd, IOCTL_XDMA_STATUS, &status);
        if (ret) 
        {
            printf("ioctl(IOCTL_XDMA_TRANS_GET) failed %d\n", ret);
            return -1;      
        }    

        if(status == XDMA_STATUS_BUSY)
        {
            isReady = 1;
            break;
        }
        
        usleep(1000);
    }

    if(isReady)
        return 1;
        
    return 0;   // time out 
}

int GetChannelNum(char *device_name)
{
    int len = strlen(device_name);
    int num = atoi(&device_name[len -1]);

    return num;
}

int Api_recv_data_test(int id, int ch, XW_BUFF *pdata)
{   
    uint32_t block_size = 1048576;//8388608;  //8M
    uint32_t dma_buf_size = CHANNEL_BUFFER_SIZE;
    int pSize = 1024;
    int ret = 0;
    
    if(SetupDevice(user_fd[id], 0, rate))
    {
        printf("SetupDevice failed\n");
        goto close;
    }
    memset(&ring_trans, 0, sizeof(struct xdma_ring_trans_ioctl));
    ring_trans.block_size = block_size;
    ring_trans.block_count = dma_buf_size / block_size;

    printf("ring_trans.block_size:%u\n", ring_trans.block_size);
    printf("ring_trans.block_count:%u\n", ring_trans.block_count);

    ret = ioctl(c2h_fd[id][ch], IOCTL_XDMA_TRANS_START, &ring_trans);
    if (ret == 0) 
    {
        printf("IOCTL_XDMA_TRANS_START succesful.\n");
    } 
    else 
    {
        printf("ioctl(IOCTL_XDMA_TRANS_START) failed= %d\n", ret);
        goto close;
    }

    ret = WaitDeviceReady(c2h_fd[id][ch]);
    if (ret < 0) 
    {
          printf("WaitDeviceReady failed %d\n", ret);
        goto close;
    }    
    else if(ret == 0)
    {
        printf("WaitDeviceReady timeout\n");
    }

    if(Dev_linux_dma_start(id, ch))
    {
        printf("StartDataTrans failed\n");
        goto close;
    }
    
    Dev_linux_recv(id, ch, pdata, &pSize);
    
close:
    ret = ioctl(c2h_fd[id][ch], IOCTL_XDMA_TRANS_STOP, &ring_trans);
    if (ret == 0) 
    {
        printf("IOCTL_XDMA_PERF_STOP succesful.\n");
    } 
    else 
    {
        printf("ioctl(IOCTL_XDMA_PERF_STOP) error:%d\n", ret);
    }

    printf("pending_count:%d \n", pending_count);
    printf("ready_count:%d \n", ready_count);
    Dev_linux_dma_stop(id, ch);

    return 0;
}
int main__(int argc, char *argv[])
{
    XW_BUFF *pdata = NULL;
    int ret = 0, tmp_id = 0, tmp_ch = 0;
    int cmd_opt; 
    int rw = 0;

    while ((cmd_opt = getopt_long(argc, argv, "rw", long_opts,
                NULL)) != -1) {
        switch (cmd_opt) {
        case 0:
            /* long option */
            break;
        case 'r':
            rw = 0;
            printf("rw=%d\n",rw);
            break;
        case 'w':
            /* memory aperture windows size */
            rw = 1;
            printf("rw=%d\n",rw);
            break;
        default:
            exit(0);
            break;
        }
    }
                
    DEVICES_INF *dev_inf = (DEVICES_INF *)malloc(sizeof(DEVICES_INF));

    Dev_linux_find(dev_inf);
    if(dev_inf->dev_num < 1)
    {
        printf("Can not find xdma devices\n");
        return -1;
    }
    
    if(Dev_linux_open(tmp_id) < 0)
    {
        printf("Failed to open devices \n");
    }

    if(!rw)
        Api_recv_data_test(tmp_id, tmp_ch, pdata);
    else
        Api_send_data_test(tmp_id, tmp_ch);
   
    Dev_linux_close(tmp_id);

    free(dev_inf);
    return 0;
}
#endif

#endif

 
