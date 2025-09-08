#ifndef FRAME_PARSER_H
#define FRAME_PARSER_H

#include "DataTypeDef.h"
// #include "DataPool.h"
#include <cuComplex.h>

// 定义帧头
const U64 FRAME_HEADER_10YUAN = 0xBABABABABABABABA;

// // 解帧结果
// const U08 FIND_NO_FRAME = 0;                                        // 没找到完整的1帧
// const U08 FIND_FRAME = 1;                                           // 找到完整的1帧

// PRT信息偏移
const U08 SINGLE_PRI_LENGTH_OFFSET = 8;                                     // 单个PRI的长度
const U08 RADAR_ID_OFFSET = SINGLE_PRI_LENGTH_OFFSET + 2;                   // 雷达ID号
const U08 COUNT_PRT_OFFSET = RADAR_ID_OFFSET + 2;                           // PRT计数
const U08 COUNT_CPI_OFFSET = COUNT_PRT_OFFSET + 2;                          // CPI计数
const U08 WAVE_INDEX_OFFSET = COUNT_CPI_OFFSET + 2;                         // 波形索引
const U08 DOWNSAMPLE_FACTOR_OFFSET = WAVE_INDEX_OFFSET + 2;                 // 数据抽取率

const U08 SELF_MISSILE_AZI_OFFSET = DOWNSAMPLE_FACTOR_OFFSET + 2;           // 本弹航向角
const U08 SELF_MISSILE_ELE_OFFSET = SELF_MISSILE_AZI_OFFSET + 3;            // 本弹俯仰角
const U08 SELF_MISSILE_ROLL_OFFSET = SELF_MISSILE_ELE_OFFSET + 3;           // 本弹横滚角
const U08 SELF_MISSILE_RANGE_X_OFFSET = SELF_MISSILE_ROLL_OFFSET + 3;       // 本弹距离x
const U08 SELF_MISSILE_RANGE_Y_OFFSET = SELF_MISSILE_RANGE_X_OFFSET + 3;    // 本弹距离y
const U08 SELF_MISSILE_RANGE_Z_OFFSET = SELF_MISSILE_RANGE_Y_OFFSET + 3;    // 本弹距离z
const U08 SELF_MISSILE_SPEED_X_OFFSET = SELF_MISSILE_RANGE_Z_OFFSET + 3;    // 本弹速度x
const U08 SELF_MISSILE_SPEED_Y_OFFSET = SELF_MISSILE_SPEED_X_OFFSET + 3;    // 本弹速度y
const U08 SELF_MISSILE_SPEED_Z_OFFSET = SELF_MISSILE_SPEED_Y_OFFSET + 3;    // 本弹速度z

const U08 SIDE_MISSILE_RANGE_X_OFFSET = SELF_MISSILE_SPEED_Z_OFFSET + 3;    // 三弹距离x
const U08 SIDE_MISSILE_RANGE_Y_OFFSET = SIDE_MISSILE_RANGE_X_OFFSET + 3;    // 三弹距离y
const U08 SIDE_MISSILE_RANGE_Z_OFFSET = SIDE_MISSILE_RANGE_Y_OFFSET + 3;    // 三弹距离z
const U08 SIDE_MISSILE_ROLL_OFFSET = SIDE_MISSILE_RANGE_Z_OFFSET + 3;       // 三弹横滚角
const U08 SIDE_MISSILE_ELE_OFFSET = SIDE_MISSILE_ROLL_OFFSET + 3;           // 三弹俯仰角
const U08 SIDE_MISSILE_AZI_OFFSET = SIDE_MISSILE_ELE_OFFSET + 3;            // 三弹方位角
const U08 SIDE_MISSILE_SPEED_X_OFFSET = SIDE_MISSILE_AZI_OFFSET + 3 + 1;    // 三弹速度x
const U08 SIDE_MISSILE_SPEED_Y_OFFSET = SIDE_MISSILE_SPEED_X_OFFSET + 3;    // 三弹速度y
const U08 SIDE_MISSILE_SPEED_Z_OFFSET = SIDE_MISSILE_SPEED_Y_OFFSET + 3;    // 三弹速度z

