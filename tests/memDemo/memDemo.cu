#include <iostream>
#include <cuda_runtime.h>

#define N (10 * 1024 * 1024)
#define MESSAGESIZE (N * sizeof(float))

void checkCudaError(cudaError_t err) {
    if (err != cudaSuccess) {
        std::cerr << "CUDA error: " << cudaGetErrorString(err) << std::endl;
        exit(EXIT_FAILURE);
    }
}

__global__ void simpleKernel(float* data, int n) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx < n) {
        data[idx] += 1.0f; // Simple operation to process the data on GPU
    }
}

void cpuPostProcessing(float* data, int n) {
    for (int i = 0; i < n; ++i) {
        data[i] *= 2.0f; // Simple operation to process the data on CPU
    }
}

void performMemoryTransferAndProcessing(void* h_data, void* d_data, size_t size, const char* type) {
    cudaEvent_t start, stop;
    cudaEvent_t cpy_start, cpy_stop;
    cudaEvent_t cpu_start, cpu_stop;
    cudaEvent_t gpu_start, gpu_stop;

    float milliseconds = 0;

    cudaEventCreate(&start);
    cudaEventCreate(&cpy_start);
    cudaEventCreate(&stop);
    cudaEventCreate(&cpy_stop);
    cudaEventCreate(&cpu_start);
    cudaEventCreate(&cpu_stop);
    cudaEventCreate(&gpu_start);
    cudaEventCreate(&gpu_stop);

    cudaEventRecord(start, 0);

    cudaEventRecord(cpu_start);
    cpuPostProcessing(static_cast<float*>(h_data), N); // Processing on CPU
    cudaEventRecord(cpu_stop);
    cudaEventSynchronize(cpu_stop);
    cudaEventElapsedTime(&milliseconds, cpu_start, cpu_stop);
    std::cout << "cpu time2 " << milliseconds << "ms" << std::endl;

    cudaEventRecord(cpy_start, 0);
    cudaMemcpy(d_data, h_data, size, cudaMemcpyHostToDevice); // HtoD transfer
    cudaEventRecord(cpy_stop, 0);
    cudaEventSynchronize(cpy_stop);
    cudaEventElapsedTime(&milliseconds, cpy_start, cpy_stop);
    std::cout << "HtoD cpy time " << milliseconds << "ms" << std::endl;

    cudaEventRecord(gpu_start);
    simpleKernel<<<(N + 255) / 256, 256>>>(static_cast<float*>(d_data), N); // Processing on GPU
    cudaEventRecord(gpu_stop);
    cudaEventSynchronize(gpu_stop);
    cudaEventElapsedTime(&milliseconds, gpu_start, gpu_stop);
    std::cout << "gpu time " << milliseconds << "ms" << std::endl;

    cudaEventRecord(cpy_start, 0);
    cudaMemcpy(h_data, d_data, size, cudaMemcpyDeviceToHost); // DtoH transfer
    cudaEventRecord(cpy_stop, 0);
    cudaEventSynchronize(cpy_stop);
    cudaEventElapsedTime(&milliseconds, cpy_start, cpy_stop);
    std::cout << "DtoH cpy time " << milliseconds << "ms" << std::endl;
    
    cudaEventRecord(cpu_start);
    cpuPostProcessing(static_cast<float*>(h_data), N); // Processing on CPU
    cudaEventRecord(cpu_stop);
    cudaEventSynchronize(cpu_stop);
    cudaEventElapsedTime(&milliseconds, cpu_start, cpu_stop);
    std::cout << "cpu time2 " << milliseconds << "ms" << std::endl;
    
    cudaEventRecord(stop, 0);
    cudaEventSynchronize(stop);
    cudaEventElapsedTime(&milliseconds, start, stop);

    std::cout << "Total time " << type << ": " << milliseconds << " ms\n";

    cudaEventDestroy(start);
    cudaEventDestroy(stop);
}

