#include "FrameParser_10yuan.h"
#include "DataPool.h"
#include <stdio.h>

U08 parse_single_prt(U08 *data, size_t parseBufferLen, U08 **prtStart, size_t *prtLen, U08 **remainData, size_t *remainDataLen){
    
    for(size_t i = 0; i < parseBufferLen; i++){
        
        U64 header = 0x00;
        for(int count = 0; count < 8; count++){
            header = (header << 8) | data[i + count];
        }
        // printf("header:[0x%X]\n", header);

        if(header == FRAME_HEADER_10YUAN){
            *prtStart = &data[i];
            U16 singlePRILen = (data[i + SINGLE_PRI_LENGTH_OFFSET] << 8) | data[i + SINGLE_PRI_LENGTH_OFFSET + 1];
            size_t frameLength = (singlePRILen + 1) * 8 * 4 * 5 + 3 * 32;
            
            *prtLen = frameLength;
            *remainData = &data[frameLength + i];
            *remainDataLen = parseBufferLen - (frameLength + i);
            return FIND_FRAME;
        }

    }
    return FIND_NO_FRAME;
}

/**
 * 2Byte数据 转 U16
 */
U16 convert2ByteToU16(U08* data){
    return (static_cast<U16>(data[0]) << 8) | static_cast<U16>(data[1]);
}

/**
 * 3Byte无符号数据 转 U32
 */
U32 convert3ByteToU32(U08* data){
    U32 result = 
        (static_cast<U32>(0x00) << 24)    | 
        (static_cast<U32>(data[0]) << 16) | 
        (static_cast<U32>(data[1]) << 8)  | 
         static_cast<U32>(data[2]);

    return result;
}

/**
 * 3Byte有符号数据 转 S32
 */
S32 convert3ByteToS32(U08* data) {
    S32 result = 
        (static_cast<S32>(data[0]) << 16) |
        (static_cast<S32>(data[1]) << 8)  |
         static_cast<S32>(data[2]);

    // 检查最高位是否为1（即判断是否为负数）
    if (data[0] & 0x80) {
        // 进行符号扩展：把高8位填充为符号位（data[0]的最高位）
        result |= static_cast<S32>(0xFF) << 24;
    }

    return result;
}