const U08 TARGET_POS_X_OFFSET = SIDE_MISSILE_SPEED_Z_OFFSET + 3;            // 目标距离x
const U08 TARGET_POS_Y_OFFSET = TARGET_POS_X_OFFSET + 3;                    // 目标距离y
const U08 TARGET_POS_Z_OFFSET = TARGET_POS_Y_OFFSET + 3;                    // 目标距离z

const U08 SEEKER_AZI_OFFSET = TARGET_POS_Z_OFFSET + 3;                      // 弹头方位角
const U08 SEEKER_ELE_OFFSET = SEEKER_AZI_OFFSET + 2;                        // 弹头俯仰角
const U08 SEEKER_AZI_ERROR_OFFSET = SEEKER_ELE_OFFSET + 2;                  // 弹头方位误差角
const U08 SEEKER_ELE_ERROR_OFFSET = SEEKER_AZI_ERROR_OFFSET + 2;            // 弹头俯仰误差角
const U08 SEEKER_WORK_MODE_OFFSET = SEEKER_ELE_ERROR_OFFSET + 2;            // 弹头工作模式
const U08 SEEKER_POS_STATUS_OFFSET = SEEKER_WORK_MODE_OFFSET + 1;           // 弹头姿态状态

const U08 PRT_INFO_LEN = SEEKER_POS_STATUS_OFFSET + 1 + 2;                  // PRT信息长度 96Bytes




const size_t SINGLE_PRT_MAX_LEN = 32 * 1024;                      // 1个PRT的最长允许32K

// const size_t ECHO_DATA_MAX_LEN = SINGLE_PRT_MAX_LEN;

/**
 * 除回波数据外的PRT信息
 */
struct PRTInfo{
    U16 singlePRILen;                           // 单个pri的长度
    U16 radarID;                                // 雷达ID号
    U16 countPRT;                               // PRT计数
    U16 countCPI;                               // CPI计数
    U16 waveIndex;                              // 波形索引
    U16 downSampleFactor;                       // 数据抽取率

    U32 self_missile_azi;                       // 本弹偏航角
    U32 self_missile_ele;                       // 本弹俯仰角
    U32 self_missile_roll;                      // 本弹横滚角
    U32 self_missile_range_x;                   // 本弹距离x
    U32 self_missile_range_y;                   // 本弹距离y
    U32 self_missile_range_z;                   // 本弹距离z
    S32 self_missile_speed_x;                   // 本弹速度x
    S32 self_missile_speed_y;                   // 本弹速度y
    S32 self_missile_speed_z;                   // 本弹速度z

    U32 side_missile_range_x;                   // 三弹距离x
    U32 side_missile_range_y;                   // 三弹距离y
    U32 side_missile_range_z;                   // 三弹距离z
    U32 side_missile_roll;                      // 三弹横滚角
    U32 side_missile_ele;                       // 三弹俯仰角
    U32 side_missile_azi;                       // 三弹方位角
    S32 side_missile_speed_x;                   // 三弹速度x
    S32 side_missile_speed_y;                   // 三弹速度y
    S32 side_missile_speed_z;                   // 三弹速度z
    
    U32 target_pos_x;                           // 目标距离x
    U32 target_pos_y;                           // 目标距离y
    U32 target_pos_z;                           // 目标距离z

    U16 seeker_azi;                             // 弹头方位角
    U16 seeker_ele;                             // 弹头俯仰角
    U16 seeker_azi_error;                       // 弹头方位误差角
    U16 seeker_ele_error;                       // 弹头俯仰误差角
    U08 seekerWorkMode;                         // 弹头工作模式
    U08 seekerPosStatus;                        // 弹头姿态状态
};

U08 parse_single_prt(U08 *data, size_t parseBufferLen, U08 **prtStart, size_t *prtLen, U08 **remainData, size_t *remainDataLen);
void convertPRIInfo(U08* prtData, PRTInfo* prtInfo);
void saveGPUMatrixToBin(cuFloatComplex* d_data, int rows, int cols, int num_matrices, const char* filename);
#endif