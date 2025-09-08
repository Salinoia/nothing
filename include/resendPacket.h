#ifndef RESEND_PACKET_H
#define RESEND_PACKET_H

#include "DataTypeDef.h"

const U08 SPLIT_PACKET_NUM = 32;
const U08 PACKET1_HAED_LEN = 235;
const U08 PACKET2_HAED_LEN = 14;


typedef struct{
    // 目标距离信息
    U08 targetDistanceInfo[2];
    // bit[7:3]: 目标能量指数exp; bit[2]: 0; bit[1:0]: 目标速度信息高2位
    U08 energyExpSpeedInfoHigh;     
    // 目标速度信息低8位
    U08 speedInfoLow;
    // 目标方位质心角度
    U08 targetOrientCentroidAngle[2];
    // 目标信噪比
    U08 targetSNR[2];
    // 俯仰1指数
    U08 pitchExp1[2];
    // 俯仰2指数
    U08 pitchExp2[2];
    // 目标和通道I路数据
    U08 targetSumChannelDataI[2];
    // 目标和通道Q路数据
    U08 targetSumChannelDataQ[2];
    // 预留4Byte
    U08 remainedBytes0[4];
    // 目标俯仰1通道I路数据
    U08 targetPitchChannel1DataI[2];
    // 目标俯仰1通道Q路数据
    U08 targetPitchChannel1DataQ[2];
    // 目标俯仰2通道I路数据
    U08 targetPitchChannel2DataI[2];
    // 目标俯仰2通道Q路数据
    U08 targetPitchChannel2DataQ[2];
    // 预留1Byte
    // U08 remainedBytes1;
    U08 remainedBytes1[4];
}TargetInfo;


typedef struct{
    // 目的地址
    U08 destAddress[6];
    // 源地址
    U08 srcAddress[6];
    // 长度/包类型
    U08 dataLenPacketType[2];
    // 天线方位角: 高字节在前，无符号数
    U08 aerialAzimuthAngle[2];
    // 天线俯仰角: 1-20（根据光纤传输过去的波束编号返回）
    U08 aerialPitchAngle;
    // 阵面编号
    U08 surfaceNum;
    // 预留
    U08 remainedBytes0;
    // 目标个数
    U08 targetNum;
    // 雷达工作模式
    U08 radarWorkMode;
    // 预留
    // U08 remainedBytes1[3];
    U08 remainedBytes1;
    // 20250526:码盘角度
    U08 turnSpeed[2];
    // 转台速度
    U08 turnTableSpeed[2];
    // 预留
    U08 remainedBytes2[6];
    // FPGA温度
    U08 fpgaTemperature[2];
    // GPU温度
    U08 gpuTemperature[2];
    // 预留
    U08 remainedBytes3[8];
    // 发送报文计数: 高字节在前，无符号数，每发送一包加1
    U08 resendCount[2];
    // 自由时间: 单位为0.2ms，循环自加
    U08 freeTime[2];
    // 预留
    U08 remainedBytes4[187];
    // 目标信息
    TargetInfo targetInfo[32];
}RSVDResendPecket1;


typedef struct{
    // 目的地址
    U08 destAddress[6];
    // 源地址
    U08 srcAddress[6];
    // 长度/包类型
    U08 dataLenPacketType[2];
    // 目标信息
    TargetInfo targetInfo[28];
}RSVDResendPecket2;

#endif