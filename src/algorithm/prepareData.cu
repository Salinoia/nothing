#include "prepareData.h"
#include <stdio.h>
#include "test.h"
#include "utils.h"
#include "DataLoader.h"

U08 find_frame(U08 *data, size_t data_len,
    U08 **frame_start,
    U08 **remainData, size_t *remainLen)
{
    // 遍历所有可能的帧头起始位置
    // for (size_t i = 0; i <= data_len - SINGLE_FRAME_LENGTH; i++)
    for (size_t i = 0; i < data_len - 4; i++)
    {
        // if(i == 0){
        //     printf("mark1: i = %ld, data[0x%02X 0x%02X 0x%02X 0x%02X]\n", i, data[i], data[i + 1], data[i + 2], data[i + 3]);
        // }
        // 组合4字节为32位帧头
        uint32_t header = (data[i] << 24) | (data[i + 1] << 16) | (data[i + 2] << 8) | data[i + 3];

        // 找到帧头
        if (header == FRAME_HEADER)
        {
            // 假设帧长度固定为 SINGLE_FRAME_LENGTH
            *frame_start = &data[i];
            // printf("mark2: i = %ld\n", i);

            // 检查帧尾是否匹配
            uint32_t footer = (data[i + SINGLE_FRAME_LENGTH - 4] << 24) |
                            (data[i + SINGLE_FRAME_LENGTH - 3] << 16) |
                            (data[i + SINGLE_FRAME_LENGTH - 2] << 8) |
                            data[i + SINGLE_FRAME_LENGTH - 1];

            if (footer == FRAME_FOOTER)
            {
                // printf("i = %ld\n", i);
                // 设置剩余数据指针和长度
                *remainData = &data[SINGLE_FRAME_LENGTH + i];
                *remainLen = data_len - (SINGLE_FRAME_LENGTH + i);
                // printf("[find_frame]remainLen[%ld]=[%ld-(%ld + %ld)]\n", *remainLen, data_len, SINGLE_FRAME_LENGTH, i);

                return FIND_FRAME; // 成功找到
            }
            // else
            // {
            //     return FIND_ONLY_HEADER; // 找到头但未找到尾
            // }
        }
    }
    return FIND_NO_FRAME; // 未找到帧头
}


// /**
//  * 从.bin文件中加载模拟数据流
//  * fileName: .bin文件路径
//  * buffer: 目标缓冲区
//  * loadSize: 读取大小
//  * 
//  * return: 实际读取到的数据长度
//  */
// size_t loadBinarySimulatedData(char* fileName, U08* buffer, size_t loadSize){
//     FILE* simulatedFile = fopen(fileName, "rb");
//     if (simulatedFile == NULL) {
//         perror("Failed to open file");
//     }
//     size_t simulatedDataLen = fread(buffer, 1, loadSize * sizeof(U08), simulatedFile);
//     fclose(simulatedFile);
//     return simulatedDataLen;
// }



__global__ void ConvertInt16ToFloatComplex(U08* input, cuFloatComplex* output1, cuFloatComplex* output2, int numBytes)
{
    const int idx = blockIdx.x * blockDim.x + threadIdx.x;
    const int numPairs = numBytes / 8;  // 每对复数占 8 字节 (4 个 int16)
    if (idx < numPairs) {
        // 计算输入基地址（每个线程处理 8 字节）
        const U08* base_ptr = input + idx * 8;

        // 大端转换函数（输入为高字节在前）
        auto read_be_int16 = [](const U08* p) -> int16_t {
            return (static_cast<int16_t>(static_cast<U08>(p[0])) << 8) | 
                    static_cast<U08>(p[1]);
        };

        // 读取第一个复数（写入 output1）
        int16_t real1 = read_be_int16(base_ptr);
        int16_t imag1 = read_be_int16(base_ptr + 2);
        output1[idx] = make_cuFloatComplex(static_cast<float>(real1), 
                                         static_cast<float>(imag1));

        // 读取第二个复数（写入 output2）
        int16_t real2 = read_be_int16(base_ptr + 4);
        int16_t imag2 = read_be_int16(base_ptr + 6);
        output2[idx] = make_cuFloatComplex(static_cast<float>(real2), 
                                         static_cast<float>(imag2));
    }
}

void transInt16ToFloatComplex(U08* input, cuFloatComplex* output1, cuFloatComplex* output2, int numBytes){

    int blockSize = 256;
    int gridSize = (numBytes/8 + blockSize - 1) / blockSize;

    ConvertInt16ToFloatComplex<<<gridSize, blockSize>>>(input, output1, output2, numBytes);
}

//