void performUnifiedOrPinnedMemoryProcessing(void* data, size_t size, const char* type) {
    cudaEvent_t start, stop;
    // cudaEvent_t cpy_start, cpy_stop;
    cudaEvent_t cpu_start, cpu_stop;
    cudaEvent_t gpu_start, gpu_stop;
    float milliseconds = 0;

    cudaEventCreate(&start);
    cudaEventCreate(&stop);
    // cudaEventCreate(&cpy_start);
    // cudaEventCreate(&cpy_stop);
    cudaEventCreate(&cpu_start);
    cudaEventCreate(&cpu_stop);
    cudaEventCreate(&gpu_start);
    cudaEventCreate(&gpu_stop);
    

    cudaEventRecord(start, 0);

    cudaEventRecord(cpu_start);
    // Accessing data on the host triggers a DtoH transfer automatically
    cpuPostProcessing(static_cast<float*>(data), N); // Processing on CPU
    cudaEventRecord(cpu_stop);
    cudaEventSynchronize(cpu_stop);
    cudaEventElapsedTime(&milliseconds, cpu_start, cpu_stop);
    std::cout << "cpu time1 " << milliseconds << "ms" << std::endl;

    cudaEventRecord(gpu_start);
    simpleKernel<<<(N + 255) / 256, 256>>>(static_cast<float*>(data), N); // Processing on GPU
    cudaEventRecord(gpu_stop);
    cudaEventSynchronize(gpu_stop);
    cudaEventElapsedTime(&milliseconds, gpu_start, gpu_stop);
    std::cout << "gpu time " << milliseconds << "ms" << std::endl;

    // cudaEventRecord(cpy_start, 0);
    // cudaMemcpy(data, data, size, cudaMemcpyDeviceToHost);
    // cudaEventRecord(cpy_stop, 0);
    // cudaEventSynchronize(cpy_stop);
    // cudaEventElapsedTime(&milliseconds, cpy_start, cpy_stop);
    // std::cout << "cpy time " << milliseconds << "ms" << std::endl;

    cudaEventRecord(cpu_start);
    // Accessing data on the host triggers a DtoH transfer automatically
    cpuPostProcessing(static_cast<float*>(data), N); // Processing on CPU
    cudaEventRecord(cpu_stop);
    cudaEventSynchronize(cpu_stop);
    cudaEventElapsedTime(&milliseconds, cpu_start, cpu_stop);
    std::cout << "cpu time2 " << milliseconds << "ms" << std::endl;

    cudaEventRecord(stop, 0);
    cudaEventSynchronize(stop);
    cudaEventElapsedTime(&milliseconds, start, stop);

    std::cout << "Total time " << type << ": " << milliseconds << " ms\n";

    cudaEventDestroy(start);
    cudaEventDestroy(stop);
}

int main() {

    for (int i = 1; i <= 10; i++){
        std::cout << "test count:" << i << std::endl;
        std::cout << "-------------------------------------------------------------------------------------" << std::endl;

        // Initialize host data
        float* h_data = new float[N];
        for (int i = 0; i < N; ++i) {
            h_data[i] = static_cast<float>(i);
        }
    
        
        // Paged Memory
        float* d_paged_data;
        cudaMalloc((void**)&d_paged_data, MESSAGESIZE);
        performMemoryTransferAndProcessing(h_data, d_paged_data, MESSAGESIZE, "Paged Memory");
        cudaFree(d_paged_data);
    
    
        std::cout << "-------------------------------------------------------------------------------------" << std::endl;
    
        // // Pinned Memory
        // float* h_pinned_data;
        // cudaHostAlloc((void**)&h_pinned_data, MESSAGESIZE, cudaHostAllocDefault);
        // float* d_pinned_data;
        // cudaMalloc((void**)&d_pinned_data, MESSAGESIZE);
        // cudaMemcpy(d_pinned_data, h_pinned_data, MESSAGESIZE, cudaMemcpyHostToDevice); // Copy initialized data to device
        // performUnifiedOrPinnedMemoryProcessing(h_pinned_data, MESSAGESIZE, "Pinned Memory");
        // cudaFree(d_pinned_data);
        // cudaFreeHost(h_pinned_data);
    
        // Unified Memory
        float* um_data;
        cudaMallocManaged((void**)&um_data, MESSAGESIZE);
        for (int i = 0; i < N; ++i) {
            um_data[i] = static_cast<float>(i);
        }
        performUnifiedOrPinnedMemoryProcessing(um_data, MESSAGESIZE, "Unified Memory");
        cudaFree(um_data);
        delete[] h_data;
        
        std::cout << "=====================================================================================" << std::endl;
    }



    return 0;
}



