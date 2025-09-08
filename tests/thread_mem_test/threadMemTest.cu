#include <pthread.h>

#include "utils.h"
#include "DataPool.h"
// #include "printf.h"
#include "DataTypeDef.h"
#include "test.h"

const size_t TEST_DATA_SZIE = 10 * 1024 * 1024;
const U08 QUEUE_SIZE = 2;

__global__ void simpleKernel(float* data, int n) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx < n) {
        data[idx] += 1.0f; // Simple operation to process the data on GPU
    }
}

__global__ void kernelCasting(U08* inputData, float* outputData, int n) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx < n) {
        outputData[idx] = static_cast<float>(inputData[idx]); // Simple operation to process the data on GPU
    }
}

void cpuProcessing1(U08* data, int n){
    static int count = 0;
    for (int i = 0; i < n; i++){
        data[i] = (count + i) & 0xFF;
    }
    count++;
}

void cpuProcessing2(float* data, int n) {
    // cudaMemcpy(data, data, n * sizeof(float), cudaMemcpyDeviceToHost);
    for (int i = 0; i < n; ++i) {
        data[i] *= 2.0f; // Simple operation to process the data on CPU
    }
}

void cpuCastProcessing(U08* inputData, float* outputData, int n){
    for (int i = 0; i < n; i++){
        outputData[i] = inputData[i] * 1.0;
    }
}

class TestProcessBlock1 : public AbstractDataBlock {
public:
    U08* unified_data;

    TestProcessBlock1(int id) : AbstractDataBlock(id){
        // this -> id = id;
        // cudaMallocManaged((void**)&unified_data, TEST_DATA_SZIE * sizeof(U08));
        // std::cout << "TestProcessBlock1: id=" << this -> id << " created...\n";
    }

    ~TestProcessBlock1(){
        cudaFree(unified_data);
    }

    void print() const{
        std::cout << "TestProcessBlock1: id=" << this -> id << "\n";
    }
};

class TestProcessBlock2 : public AbstractDataBlock {
public:
    float* unified_data;

    TestProcessBlock2(int id) : AbstractDataBlock(id){
        // this -> id = id;
        cudaMallocManaged((void**)&unified_data, TEST_DATA_SZIE * sizeof(float));
        std::cout << "TestProcessBlock2: id=" << this -> id << " created...\n";
    }

    ~TestProcessBlock2(){
        cudaFree(unified_data);
    }

    void print() const{
        std::cout << "TestProcessBlock1: id=" << this -> id << "\n";
    }
};

typedef struct{
    DoubleLinkedQueue* cpu1_gpu_pool;
    DoubleLinkedQueue* cpu1_gpu_queue;
}CPUParams1;


typedef struct{
    DoubleLinkedQueue* cpu1_gpu_pool;
    DoubleLinkedQueue* cpu1_gpu_queue;

    DoubleLinkedQueue* gpu_cpu2_pool;
    DoubleLinkedQueue* gpu_cpu2_queue; 
}GPUParams;

typedef struct{
    DoubleLinkedQueue* gpu_cpu2_pool;
    DoubleLinkedQueue* gpu_cpu2_queue;
}CPUParams2;

void* cpu1_process(void* args){
    CPUParams1* params = (CPUParams1*) args;
    DoubleLinkedQueue* cpu1_gpu_pool = params -> cpu1_gpu_pool;
    DoubleLinkedQueue* cpu1_gpu_queue = params -> cpu1_gpu_queue;
    size_t count = 1;

    TestProcessBlock1* block = nullptr;
    for(;;){
        printf("[cpu1_process]: get block...\n");
        block = (TestProcessBlock1*)cpu1_gpu_pool -> pop();
        // cudaMemcpy(block -> unified_data, block -> unified_data, TEST_DATA_SZIE * sizeof(U08), cudaMemcpyDeviceToHost);
        cpuProcessing1(block -> unified_data, TEST_DATA_SZIE);
        printf("[cpu1_process]: count[%lld]:", count);
        for(int i = 0; i < 16; i++){
            printf("%d ", block -> unified_data[i]);
        }
        printf("\n");
        printf("[cpu1_process]: push block...\n");
        cpu1_gpu_queue -> push(block);
        count++;
        block = nullptr;
    }
}

