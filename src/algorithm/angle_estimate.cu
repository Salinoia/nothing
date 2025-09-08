#include "utils.h"

#include <cuda_runtime.h>
#include <cuComplex.h>

// 内联函数：计算复数幅值的平方
__device__ __forceinline__ float norm2f(const cuFloatComplex val) {
    return val.x * val.x + val.y * val.y;
}


__global__ void crop_kernel(cuFloatComplex* input, cuFloatComplex* output, cuFloatComplex* input1, cuFloatComplex* output1,int N, int K) {
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    int total_output = 2048 * 3 * K;
    
    if (tid >= total_output) return;
    
    int block_idx = tid / (3 * K);
    int segment = (tid % (3 * K)) / K;
    int offset = tid % K;
    
    int input_idx;
    if (segment == 0) {
        input_idx = block_idx * N + offset;               // 前段
    } else if (segment == 1) {
        input_idx = block_idx * N + (N - K)/2 + offset;   // 中段
    } else {
        input_idx = block_idx * N + (N - K) + offset;     // 后段
    }
    
    output[tid] = input[input_idx];
    output1[tid] = input1[input_idx];
}

void launch_kernel_processColumns(cuFloatComplex* d_input, cuFloatComplex* d_output, cuFloatComplex* d_input1, cuFloatComplex* d_output1,int rows) {
    int K = (rows == 128) ? 32 : 64;
    int N =  rows;
    int total_output = 2048 * 3 * K;
    
    int threads_per_block = 256;
    int blocks = (total_output + threads_per_block - 1) / threads_per_block;
    
    crop_kernel<<<blocks, threads_per_block>>>(d_input, d_output,d_input1, d_output1, N, K);
    cudaDeviceSynchronize();
}


__global__ void get_angle(float* input, float* output,float* input1,float* output1, int rows, int cols,float thata1,float thata2,float thata3) {
    // 计算输出矩阵的总元素数
    int out_rows = rows ;
    int out_cols = cols ;
    int total_elements = out_rows * out_cols;
    
    // 全局线程索引
    int tid = blockIdx.x * blockDim.x + threadIdx.x;
    if (tid >= total_elements) return;

    // 计算当前线程处理的输出行列坐标
    int out_c = tid / rows;
    int out_r = tid % rows;

    // 计算对应的输入行列坐标
    int in_r = out_r / 4; // 输入行号
    int in_c_start = out_c * 3; // 输入起始列号

    // 计算三个输入元素的索引
    int in_idx0 = in_r + in_c_start * rows/4;
    int in_idx1 = in_r + (in_c_start + 1) * rows/4;
    int in_idx2 = in_r + (in_c_start + 2) * rows/4;

    //读取并累加三个复数

    float sum = (input[in_idx0]*thata1+ input[in_idx1]*thata2+ input[in_idx2]*thata3)/(input[in_idx0]+input[in_idx1]+input[in_idx2]);
    float sum1 = (input1[in_idx0]*thata1+ input1[in_idx1]*thata2+ input1[in_idx2]*thata3)/(input1[in_idx0]+input1[in_idx1]+input1[in_idx2]);


    // 写入结果到输出矩阵
    output[tid] = sum;
    output1[tid] = sum1;
   // output1[tid] = t4;

}

void launch_kernel_angle(float* d_input, float* d_output,float* d_input1, float* d_output1,int rows, int cols,float thata1,float thata2,float thata3) {
    int out_rows = rows * 4;
    int out_cols = cols / 3;
    int total_elements = out_rows * out_cols;

    // 设置线程块和网格大小
    int threads_per_block = 256;
    int blocks = (total_elements + threads_per_block - 1) / threads_per_block;

    get_angle<<<blocks, threads_per_block>>>(d_input, d_output,d_input1, d_output1, rows, cols,thata1, thata2,thata3);
}