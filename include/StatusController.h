#ifndef STATUS_CONTROLLER_H
#define STATUS_CONTROLLER_H

#include <iostream>
#include <pthread.h>
#include "prepareData.h"

const int RSVD_WORK_MODE[RADAR_MODE_COUNT] = {0, 1, 2};

// TODO: 改成单例模式
class CommonStatusContrller {
private:
    int currentStatus;
    pthread_mutex_t status_mutex;

public:
    CommonStatusContrller(int initialStatus);
    ~CommonStatusContrller();

    int getStatus();
    void setStatus(int status);
};



class RSVDProcessStatusController : public CommonStatusContrller {
// private:
//     size_t singleParseLength[RADAR_MODE_COUNT];             // 单次解帧的数据总长度(128包/256包数据的长度)
//     size_t singleReadSize[RADAR_MODE_COUNT];                // 单次解帧需要读取的PCIE数据大小(3M/5M)
//     size_t frameParseOutputSize[RADAR_MODE_COUNT];          // 单次解帧输出矩阵的大小
//     int modePacketNum[RADAR_MODE_COUNT];                    // 当前模式下一次解帧的数据包数(128/256)
public:
    RSVDProcessStatusController(int initialStatus);
    ~RSVDProcessStatusController() = default;
    // 获取当前工作状态
    // size_t getSingleParseLenth();                           // 获取单次解帧的数据总长度(一次解帧操作，解帧缓存区需要有多少数据)
    // size_t getSingleReadSize();                             // 获取单次解帧需要读取的PCIE数据大小(一次解帧操作，需要从PCIE读多少数据)
    // size_t getFrameParseOutputSize();                       // 获取单次解帧输出矩阵的大小(一次解帧操作，输出的数据矩阵大小)
    // int getModePacketNum();                                 // 获取当前模式下一次解帧的数据包数(128/256)
};

#endif