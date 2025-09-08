#include <cublas_v2.h>
#include <cusolverDn.h>

#include <fstream>

#include "test.h"
#include "utils.h"

int main(){
    
    int numElements = 10;
    const int block = 256;
    const int grid = (numElements + block - 1) / block;


    

    __half* d_MFout;
    cudaMalloc(&d_MFout, sizeof(__half) * numElements * 2);

    __half* h_input_data = (__half*) malloc(numElements * sizeof(__half) * 2);
    // cudaMalloc(&h_input_data, numElements * sizeof(__half) * 2, cudaHostAllocDefault);

    // 分配设备端内存（推荐）
    cuFloatComplex* d_MFout_Float;
    cudaMalloc(&d_MFout_Float, sizeof(cuFloatComplex) * numElements);

    
    for (int i = 0; i < numElements * 2; i++) {
        __half r = (__half) (rand()* 1.0f / RAND_MAX);
        float t = (float) rand() / RAND_MAX;

        h_input_data[i] = r;
    }

    cudaMemcpy(d_MFout, h_input_data, sizeof(__half) * numElements * 2, cudaMemcpyHostToDevice);
    convertHalfToFloat<<<block, grid>>>(d_MFout, d_MFout_Float, numElements);

    cudaDeviceSynchronize(); 



    int print_num=5;
    cuFloatComplex* temp = (cuFloatComplex*) malloc(print_num* sizeof(cuFloatComplex));
    // cudaMemcpy(temp,d_MFout_Float, print_num * sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
    // for (int i = 0; i < numElements; i = i + 2){
    //     temp[i].x = __half2float(h_input_data[i]);
    //     temp[i].y = __half2float(h_input_data[i+1]); 
    // }
    std::cout << "rsvd result:\n";
    for (int i = 0; i < print_num; ++i) {
        printf("    [%d] (%.6f, %.6f)\n", i, temp[i].x, temp[i].y);
    }
    free(temp);


    cudaFree(d_MFout_Float);
    cudaFree(d_MFout);
    free(h_input_data);



    return 0;
}