void frame_parse(size_t currentModePackets ,U08* d_input_data,U08* output, cuFloatComplex* output1,  cuFloatComplex* output2){
    //根据包的大小进行改变

    FILE* simulatedFile = fopen(SIMULATED_DATA_FILE_256, "rb");
    if (simulatedFile == NULL) {
        perror("Failed to open file");
    }
    U08* simulatedDataStream;
    simulatedDataStream = (U08*)malloc(SIMULATED_DATA_MAX_LEN * sizeof(U08));
    size_t simulatedDataLen = fread(simulatedDataStream, 1, SIMULATED_DATA_MAX_LEN * sizeof(U08), simulatedFile);
    fclose(simulatedFile);


    size_t processedDataLen = 0;
    U08* remainData = simulatedDataStream;
    size_t remainDataLen = simulatedDataLen;
    U08* frameStart = NULL;
    // size_t frameLen = 0;



    // 存储输出数据
    // 近距离数据
    // U08* output;
    // output = (U08*)malloc(currentModePackets * FRAME_DATA_SIZE * sizeof(U08));//单位字节
    U08* parsePtr = output;


    //PROFILE_START(prase_frame);
    while(processedDataLen < simulatedDataLen){

        // PROFILE_START(find);

        int result = find_frame(remainData, remainDataLen, &frameStart, &remainData, &remainDataLen);
        // PROFILE_END(find, "find_frame");

//         if(frameLen != SINGLE_FRAME_LENGTH){
//             printf("frame length error...\n");
// //            break;
//         }
        if(result == 1){
            U08* dataPackIndex = frameStart + FRAME_PACKET_OFFSET * sizeof(U08);
            unsigned int dataPackCount = (dataPackIndex[0]) << 8 | dataPackIndex[1];
            U08* dataIndex = frameStart + FRAME_DATA_OFFSET * sizeof(U08);


        // PROFILE_START(copy);

            memcpy(parsePtr, dataIndex, FRAME_DATA_SIZE * sizeof(U08));
            parsePtr += FRAME_DATA_SIZE * sizeof(U08);
        // PROFILE_END(copy, "copy_frame");


        }
        processedDataLen += SINGLE_FRAME_LENGTH * sizeof(U08);
    }
    //PROFILE_END(prase_frame, "解帧时长");

    //printf("processedDataLen=%ld, simulatedDataLen=%ld\n", processedDataLen, simulatedDataLen);
    

    int all_bytes_num = currentModePackets * FRAME_DATA_SIZE * sizeof(U08);


    cudaMemcpy(d_input_data, output,all_bytes_num, cudaMemcpyHostToDevice);
    transInt16ToFloatComplex(d_input_data,  output1, output2, all_bytes_num);



    // cudaFree(d_input_data);
    // cudaFree(output1);
    // cudaFree(output2);

}


#include <cuda_runtime.h>
#include <cuComplex.h>

//维度转化，解帧后进行
__global__ void convertColMajorToRowMajorKernel(const cuFloatComplex* src, cuFloatComplex* dst, int rows, int cols) {
    int k = blockIdx.x * blockDim.x + threadIdx.x;
    if (k < rows * cols) {
        int i = k % rows;  // Original row index in column-major
        int j = k / rows;  // Original column index in column-major
        int new_index = i * cols + j;  // Row-major index
        dst[new_index] = src[k];
    }
}

void rearrangeMatrix( cuFloatComplex* d_temp_transposed,cuFloatComplex* temp, int rows, int cols) {
    // Launch kernel to perform conversion
    const int threadsPerBlock = 256;
    int numElements = rows * cols;
    int blocksPerGrid = (numElements + threadsPerBlock - 1) / threadsPerBlock;
    
    convertColMajorToRowMajorKernel<<<blocksPerGrid, threadsPerBlock>>>(temp, d_temp_transposed, rows, cols);
    
    // Copy the transposed data back to the original pointer
    cudaMemcpy(temp, d_temp_transposed, rows * cols * sizeof(cuFloatComplex), cudaMemcpyDeviceToDevice);
}


// 修改后的内核函数：同时处理两个矩阵
__global__ void convertColMajorToRowMajorDualKernel(
    const cuFloatComplex* src1, const cuFloatComplex* src2,
    cuFloatComplex* dst1, cuFloatComplex* dst2, 
    int rows, int cols) 
{
    int k = blockIdx.x * blockDim.x + threadIdx.x;
    if (k < rows * cols) {
        int i = k % rows;   // 列主序的行索引
        int j = k / rows;   // 列主序的列索引
        int new_index = i * cols + j;  // 行主序索引
        
        // 同时处理两个矩阵的相同位置元素
        dst1[new_index] = src1[k];
        dst2[new_index] = src2[k];
        
    }
}

// 修改后的矩阵重排函数
void rearrangeDualMatrices(
    cuFloatComplex* d_temp_transposed1, cuFloatComplex* d_temp_transposed2,
    cuFloatComplex* temp1, cuFloatComplex* temp2, 
    int rows, int cols) 
{
    const int threadsPerBlock = 256;
    int numElements = rows * cols;
    int blocksPerGrid = (numElements + threadsPerBlock - 1) / threadsPerBlock;
    
    // 单次内核启动处理两个矩阵
    convertColMajorToRowMajorDualKernel<<<blocksPerGrid, threadsPerBlock>>>(
        temp1, temp2, d_temp_transposed1, d_temp_transposed2, rows, cols);
    
    // 将结果拷贝回原指针（需确保内存不重叠）
    cudaMemcpy(temp1, d_temp_transposed1, numElements * sizeof(cuFloatComplex), cudaMemcpyDeviceToDevice);
    cudaMemcpy(temp2, d_temp_transposed2, numElements * sizeof(cuFloatComplex), cudaMemcpyDeviceToDevice);
}