void convertPRIInfo(U08* prtData, PRTInfo* prtInfo) {
    // 单个pri的长度
    U08* basePtr = prtData + SINGLE_PRI_LENGTH_OFFSET;
    prtInfo -> singlePRILen = convert2ByteToU16(basePtr) + 1;

    // 雷达ID号
    basePtr = prtData + RADAR_ID_OFFSET;
    prtInfo -> radarID = convert2ByteToU16(basePtr);

    // PRT计数
    basePtr = prtData + COUNT_PRT_OFFSET;
    prtInfo -> countPRT = convert2ByteToU16(basePtr);

    // CPI计数
    basePtr = prtData + COUNT_CPI_OFFSET;
    prtInfo -> countCPI = convert2ByteToU16(basePtr);

    // 波形索引
    basePtr = prtData + WAVE_INDEX_OFFSET;
    prtInfo -> waveIndex = convert2ByteToU16(basePtr);

    // 数据抽取率
    basePtr = prtData + DOWNSAMPLE_FACTOR_OFFSET;
    prtInfo -> downSampleFactor = convert2ByteToU16(basePtr);

    // 本弹偏航角
    basePtr = prtData + SELF_MISSILE_AZI_OFFSET;
    prtInfo -> self_missile_azi = convert3ByteToU32(basePtr);

    // 本弹俯仰角
    basePtr = prtData + SELF_MISSILE_ELE_OFFSET;
    prtInfo -> self_missile_ele = convert3ByteToU32(basePtr);

    // 本弹横滚角
    basePtr = prtData + SELF_MISSILE_ROLL_OFFSET;
    prtInfo -> self_missile_roll = convert3ByteToU32(basePtr);

    // 本弹距离x
    basePtr = prtData + SELF_MISSILE_RANGE_X_OFFSET;
    prtInfo -> self_missile_range_x = convert3ByteToU32(basePtr);

    // 本弹距离y
    basePtr = prtData + SELF_MISSILE_RANGE_Y_OFFSET;
    prtInfo -> self_missile_range_y = convert3ByteToU32(basePtr);

    // 本弹距离z
    basePtr = prtData + SELF_MISSILE_RANGE_Z_OFFSET;
    prtInfo -> self_missile_range_z = convert3ByteToU32(basePtr);

    // 本弹速度x
    basePtr = prtData + SELF_MISSILE_SPEED_X_OFFSET;
    prtInfo -> self_missile_speed_x = convert3ByteToS32(basePtr);

    // 本弹速度y
    basePtr = prtData + SELF_MISSILE_SPEED_Y_OFFSET;
    prtInfo -> self_missile_speed_y = convert3ByteToS32(basePtr);

    // 本弹速度z
    basePtr = prtData + SELF_MISSILE_SPEED_Z_OFFSET;
    prtInfo -> self_missile_speed_z = convert3ByteToS32(basePtr);

    // 三弹距离x
    basePtr = prtData + SIDE_MISSILE_RANGE_X_OFFSET;
    prtInfo -> side_missile_range_x = convert3ByteToU32(basePtr);

    // 三弹距离y
    basePtr = prtData + SIDE_MISSILE_RANGE_Y_OFFSET;
    prtInfo -> side_missile_range_y = convert3ByteToU32(basePtr);

    // 三弹距离z
    basePtr = prtData + SIDE_MISSILE_RANGE_Z_OFFSET;
    prtInfo -> side_missile_range_z = convert3ByteToU32(basePtr);

    // 三弹横滚角
    basePtr = prtData + SIDE_MISSILE_ROLL_OFFSET;
    prtInfo -> side_missile_roll = convert3ByteToU32(basePtr);

    // 三弹俯仰角
    basePtr = prtData + SIDE_MISSILE_ELE_OFFSET;
    prtInfo -> side_missile_ele = convert3ByteToU32(basePtr);

    // 三弹方位角
    basePtr = prtData + SIDE_MISSILE_AZI_OFFSET;
    prtInfo -> side_missile_azi = convert3ByteToU32(basePtr);

    // 三弹速度x
    basePtr = prtData + SIDE_MISSILE_SPEED_X_OFFSET;
    prtInfo -> side_missile_speed_x = convert3ByteToS32(basePtr);

    // 三弹速度y
    basePtr = prtData + SIDE_MISSILE_SPEED_Y_OFFSET;
    prtInfo -> side_missile_speed_y = convert3ByteToS32(basePtr);

    // 三弹速度z
    basePtr = prtData + SIDE_MISSILE_SPEED_Z_OFFSET;
    prtInfo -> side_missile_speed_z = convert3ByteToS32(basePtr);

    // 目标距离x
    basePtr = prtData + TARGET_POS_X_OFFSET;
    prtInfo -> target_pos_x = convert3ByteToU32(basePtr);

    // 目标距离y
    basePtr = prtData + TARGET_POS_Y_OFFSET;
    prtInfo -> target_pos_y = convert3ByteToU32(basePtr);

    // 目标距离z
    basePtr = prtData + TARGET_POS_Z_OFFSET;
    prtInfo -> target_pos_z = convert3ByteToU32(basePtr);

    // 弹头方位角
    basePtr = prtData + SEEKER_AZI_OFFSET;
    prtInfo -> seeker_azi = convert2ByteToU16(basePtr);

    // 弹头俯仰角
    basePtr = prtData + SEEKER_ELE_OFFSET;
    prtInfo -> seeker_ele = convert2ByteToU16(basePtr);

    // 弹头方位误差角
    basePtr = prtData + SEEKER_AZI_ERROR_OFFSET;
    prtInfo -> seeker_azi_error = convert2ByteToU16(basePtr);

    // 弹头俯仰误差角
    basePtr = prtData + SEEKER_ELE_ERROR_OFFSET;
    prtInfo -> seeker_ele_error = convert2ByteToU16(basePtr);

    // 弹头工作模式
    basePtr = prtData + SEEKER_WORK_MODE_OFFSET;
    prtInfo -> seekerWorkMode = *basePtr;

    // 弹头姿态状态
    basePtr = prtData + SEEKER_POS_STATUS_OFFSET;
    prtInfo -> seekerPosStatus = *basePtr;

}

void saveGPUMatrixToBin(cuFloatComplex* d_data, int rows, int cols, int num_matrices, const char* filename) {
    // 计算总元素数
    size_t total_elements = num_matrices * rows * cols;
    size_t data_size = total_elements * sizeof(cuFloatComplex);
    
    // 分配临时主机内存
    cuFloatComplex* h_data = (cuFloatComplex*)malloc(data_size);
    
    // 从GPU拷贝到CPU
    cudaMemcpy(h_data, d_data, data_size, cudaMemcpyDeviceToHost);

    // for (int i = 0; i < 100; ++i) {
    //     std::cout << "index " << i << ": real:" << h_data[i].x << ", imag:" << h_data[i].y << '\n';
    // }
    
    // 写入二进制文件
    FILE* file = fopen(filename, "wb");
    if (file) {
        fwrite(h_data, sizeof(cuFloatComplex), total_elements, file);
        fclose(file);
        printf("Successfully saved %dx%dx%d complex matrix to %s\n", 
               num_matrices, rows, cols, filename);
    } else {
        printf("Failed to open file %s\n", filename);
    }
    
    free(h_data);
}