void* gpu_process(void* args){
    GPUParams* params = (GPUParams*) args;
    DoubleLinkedQueue* cpu1_gpu_pool = params -> cpu1_gpu_pool;
    DoubleLinkedQueue* cpu1_gpu_queue = params -> cpu1_gpu_queue;
    DoubleLinkedQueue* gpu_cpu2_pool = params -> gpu_cpu2_pool;
    DoubleLinkedQueue* gpu_cpu2_queue = params -> gpu_cpu2_queue;
    size_t count = 1;

    TestProcessBlock1* block1;
    TestProcessBlock2* block2;
    for(;;){
        printf("[gpu_process]: get block1...\n");
        block1 = (TestProcessBlock1*)cpu1_gpu_queue -> pop();
        printf("[gpu_process]: get block2...\n");
        block2 = (TestProcessBlock2*)gpu_cpu2_pool -> pop();
        printf("[gpu_process]: count[%lld]...\n", count);
        // cpuCastProcessing(block1 -> unified_data, block2 -> unified_data, TEST_DATA_SZIE);
        // simpleKernel<<<(TEST_DATA_SZIE + 255) / 256, 256>>>(static_cast<float*>(block2 -> unified_data), TEST_DATA_SZIE); // Processing on GPU
        // cudaDeviceSynchronize();
        kernelCasting<<<(TEST_DATA_SZIE + 255) / 256, 256>>>(block1 -> unified_data, block2 -> unified_data, TEST_DATA_SZIE);
        cudaDeviceSynchronize();
        // cudaMemcpy(block2 -> unified_data, block2 -> unified_data, TEST_DATA_SZIE * sizeof(float), cudaMemcpyDeviceToHost);
        printf("[gpu_process]: push block1...\n");
        gpu_cpu2_queue -> push(block2);
        printf("[gpu_process]: push block2...\n");
        cpu1_gpu_pool -> push(block1);
        count++;
        block1 = nullptr;
        block2 = nullptr;
    }
}

void* cpu2_process(void* args){
    CPUParams2* params = (CPUParams2*) args;
    DoubleLinkedQueue* gpu_cpu2_pool = params -> gpu_cpu2_pool;
    DoubleLinkedQueue* gpu_cpu2_queue = params -> gpu_cpu2_queue;
    size_t count = 1;

    TestProcessBlock2* block;
    for(;;){
        printf("[cpu2_process]: get block...\n");
        block = (TestProcessBlock2*)gpu_cpu2_queue -> pop();
        // cudaMemcpy(block -> unified_data, block -> unified_data, TEST_DATA_SZIE * sizeof(float), cudaMemcpyDeviceToHost);
        cpuProcessing2(block -> unified_data, TEST_DATA_SZIE);
        printf("[cpu2_process]: count[%lld]:", count);
        for(int i = 0; i < 16; i++){
            printf("%.2f ", block -> unified_data[i]);
        }
        printf("\n");
        printf("[cpu2_process]: push block...\n");
        gpu_cpu2_pool -> push(block);
        count++;
        block = nullptr;
    }
}

int main(){
    U08* unified_data_u08;
    float* unified_data_float;
    cudaMallocManaged((void**)&unified_data_u08, QUEUE_SIZE * TEST_DATA_SZIE * sizeof(U08));
    cudaMallocManaged((void**)&unified_data_float, QUEUE_SIZE * TEST_DATA_SZIE * sizeof(float));
    
    DoubleLinkedQueue cpu1_gpu_pool(QUEUE_SIZE);
    TestProcessBlock1* curBlock1 = nullptr;
    for(int i = 0; i < QUEUE_SIZE; i++){
        curBlock1 = new TestProcessBlock1(i);
        curBlock1 -> unified_data = unified_data_u08 + i * TEST_DATA_SZIE * sizeof(U08);
        cpu1_gpu_pool.push(curBlock1);
        // cpu1_gpu_pool.push(new TestProcessBlock1(i));
    }
    DoubleLinkedQueue cpu1_gpu_queue(QUEUE_SIZE);

    DoubleLinkedQueue gpu_cpu2_pool(QUEUE_SIZE);
    TestProcessBlock2* curBlock2 = nullptr;
    for(int i = 0; i < QUEUE_SIZE; i++){
        curBlock2 = new TestProcessBlock2(i);
        curBlock2 -> unified_data = unified_data_float + i * TEST_DATA_SZIE * sizeof(float);
        gpu_cpu2_pool.push(curBlock2);
        // gpu_cpu2_pool.push(new TestProcessBlock2(i));
    }
    DoubleLinkedQueue gpu_cpu2_queue(QUEUE_SIZE);

    CPUParams1 cpuParams1;
    cpuParams1.cpu1_gpu_pool = &cpu1_gpu_pool;
    cpuParams1.cpu1_gpu_queue = &cpu1_gpu_queue;

    GPUParams gpuParams;
    gpuParams.cpu1_gpu_pool = &cpu1_gpu_pool;
    gpuParams.cpu1_gpu_queue = &cpu1_gpu_queue;
    gpuParams.gpu_cpu2_pool = &gpu_cpu2_pool;
    gpuParams.gpu_cpu2_queue = &gpu_cpu2_queue;

    CPUParams2 cpuParams2;
    cpuParams2.gpu_cpu2_pool = &gpu_cpu2_pool;
    cpuParams2.gpu_cpu2_queue = &gpu_cpu2_queue;

    pthread_t loggerThread;
    pthread_t cpu1Thread;
    pthread_t gpuThread;
    pthread_t cpu2Thread;

    // init_log_queue();

    // pthread_create(&loggerThread, nullptr, logger_thread, &loggerParams);
    pthread_create(&cpu1Thread, nullptr, cpu1_process, &cpuParams1);
    pthread_create(&gpuThread, nullptr, gpu_process, &gpuParams);
    pthread_create(&cpu2Thread, nullptr, cpu2_process, &cpuParams2);

    // pthread_join(loggerThread, nullptr);
    pthread_join(cpu1Thread, nullptr);
    pthread_join(gpuThread, nullptr);
    pthread_join(cpu2Thread, nullptr);


    return 0;
}