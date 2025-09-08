#include <fstream>
#include <stdio.h>
#include <unistd.h>

#include "utils.h"
#include "FrameParser_10yuan.h"
#include "SimulatedStream.h"
#include "prepareData.h"

// 定义两个二进制文件的路径
const std::string output0Path = SOURCE_DIR "/tests/frame_parser_test/output0.bin";
const std::string output1Path = SOURCE_DIR "/tests/frame_parser_test/output1.bin";

#define PCIE_SIMULATED_DATA_FILE0    "/home/nvidia/workspace/cuda/pcie_streamed/binData/10yuan/simualted_10km_v1_channel0.bin"
#define PCIE_SIMULATED_DATA_FILE1    "/home/nvidia/workspace/cuda/pcie_streamed/binData/10yuan/simualted_10km_v1_channel1.bin"


#include "test.h"
// int main() {
//     // 定义数据长度为50MB（以16bit为单位计算）
//     constexpr size_t data_16bitlen = 50 * 1024 * 1024 / 2;

//     // 打印文件路径信息
//     std::cout << "output0.bin 路径: " << output0Path << std::endl;
//     std::cout << "output1.bin 路径: " << output1Path << std::endl;

//     // 创建两个数据处理器结构体
//     Modified_DataStruct process_data0;
//     Modified_DataStruct process_data1;

//     // 分配缓冲区内存（每个缓冲区大小 = 数据长度 * 2字节）
//     char* ptr0 = new char[data_16bitlen * 2];
//     char* ptr1 = new char[data_16bitlen * 2];

//     // 读取两个二进制文件
//     readBinaryFile(output0Path, data_16bitlen, ptr0, true);
//     readBinaryFile(output1Path, data_16bitlen, ptr1, true);

//     // 解析帧数据
//     PROFILE_START(frame_parser);
//     frameParser_C_Style(ptr0, data_16bitlen, &process_data0);
//     frameParser_C_Style(ptr1, data_16bitlen, &process_data1);
//     PROFILE_END(frame_parser, "Frame Parser Time");

//     // 执行实时MTD处理
//     RealTimeMTD(&process_data0, &process_data1);

//     // 释放内存
//     delete[] ptr0;
//     delete[] ptr1;

//     return 0;
// }

const size_t SIMLUATED_DATA_LEN_10YUAN = 50 * 1024 * 1024;
const size_t SINGLE_READ_LEN = 1 * 1024 * 1024;
const size_t PARSE_BUFFER_LEN = 2 * SINGLE_READ_LEN;

int main(){
    U08* simulatedData;
    simulatedData = (U08*)malloc(SIMLUATED_DATA_LEN_10YUAN);

    FILE* simulatedFile = fopen(PCIE_SIMULATED_DATA_FILE0, "rb");
    if(simulatedFile == NULL){
        perror("Faileed to open simulated file");
    }
    size_t simulatedDataLen = fread(simulatedData, 1, SIMLUATED_DATA_LEN_10YUAN, simulatedFile);
    fclose(simulatedFile);

    SimulatedStream<U08> simulatedStream(simulatedData, simulatedDataLen);

    U08* parseBuffer = (U08*)malloc(PARSE_BUFFER_LEN);
    U08* readPtr = parseBuffer;
    U08* parsePtr = parseBuffer;
    size_t remainDataLen = 0;

    U08* currentFrameStart = nullptr;
    U08* reaminDataStart = nullptr;
    size_t currentFrameLen = 0;
    size_t remainFrameDataLen = 0;

    size_t parseCount = 0;

    for(;;){
        if(remainDataLen < SINGLE_PRT_MAX_LEN){
            if((readPtr + SINGLE_READ_LEN) > (parseBuffer + PARSE_BUFFER_LEN)){
                memcpy(parseBuffer, parsePtr, remainDataLen);
                readPtr = parseBuffer + remainDataLen;
                parsePtr = parseBuffer;
            }
            simulatedStream.readFromStream(readPtr, SINGLE_READ_LEN);
            readPtr += SINGLE_READ_LEN;
            remainDataLen += SINGLE_READ_LEN;
        }

        U08 parseResult = parse_single_prt(parsePtr, remainDataLen, &currentFrameStart, &currentFrameLen, &reaminDataStart, &remainFrameDataLen);

        if(parseResult == FIND_FRAME){
            parseCount++;
            printf("parseCount[%d]frameLen[%lld]:\n", parseCount, currentFrameLen);
            for(int i = 0; i < 32 * 4; i++){
                printf("0x%02X ", currentFrameStart[i]);
                // if(i != 0 && i % 32 == 0){
                //     printf("\n");
                // }
                if((i + 1) % 32 == 0){
                    printf("\n");
                }
            }
            printf("......\n");
            for(int i = 0; i < 32 * 2; i++){
                printf("0x%02X ", currentFrameStart[i + currentFrameLen - 32 * 2]);
                if((i + 1) % 32 == 0){
                    printf("\n");
                }
            }
            printf("-----------------------------------------------------------------------------------------------\n");

            remainDataLen = remainFrameDataLen;
            parsePtr = reaminDataStart;

        } else {
            parsePtr = parseBuffer;
            remainDataLen = 0;
        }

        usleep(15000);



    }

    return 0;
}
