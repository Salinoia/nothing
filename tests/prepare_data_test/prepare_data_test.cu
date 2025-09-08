#include <stdio.h>
#include <unistd.h>
#include "prepareData.h"
#include "test.h"
#include "utils.h"
#include "SimulatedStream.h"
#include "DataLoader.h"

// #define OUTPUT_S16
#define OUTPUT_U08
// #define ENABLE_RSVD

void frame_parse_test(){
    size_t currentModePackets = PACKET_NUM[0];//根据包的大小进行改变


    FILE* simulatedFile = fopen(SIMULATED_DATA_FILE_128, "rb");
    if (simulatedFile == NULL) {
        perror("Failed to open file");
    }
    U08* simulatedData;
    simulatedData = (U08*)malloc(SIMULATED_DATA_MAX_LEN * sizeof(U08));
    size_t simulatedDataLen = fread(simulatedData, 1, SIMULATED_DATA_MAX_LEN * sizeof(U08), simulatedFile);
    fclose(simulatedFile);

    // printf("simulated data stream (%zu bytes):\n", simulatedDataLen);
    // for (size_t i = 0; i < 16; i++)
    // {
    //     printf("%02X ", simulatedData[i]);
    // }
    // printf("... ");
    // for (size_t i = simulatedDataLen - 16; i < simulatedDataLen; i++){
    //     printf("%02X ", simulatedData[i]);
    // }
    // printf("\n");

    size_t processedDataLen = 0;
    U08* remainData = simulatedData;
    size_t remainDataLen = simulatedDataLen;
    U08* frameStart = NULL;
    // size_t frameLen = 0;

    int parsedFrameCount = 0;

    // processedDataLen < SINGLE_FRAME_LENGTH * currentModePackets
#ifdef OUTPUT_S16
    // 存储输出数据
    // 第i包，第j个点的[I/Q]数据
    // i * 1包内的点数(2048) * 2 + j * 2 + 0/1[I/Q]

    // 近距离数据
    //    short output0[2][TARGET_POINT_COUNT * 2];
    //    short output0[PARKET_NUM_MODE2][TARGET_POINT_COUNT * 2];
    short* output0 = NULL;
    output0 = (short*)malloc(currentModePackets * TARGET_POINT_COUNT * 2 * sizeof(short));
    
    // 远距离数据
    //    short output1[2][TARGET_POINT_COUNT * 2];
    //    short output1[PARKET_NUM_MODE2][TARGET_POINT_COUNT * 2];
    short* output1 = NULL;
    output1 = (short*)malloc(currentModePackets * TARGET_POINT_COUNT * 2 * sizeof(short));
#endif

#ifdef OUTPUT_U08
    // 存储输出数据
    // 近距离数据
    U08* output;
    output = (U08*)malloc(currentModePackets * FRAME_DATA_SIZE * sizeof(U08));//单位字节
    U08* outputPtr = output;
    
#endif

    PROFILE_START(prase_frame);
    while(processedDataLen < simulatedDataLen){
        // usleep(50000);

        int result = find_frame(remainData, remainDataLen, &frameStart, &remainData, &remainDataLen);
        // if(frameLen != SINGLE_FRAME_LENGTH){
        //     printf("frame length error...\n");
        //     break;
        // }
        if(result == 1){
//            U08* test = frameStart;
//            printf("%02X %02X %02X %02X\n", test[0], test[1], test[2], test[3]);

            parsedFrameCount++;
            printf("parsed 1 frame, parsedFrameCount[%d]\n", parsedFrameCount);
            U08* dataPackIndex = frameStart + FRAME_PACKET_OFFSET * sizeof(U08);
            unsigned int dataPackCount = (dataPackIndex[0]) << 8 | dataPackIndex[1];
//            printf("dataPackCount:%d\n", dataPackCount);
            U08* dataIndex = frameStart + FRAME_DATA_OFFSET * sizeof(U08);
//            test = dataIndex;
//            for(int i = 0; i < 8; i++){
//                printf("%02X ", test[i]);
//            }
//            printf("\n");

#ifdef OUTPUT_S16
            for(size_t i = 0; i < TARGET_POINT_COUNT; i++){
                // 近距离I路
//                output0[dataPackCount][2 * i] = (dataIndex[8 * i] << 8) | dataIndex[8 * i + 1];
                output0[dataPackCount * TARGET_POINT_COUNT * 2 + 2 * i] = (dataIndex[8 * i] << 8) | dataIndex[8 * i + 1];
                // 近距离Q路
//                output0[dataPackCount][2 * i + 1] = (dataIndex[8 * i + 2] << 8) | dataIndex[8 * i + 3];
                output0[dataPackCount * TARGET_POINT_COUNT * 2 + 2 * i + 1] = (dataIndex[8 * i + 2] << 8) | dataIndex[8 * i + 3];
                // 远距离I路
//                output1[dataPackCount][2 * i] = (dataIndex[8 * i + 4] << 8) | dataIndex[8 * i + 5];
                output1[dataPackCount * TARGET_POINT_COUNT * 2 + 2 * i] = (dataIndex[8 * i + 4] << 8) | dataIndex[8 * i + 5];
                // 远距离Q路
//                output1[dataPackCount][2 * i + 1] = (dataIndex[8 * i + 6] << 8) | dataIndex[8 * i + 7];
                output1[dataPackCount * TARGET_POINT_COUNT * 2 + 2 * i + 1] = (dataIndex[8 * i + 6] << 8) | dataIndex[8 * i + 7];
            }
#endif

#ifdef OUTPUT_U08
            memcpy(outputPtr, dataIndex, FRAME_DATA_SIZE * sizeof(U08));
            outputPtr += FRAME_DATA_SIZE * sizeof(U08);
#endif

        } else if(result == 2){     // 找到头但未找到尾
            printf("find frameHead but find frameRear failed\n");
        } else {                    // 未找到帧头
            printf("find frameHead failed\n");
        }
        processedDataLen += SINGLE_FRAME_LENGTH * sizeof(U08);
    }
    PROFILE_END(prase_frame, "解帧时长");

    free(simulatedData);

    printf("processedDataLen=%ld, simulatedDataLen=%ld\n", processedDataLen, simulatedDataLen);
    
#ifdef OUTPUT_S16
    printf("[0x%04X,0x%04X]\n", output0[0], output0[1]);
    printf("[0x%04X,0x%04X]\n", output1[0], output1[1]);
    printf("[0x%04X,0x%04X]\n", output0[2], output0[3]);
    printf("[0x%04X,0x%04X]\n", output1[2], output1[3]);

    printf("[0x%04X,0x%04X]\n", output0[TARGET_POINT_COUNT * 2 + 0], output0[TARGET_POINT_COUNT * 2 + 1]);
    printf("[0x%04X,0x%04X]\n", output1[TARGET_POINT_COUNT * 2 + 0], output1[TARGET_POINT_COUNT * 2 + 1]);

    // 第i包，第j个点的[I/Q]数据
    // i * 1包内的点数(2048) * 2 + j * 2 + 0/1[I/Q]
    printf("[0x%04X,0x%04X]\n", output0[127 * TARGET_POINT_COUNT * 2 + 0], output0[127 * TARGET_POINT_COUNT * 2 + 1]);
    printf("[0x%04X,0x%04X]\n", output1[127 * TARGET_POINT_COUNT * 2 + 0], output1[127 * TARGET_POINT_COUNT * 2 + 1]);
#endif

#ifdef OUTPUT_U08// 拿到输出的data的数据
    // for(int i = 0; i < 8; i++){
    //     printf("0x%02X ", output[i]);
    // }
    // printf("\n");
    // for(int i = 0; i < 8; i++){
    //     printf("0x%02X ", output[127 * FRAME_DATA_SIZE + i]);
    // }
    // printf("\n");

    int all_bytes_num = currentModePackets * FRAME_DATA_SIZE * sizeof(U08);

    U08* d_input_data ;
    cudaMalloc(&d_input_data,  all_bytes_num);

    cudaMemcpy(d_input_data, output,all_bytes_num, cudaMemcpyHostToDevice);

    cuFloatComplex * output1;
    cuFloatComplex * output2;
    cudaMalloc(&output1,  TARGET_POINT_COUNT*currentModePackets*sizeof(cuFloatComplex));
    cudaMalloc(&output2,  TARGET_POINT_COUNT*currentModePackets*sizeof(cuFloatComplex));

 
    PROFILE_START(read);
    transInt16ToFloatComplex(d_input_data,  output1, output2, all_bytes_num);
    PROFILE_END(read, "read time");


    cudaFree(d_input_data);
    cudaFree(output1);
    cudaFree(output2);

    //transInt16ToFloatComplex();

    free(output);
#endif

}

