#include <iostream>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "prepareData.h"
#include "DataLoader.h"

#define TEMPLATE_DATA_128 "/home/nvidia/workspace/cuda/pcie_streamed/tests/generate_simulated_data/template_data_128.bin"
#define TEMPLATE_DATA_256 "/home/nvidia/workspace/cuda/pcie_streamed/tests/generate_simulated_data/template_data_256.bin"

typedef struct{
    size_t dataLen;
    int dataPacketCount;
    U08 workMode;
    // char info[256];
}SimulatedDataConfig;



void generate_normal_simulated_data(char* inputFile, SimulatedDataConfig config, char* outputFile){
    
    U08* simulatedData = (U08*)malloc(SIMULATED_DATA_MAX_LEN * sizeof(U08));
    size_t loadedDataLen = loadBinarySimulatedData(inputFile, simulatedData, config.dataLen);
    
    // printf("generate simulated data started...\n");
    for(int i = 0; i < config.dataPacketCount; i++){
        simulatedData[i * SINGLE_FRAME_LENGTH + SUFRACENUM_WORKMODE_OFFSET] |= config.workMode;

        simulatedData[i * SINGLE_FRAME_LENGTH + FRAME_IMPLUSE_OFFSET] = ((0xFF00 & i) >> 8);
        simulatedData[i * SINGLE_FRAME_LENGTH + FRAME_IMPLUSE_OFFSET + 1] = (0xFF & i);

        simulatedData[i * SINGLE_FRAME_LENGTH + FRAME_PACKET_OFFSET] = ((0xFF00 & i) >> 8);
        simulatedData[i * SINGLE_FRAME_LENGTH + FRAME_PACKET_OFFSET + 1] = (0xFF & i);

        printf("frame[%3d]: ", i);
        for(int j = 0; j < 16; j++){
            printf("0x%02X ", simulatedData[i * SINGLE_FRAME_LENGTH + j]);
        }
        printf("\n");
    }
    // printf("generate simulated data ended...\n");

    FILE *outFile = fopen(outputFile, "wb");
    if (!outFile) {
        perror("Failed to create output file!");
        fclose(outFile);
    }
    fwrite(simulatedData, 1, config.dataLen, outFile);
    fclose(outFile);

    printf("generated simulated file %s\n", outputFile);

}

void generate_simulated_128_data(char* inputFile, SimulatedDataConfig config, char* outputFile){
    U08* dataTemplate = (U08*)malloc(SINGLE_FRAME_LENGTH * PACKET_NUM[config.workMode] * sizeof(U08));
    U08* simulatedData = (U08*)malloc(SINGLE_PARSE_LENGTH[config.workMode] * sizeof(U08));
    size_t loadedDataLen = loadBinarySimulatedData(inputFile, dataTemplate, SINGLE_FRAME_LENGTH * PACKET_NUM[config.workMode]);
    
    // printf("generate simulated data started...\n");
    U08 *readPtr = dataTemplate;
    U08 *writePtr = simulatedData;
    U16 dataPacketNum = 0;
    U16 implusePacketNum = 0;
    for(int i = 0; i < config.dataPacketCount; i++){
        for(int j = 0; j < BEAM_COUNT; j++){
            memcpy(writePtr, readPtr, SINGLE_FRAME_LENGTH);


            writePtr[SUFRACENUM_WORKMODE_OFFSET] |= config.workMode;

            writePtr[BEAMNUM_OFFSET] = BEAM_NUM[j];
    
            writePtr[FRAME_IMPLUSE_OFFSET] = ((0xFF00 & implusePacketNum) >> 8);
            writePtr[FRAME_IMPLUSE_OFFSET + 1] = (0xFF & implusePacketNum);
    
            writePtr[FRAME_PACKET_OFFSET] = ((0xFF00 & dataPacketNum) >> 8);
            writePtr[FRAME_PACKET_OFFSET + 1] = (0xFF & dataPacketNum);
            printf("frame[%3d]: ", i * BEAM_COUNT + j);
            for(int k = 0; k < 28; k++){
                printf("0x%02X ", writePtr[k]);
            }
            printf("\n");
            writePtr += SINGLE_FRAME_LENGTH;
            dataPacketNum++;
        }
        readPtr += SINGLE_FRAME_LENGTH;
        implusePacketNum++;

    }
    // printf("generate simulated data ended...\n");

    FILE *outFile = fopen(outputFile, "wb");
    if (!outFile) {
        perror("Failed to create output file!");
        fclose(outFile);
    }
    fwrite(simulatedData, 1, config.dataLen, outFile);
    fclose(outFile);

    printf("generated simulated file %s\n", outputFile);
}

int main(){

    SimulatedDataConfig config;

    // // mode0_128帧模拟数据
    // config.dataLen = SINGLE_PARSE_LENGTH[0];
    // config.dataPacketCount = PACKET_NUM[0];
    // config.workMode = 0;
    // generate_normal_simulated_data(TEMPLATE_DATA_128, config, SIMULATED_DATA_MODE0_128);

    // // mode1_128帧模拟数据
    // config.dataLen = SINGLE_PARSE_LENGTH[1];
    // config.dataPacketCount = PACKET_NUM[1];
    // config.workMode = 1;
    // generate_normal_simulated_data(TEMPLATE_DATA_128, config, SIMULATED_DATA_MODE1_128);

    // // mode2_256帧模拟数据
    // config.dataLen = SINGLE_PARSE_LENGTH[2];
    // config.dataPacketCount = PACKET_NUM[2];
    // config.workMode = 2;
    // generate_normal_simulated_data(TEMPLATE_DATA_256, config, SIMULATED_DATA_MODE2_256);
    
    // mode1 5 * 128帧模拟数据
    config.dataLen = SINGLE_PARSE_LENGTH[1];
    config.dataPacketCount = PACKET_NUM[1];
    config.workMode = 1;
    generate_simulated_128_data(TEMPLATE_DATA_128, config, SIMUALTED_DATA_128);


    return 0;
}