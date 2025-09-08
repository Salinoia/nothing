/*
 * This file is part of the Xilinx DMA IP Core driver for Linux
 *
 * Copyright (c) 2016-present,  Xilinx, Inc.
 * All rights reserved.
 *
 * This source code is free software; you can redistribute it and/or modify it
 * under the terms and conditions of the GNU General Public License,
 * version 2, as published by the Free Software Foundation.
 *
 * This program is distributed in the hope that it will be useful, but WITHOUT
 * ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
 * FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
 * more details.
 *
 * The full GNU General Public License is included in this distribution in
 * the file called "COPYING".
 */

#ifndef _XDMA_IOCALLS_POSIX_H_
#define _XDMA_IOCALLS_POSIX_H_

#include <linux/ioctl.h>

/*bob 20191017 define reserved DMA buffer*/
// #define DMA_ADDR_START 0x2000000000
#define DMA_ADDR_START 0x100000000
// #define DMA_ADDR_START 0x700000000UL  //DMA buffer start address, Kernel command line: mem=28G 根据实际物理内存大小配置
#define DMA_DDR_SIZE 0x40000000UL
// #define DMA_DDR_SIZE   0x100000000UL  //DMA buffer total size， 用于4个C2H通道，每个通道1G
#define CHANNEL_BUFFER_SIZE 0x20000000  // 每个通道的buffer大小
// #define CHANNEL_BUFFER_SIZE 0x40000000 //每个通道的buffer大小
#define DMA_BUFF_OFFSET 0x0
#define DMA_RESULT_OFFSET 0x1000
#define XDMA_TRANSFER_MAX_DESC (2048)
/*bob 20191017*/

#define IOCTL_XDMA_PERF_V1 (1)
#define XDMA_ADDRMODE_MEMORY (0)
#define XDMA_ADDRMODE_FIXED (1)

/*
 * S means "Set" through a ptr,
 * T means "Tell" directly with the argument value
 * G means "Get": reply by setting through a pointer
 * Q means "Query": response is on the return value
 * X means "eXchange": switch G and S atomically
 * H means "sHift": switch T and Q atomically
 *
 * _IO(type,nr)		    no arguments
 * _IOR(type,nr,datatype)   read data from driver
 * _IOW(type,nr.datatype)   write data to driver
 * _IORW(type,nr,datatype)  read/write data
 *
 * _IOC_DIR(nr)		    returns direction
 * _IOC_TYPE(nr)	    returns magic
 * _IOC_NR(nr)		    returns number
 * _IOC_SIZE(nr)	    returns size
 */

struct xdma_performance_ioctl {
    /* IOCTL_XDMA_IOCTL_Vx */
    uint32_t version;
    uint32_t transfer_size;
    /* measurement */
    uint32_t stopped;
    uint32_t iterations;
    uint64_t clock_cycle_count;
    uint64_t data_cycle_count;
    uint64_t pending_count;
};

/*bob 20191017 for C2H revice ring buffer function*/
enum xdma_ring_trans_state {
    RING_TRANS_OK = 0,  // 返回有效的数据块
    RING_TRANS_INITIALIZING,  // DMA初始化中
    RING_TRANS_FAILED,  // DMA错误
    RING_TRANS_OVERRUN,  // DMA缓存已满，有数据将被覆盖
    RING_TRANS_PENDING  // DMA运行中，但没有接收到数据
};

struct ring_xdma_result {
    uint32_t status;
    uint32_t length;
} __packed;

struct xdma_ring_trans_ioctl {
    uint32_t version;
    uint32_t block_size;
    uint32_t rx_index;
    uint32_t invalid_index;
    uint32_t ready_count;
    uint32_t free_count;
    uint32_t invalid_count;
    uint32_t pending_count;
    uint32_t block_count;
    /*dyj add*/
    uint32_t last_completed_desc_count;
    uint32_t completed_desc_count;

    enum xdma_ring_trans_state status;  // defined from xdma_ring_trans_state
    struct ring_xdma_result results[XDMA_TRANSFER_MAX_DESC];
};
/*bob 20191017*/

struct xdma_aperture_ioctl {
    uint64_t ep_addr;
    unsigned int aperture;
    unsigned long buffer;
    unsigned long len;
    int error;
    unsigned long done;
};

/* IOCTL codes */

#define IOCTL_XDMA_PERF_START _IOW('q', 1, struct xdma_performance_ioctl*)
#define IOCTL_XDMA_PERF_STOP _IOW('q', 2, struct xdma_performance_ioctl*)
#define IOCTL_XDMA_PERF_GET _IOR('q', 3, struct xdma_performance_ioctl*)
#define IOCTL_XDMA_ADDRMODE_SET _IOW('q', 4, int)
#define IOCTL_XDMA_ADDRMODE_GET _IOR('q', 5, int)
#define IOCTL_XDMA_ALIGN_GET _IOR('q', 6, int)
/*bob 20191017 for C2H revice ring buffer function*/
#define IOCTL_XDMA_TRANS_START _IOW('q', 7, struct xdma_ring_trans_ioctl*)
#define IOCTL_XDMA_TRANS_STOP _IOW('q', 8, struct xdma_ring_trans_ioctl*)
#define IOCTL_XDMA_TRANS_GET _IOR('q', 9, struct xdma_ring_trans_ioctl*)
#define IOCTL_XDMA_TRANS_SET _IOW('q', 10, struct xdma_ring_trans_ioctl*)
#define IOCTL_XDMA_STATUS _IOW('q', 11, struct xdma_ring_trans_ioctl*)
#define IOCTL_XDMA_INIT_BUFF _IOW('q', 12, struct xdma_ring_trans_ioctl*)

/*dyj add*/
#define IOCTL_XDMA_WRITE_SET _IOW('q', 13, struct xdma_ring_trans_ioctl*)
#define IOCTL_XDMA_WRITE_GET _IOW('q', 14, struct xdma_ring_trans_ioctl*)
/*bob 20191017*/

#define IOCTL_XDMA_APERTURE_R _IOW('q', 7, struct xdma_aperture_ioctl*)
#define IOCTL_XDMA_APERTURE_W _IOW('q', 8, struct xdma_aperture_ioctl*)

#endif /* _XDMA_IOCALLS_POSIX_H_ */