void frame_parse_loop(){

    size_t parseCount = 0;

    size_t currentModePackets = PACKET_NUM[0];//根据包的大小进行改变

    // 解帧缓存区(10M)
    U08* parseDataBuffer;
    parseDataBuffer = (U08*)malloc(PARSE_BUFFER_SIZE * sizeof(U08));

    size_t readDataSize = SINGLE_PARSE_SIZE[0];

    // 解帧缓存区写指针
    U08* parseDataBufferWritePtr = parseDataBuffer;

    // 缓存区内未解帧的数据长度(byte)
    size_t unparsedDataLen = 0;

    // 模拟数据
    U08* simulatedData;
    // 128包
    simulatedData = (U08*)malloc(SIMULATED_DATA_MAX_LEN * sizeof(U08));
    size_t simulatedDataLen = loadBinarySimulatedData(SIMULATED_DATA_FILE_128, simulatedData, SINGLE_PARSE_LENGTH[0]);
//    U08* simulatedReadPtr = simulatedData;

    printf("simulated data stream (%zu bytes):\n", simulatedDataLen);
    for (size_t i = 0; i < 16; i++)
    {
        printf("%02X ", simulatedData[i]);
    }
    printf("... ");
    for (size_t i = simulatedDataLen - 16; i < simulatedDataLen; i++){
        printf("%02X ", simulatedData[i]);
    }
    printf("\n");
    printf("-----------------------------------------------------------------------------------------\n");


    // 20250427: 创建模拟二进制流
    SimulatedStream<U08> simulatedStream(simulatedData, simulatedDataLen);


    // 存储输出数据
    // 近距离数据
    U08* output;
    output = (U08*)malloc(currentModePackets * FRAME_DATA_SIZE * sizeof(U08));//单位字节
    U08* outputPtr = output;
    
    for(;;){

        // 数据不足时，获取一个数据块
        if(unparsedDataLen < readDataSize){

            // 读取模拟数据
            // 判断是否有截断
            // if(simulatedReadPtr + readDataSize >= simulatedData + simulatedDataLen){
            //     size_t size1 = simulatedData + simulatedDataLen - simulatedReadPtr;
            //     size_t size2 = readDataSize - size1;
            //     memcpy(parseDataBufferWritePtr, simulatedReadPtr, size1);
            //     memcpy(parseDataBufferWritePtr + size1, simulatedData, size2);
            //     // if(size2 > )
            //     simulatedReadPtr = simulatedData + size2;
            //     // printf("write 2 times, size1[%ld]size2[%ld]...\n", size1, size2);
            // } else {
            //     // printf("write 1 times...\n");
            //     memcpy(parseDataBufferWritePtr, simulatedReadPtr, readDataSize);
            //     simulatedReadPtr += readDataSize;
            // }
            simulatedStream.readFromStream(parseDataBufferWritePtr, readDataSize);

            parseDataBufferWritePtr += readDataSize * sizeof(U08);
            unparsedDataLen += readDataSize * sizeof(U08);
            printf("load [%ld]bytes data, [%ld] bytes data in buffer\n", readDataSize, unparsedDataLen);
            
            

            // printf("parseDataBuffer:\n");
            // for (size_t i = 0; i < 16; i++)
            // {
            //     printf("%02X ", parseDataBuffer[i]);
            // }
            // printf("... ");
            // for (size_t i = readDataSize - 16; i < readDataSize; i++){
            //     printf("%02X ", parseDataBuffer[i]);
            // }
            // printf("\n");

            // for(int i = 0; i < 16; i++){
            //     printf("0x%02X ", parseDataBuffer[i]);
            // }
            // printf("\n");
        }

        // 已解出的数据帧计数
        int parsedFrameCount = 0;
        // 解帧缓冲区中，已解帧的数据长度
        size_t parsedDataLen = 0;
        // 解帧指针，指向当前开始解帧的位置
        U08* parsePtr = parseDataBuffer;
        // 剩余待解帧数据的长度
        size_t remainDataLen = unparsedDataLen;
        // 当前解帧操作完毕后，帧头的位置
        U08* curFrameStart = NULL;
        // 当前解帧操作完毕后，剩余数据的开始位置
        U08* remainFrameData = NULL;
        // 当前解帧操作完毕后，剩余数据的长度
        size_t remainFrameDataLen = 0;

        outputPtr = output;


        printf("parsedDataLen[%ld]\n", parsedDataLen);
        printf("-----------------------------------------------------------------------------------------\n");

        // 解帧过程
        // todo: 1.判断数据包号是否符合 2.数据帧中的工作状态是否与当前状态一致
        while(parsedDataLen < unparsedDataLen && parsedFrameCount < currentModePackets){
            // usleep(1000);
            // usleep(50000);
            

            // 解帧操作
            int result = find_frame(parsePtr, remainDataLen, &curFrameStart, &remainFrameData, &remainFrameDataLen);
            
            if(result == 1){            // 解出1个完整的数据帧

                // U08* test = frameStart;
                // printf("%02X %02X %02X %02X\n", test[0], test[1], test[2], test[3]);

                // 解帧结果填充到矩阵
                memcpy(outputPtr, curFrameStart, FRAME_DATA_SIZE * sizeof(U08));
                outputPtr += FRAME_DATA_SIZE * sizeof(U08);
                // 解帧计数++
                parsedFrameCount++;
                // 已解帧的数据长度
                parsedDataLen += (remainFrameData - parsePtr) * sizeof(U08);
                // parsedDataLen += SINGLE_FRAME_LENGTH * sizeof(U08);
                // parsedDataLen += unparsedDataLen - remainFrameDataLen;
                size_t singleParsedDataLen = remainFrameData - parsePtr;
                // 下一次解帧开始的位置: 剩余数据
                parsePtr = remainFrameData;
                remainDataLen = remainFrameDataLen;

                // printf("parsedFrameCount[%03d], prased[%ld/%ld]bytes data, parsedDataLen[%ld]bytes,remainDataLen[%ld]bytes remainFrameDataLen[%ld]bytes\n", 
                //     parsedFrameCount, singleParsedDataLen, SINGLE_FRAME_LENGTH, parsedDataLen, remainDataLen, remainFrameDataLen);
                
                // if(parsedFrameCount >= 1){
                //     return;
                // }

            } else if(result == 2){     // 找到头但未找到尾
                printf("find frameHead but find frameRear failed\n");
            } else {                    // 未找到帧头
                printf("find frameHead failed\n");
            }

            
        }

        if(parsedFrameCount == currentModePackets){
            // 数据块加入解帧-rsvd队列
            parsedFrameCount = 0;
            for(int i = 0; i < 8; i++){
                printf("0x%02X ", output[i]);
            }
            printf("\n");
            for(int i = 0; i < 8; i++){
                printf("0x%02X ", output[127 * FRAME_DATA_SIZE + i]);
            }
            parseCount++;
            printf("\n");
            printf("parse count[%ld]\n", parseCount);
            printf("-----------------------------------------------------------------------------------------\n");
        }

        // 如果完成解帧后还有剩余数据
        if(remainFrameDataLen > 0){
            memcpy(parseDataBuffer, remainFrameData, remainFrameDataLen * sizeof(U08));
            parseDataBufferWritePtr = parseDataBuffer + remainFrameDataLen * sizeof(U08);
            unparsedDataLen = remainFrameDataLen;
        } else {
            parseDataBufferWritePtr = parseDataBuffer;
            unparsedDataLen = 0;
        }
        printf("unparsedDataLen[%ld]\n", unparsedDataLen);
        usleep(1000);

        
    }
    free(parseDataBuffer);
    free(simulatedData);
    free(output);


#ifdef ENABLE_RSVD
    int all_bytes_num = currentModePackets * FRAME_DATA_SIZE * sizeof(U08);

    U08* d_input_data ;
    cudaMalloc(&d_input_data,  all_bytes_num);

    cudaMemcpy(d_input_data, output,all_bytes_num, cudaMemcpyHostToDevice);

    cuFloatComplex * output1;
    cuFloatComplex * output2;
    cudaMalloc(&output1,  TARGET_POINT_COUNT*currentModePackets*sizeof(cuFloatComplex));
    cudaMalloc(&output2,  TARGET_POINT_COUNT*currentModePackets*sizeof(cuFloatComplex));

 
    PROFILE_START(read);
    transInt16ToFloatComplex(d_input_data,  output1, output2, all_bytes_num);
    PROFILE_END(read, "read time");


    cudaFree(d_input_data);
    cudaFree(output1);
    cudaFree(output2);

    //transInt16ToFloatComplex();

#endif

}

int main()
{
//    frame_parse_test();
    frame_parse_loop();

    return 0;
}