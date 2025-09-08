#include <stdio.h>

#include "DataTypeDef.h"
#include "DataLoader.h"

/**
 * 从.bin文件中加载模拟数据流
 * fileName: .bin文件路径
 * buffer: 目标缓冲区
 * loadSize: 读取大小
 * 
 * return: 实际读取到的数据长度
 */
size_t loadBinarySimulatedData(char* fileName, U08* buffer, size_t loadSize){
    FILE* simulatedFile = fopen(fileName, "rb");
    if (simulatedFile == NULL) {
        perror("Failed to open file");
    }
    size_t simulatedDataLen = fread(buffer, 1, loadSize * sizeof(U08), simulatedFile);
    fclose(simulatedFile);
    return simulatedDataLen;
}