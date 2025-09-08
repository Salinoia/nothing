#ifndef XDMA_API_LINUX_H
#define XDMA_API_LINUX_H

#define XW_API_STATUS_OK 				0
#define XW_API_STATUS_RING_OVERFLOW 	8
#define XW_API_STATUS_RING_PENDING 		9
#define XW_API_STATUS_RING_ERROR 		10

/* ltoh: little to host */
/* htol: little to host */
#if __BYTE_ORDER == __LITTLE_ENDIAN
#define ltohl(x)       (x)
#define ltohs(x)       (x)
#define htoll(x)       (x)
#define htols(x)       (x)
#elif __BYTE_ORDER == __BIG_ENDIAN
#define ltohl(x)     __bswap_32(x)
#define ltohs(x)     __bswap_16(x)
#define htoll(x)     __bswap_32(x)
#define htols(x)     __bswap_16(x)
#endif

#define CHANNEL_BUFFER_SIZE (0x10000000*2)  // 256M

// 注意：光纤卡项目要用2M，创信特使用的是2M接收buffer，1M会有问题
#define CHANNEL_BLOCK_SIZE  (1048576*2)     // 1M
#define MAP_SIZE            (64*1024UL)     // 要读写0xF004寄存器，由32K扩展到64K
#define MAP_MASK            (MAP_SIZE - 1)

#define XDMA_DEVICE_MAX     (2)
#define XDMA_CHANNELS_MAX   (4)
#define DEV_PATH_LEN        (128)


static int c2h_fd[XDMA_DEVICE_MAX][XDMA_CHANNELS_MAX];
static int h2c_fd[XDMA_DEVICE_MAX][XDMA_CHANNELS_MAX];
static int user_fd[XDMA_DEVICE_MAX];
static int control_fd[XDMA_DEVICE_MAX];

static unsigned char *c2h_rx_buffer_map[XDMA_DEVICE_MAX][XDMA_CHANNELS_MAX][CHANNEL_BUFFER_SIZE/CHANNEL_BLOCK_SIZE];
//static unsigned char *c2h_map_base[XDMA_DEVICE_MAX*XDMA_CHANNELS_MAX];
//static unsigned char *h2c_map_base[XDMA_DEVICE_MAX*XDMA_CHANNELS_MAX];
static unsigned char *user_map_base[XDMA_DEVICE_MAX];
static unsigned char *control_map_base[XDMA_DEVICE_MAX];
static int xdma_opened[XDMA_DEVICE_MAX] = {0, 0};

static void dev_linux_api_init(int id);

//xdma工作状态
enum xdma_status {
    XDMA_STATUS_STOP = 0,    //DMA停止状态
    XDMA_STATUS_BUSY,        //DMA工作忙状态
    XDMA_STATUS_IDLE,        //DMA空闲状态
    XDMA_STATUS_ERROR        //DMA出错误状态
};

//xdma信息
typedef struct XDMA_INFO{
    unsigned int ring_num_blocks[4];
    unsigned int ring_block_size[4];
    unsigned int descriptor_bytes[4];

    unsigned int h2c_enable[4];     // enable标识
    unsigned int c2h_enable[4];     // enable标识
    
    char version[8];        // v2020.1.06
    char compiled_date[32]; // compiled date: Nov  8 2019, 10:02:30

    // PCIE information
    unsigned long busNumber;
    unsigned long slotNumber;
    unsigned short funcNumber;
    unsigned short devNumber;
}xdma_info;

#if 1
#define MAX_PATH            (260)

//数据结构
typedef struct {
    void *pData;                                    // 该指针不用考虑空间分配和释放
    unsigned int len;
}XW_BUFF;

#define XW_DATA_MAX_SIZE 64
typedef struct {
    int status;         // xdma ring 当前状态
    unsigned int num;   // 传入时指定表明要获取的个数，付出时表明实际有效数目
    XW_BUFF data[XW_DATA_MAX_SIZE];  // 数目由num来指定
}XW_MULTI_BUFF;

typedef struct {
    int dev_num;                                    //设备个数
    char dev_path[XDMA_DEVICE_MAX][MAX_PATH + 1];    //设备路径
} DEVICES_INF;
#endif


int Dev_linux_dma_start(int id, int channel);
int Dev_linux_recv(int id, int channel, XW_BUFF *pData, unsigned int *pSize);
int Dev_linux_dma_stop(int id, int channel);
void Dev_linux_find(DEVICES_INF *dev_inf);
int Dev_linux_open(int id);
int Dev_linux_close(int id);
int Dev_linux_read_bar0(int id, int offset, unsigned int *pdata);
int Dev_linux_write_bar0(int id, int offset, unsigned int data);



#endif