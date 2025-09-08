#ifndef DATA_LOADER_H
#define DATA_LOADER_H

/**
 * 从.bin文件中加载模拟数据流
 * fileName: .bin文件路径
 * buffer: 目标缓冲区
 * loadSize: 读取大小
 * 
 * return: 实际读取到的数据长度
 */
size_t loadBinarySimulatedData(char* fileName, unsigned char* buffer, size_t loadSize);

#endif