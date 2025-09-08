#include "utils.h"

// ---------------------- 修改FFTShift Kernel ----------------------
__global__ void fftShiftKernel2d(cuFloatComplex* data, float* abs_result, int q, int k) {
    const int row_idx = blockIdx.x * blockDim.x + threadIdx.x;  // 每行一个block
    const int halfQ = q >> 1;  // 用位移替代除法

    if (row_idx < k) {
        // 只交换半行数据，避免重复操作
        for (int swap_pos = 0; swap_pos < halfQ; ++swap_pos) {
            const int front_idx = row_idx * q + swap_pos;
            const int back_idx = front_idx + halfQ;

            // 执行交换操作
            cuFloatComplex tmp = data[front_idx];
            data[front_idx] = data[back_idx];
            data[back_idx] = tmp;

            // 计算模值（使用快速近似计算）
            abs_result[front_idx] = sqrtf(data[front_idx].x * data[front_idx].x + data[front_idx].y * data[front_idx].y);
            abs_result[back_idx] = sqrtf(data[back_idx].x * data[back_idx].x + data[back_idx].y * data[back_idx].y);
        }
    }
}

__global__ void fftShiftKernel2d(cuFloatComplex* data,  int q, int k) {
    const int row_idx = blockIdx.x * blockDim.x + threadIdx.x;  // 每行一个block
    const int halfQ = q >> 1;  // 用位移替代除法

    if (row_idx < k) {
        // 只交换半行数据，避免重复操作
        for (int swap_pos = 0; swap_pos < halfQ; ++swap_pos) {
            const int front_idx = row_idx * q + swap_pos;
            const int back_idx = front_idx + halfQ;

            // 执行交换操作
            cuFloatComplex tmp = data[front_idx];
            data[front_idx] = data[back_idx];
            data[back_idx] = tmp;

            // // 计算模值（使用快速近似计算）
            // abs_result[front_idx] = sqrtf(data[front_idx].x * data[front_idx].x + data[front_idx].y * data[front_idx].y);
            // abs_result[back_idx] = sqrtf(data[back_idx].x * data[back_idx].x + data[back_idx].y * data[back_idx].y);
        }
    }
}

// ---------------------- 精度转换内核 ----------------------
__global__ void convertHalfToFloat(__half* in, cuFloatComplex* out, int n) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx < n) {
        // 读取实部和虚部（连续两个 __half）
        __half real = in[2 * idx];
        __half imag = in[2 * idx + 1];
        // 转换为 float
        out[idx].x = __half2float(real);
        out[idx].y = __half2float(imag);

        out[idx].x = 1.0;
    }
}

// 高效转换内核（向量化，零额外内存分配）
__global__ void convertHalfToFloat_Optimized(__half* in, cuFloatComplex* out, int n) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx < n) {
        // 一次加载 2 个 __half（实部和虚部）
        __half2 val = *reinterpret_cast<__half2*>(&in[2 * idx]);
        // 转换为 float2
        float2 f_val = __half22float2(val);
        // 写入 cuFloatComplex
        out[idx] = make_cuFloatComplex(f_val.x, f_val.y);
    }
}

__global__ void ConvertHalfToFloatComplex(__half* input, cuFloatComplex* output, int numElements)
{
    const int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx < numElements) {
        const half2 h2 = *reinterpret_cast<half2*>(&input[2 * idx]);
        const float2 f2 = __half22float2(h2);
        output[idx] = make_cuFloatComplex(f2.x, f2.y);
    }
}

void LaunchConvertKernel(
    __half* input,
    cuFloatComplex* output,
    int numElements,
    cudaStream_t stream
) {
    const int blockSize = 256;
    const int gridSize = (numElements + blockSize - 1) / blockSize;
    ConvertHalfToFloatComplex<<<gridSize, blockSize, 0, stream>>>(input, output, numElements);
}

// ---------------------- FFTHandler 修改 ----------------------
FFTHandler::FFTHandler(int Q, int SampleNumber) : Q(Q), SampleNumber(SampleNumber) {
    // 分配设备内存
    // 嵌入式设备：cudaHostAlloc(页锁定内存)
    cudaMalloc(&d_data_out_float, sizeof(cuFloatComplex) * Q * SampleNumber );
    cudaMalloc(&d_data_in_float, sizeof(cuFloatComplex) * Q * SampleNumber );


    // 创建FFT计划
    cudaStreamCreate(&stream1);
    cudaStreamCreate(&stream2);

    cufftPlan1d(&plan1,  Q, CUFFT_C2C, SampleNumber); // batch=1
    cufftPlan1d(&plan2, Q, CUFFT_C2C, SampleNumber); // batch=1


    cufftPlan1d(&plan, Q, CUFFT_C2C, SampleNumber);

    // cufftSetStream(plan1, stream1);
    // cufftSetStream(plan2, stream2);
}

FFTHandler::~FFTHandler() {
    // 释放设备内存
    cudaFree(d_data_out_float);
    cudaFree(d_data_in_float);


    // 释放FFT计划
    cufftDestroy(plan);
    cudaStreamSynchronize(stream1);
    cudaStreamSynchronize(stream2);
    cufftDestroy(plan1);
    cufftDestroy(plan2);

    cudaStreamDestroy(stream1);
    cudaStreamDestroy(stream2);

}
// 执行函数修改（核心修改部分）
cuFloatComplex* FFTHandler::execute(__half* d_data_in, cudaStream_t stream) {
    // 转换半精度到单精度（使用CUDA内核）
    dim3 block(BLOCK_SIZE);
    dim3 grid((SampleNumber + BLOCK_SIZE - 1) / BLOCK_SIZE);
    convertHalfToFloat_Optimized<<<grid, block, 0, stream>>>(d_data_in, d_data_in_float, Q * SampleNumber);
    // convertHalfToFloat<<<grid, block, 0, stream>>>(d_data_in, d_data_in_float, Q * SampleNumber);

    cufftSetStream(plan, stream);
    // 执行FFT
    cufftExecC2C(plan, d_data_in_float, d_data_out_float, CUFFT_FORWARD);

    return d_data_out_float;
}

cuFloatComplex* FFTHandler::execute(cuFloatComplex* d_data_in_float, cudaStream_t stream) {
    cufftSetStream(plan, stream);
    cufftExecC2C(plan, d_data_in_float, d_data_out_float, CUFFT_FORWARD);  // 直接计算
    return d_data_out_float;
}

void FFTHandler::execute(cuFloatComplex* d_data_in1,cuFloatComplex* d_data_in2) {

    cufftExecC2C(plan1, d_data_in1, d_data_in1, CUFFT_FORWARD);  // 直接计算
    cufftExecC2C(plan2,  d_data_in2, d_data_in2, CUFFT_FORWARD); // 在 stream2 中执行
}


// ---------------------- FFTShift2DHandler 修改 ----------------------
FFTShift2DHandler::FFTShift2DHandler(int Q, int SampleNumber) : Q(Q), SampleNumber(SampleNumber) {
    cudaStreamCreate(&stream1);
    cudaStreamCreate(&stream2);
    
    // 分配设备内存（使用默认设备）
    cudaMalloc(&d_data, sizeof(cuFloatComplex) * Q * SampleNumber);
    cudaMalloc(&d_data1, sizeof(cuFloatComplex) * Q * SampleNumber);

    cudaMalloc(&d_abs_result, sizeof(float) * Q * SampleNumber);
}

FFTShift2DHandler::~FFTShift2DHandler() {
    // 释放设备内存
    cudaStreamSynchronize(stream1);
    cudaStreamSynchronize(stream2);
    cudaStreamDestroy(stream1);
    cudaStreamDestroy(stream2);
    cudaFree(d_data);
    cudaFree(d_data1);

    cudaFree(d_abs_result);
}

float* FFTShift2DHandler::execute(cuFloatComplex* d_data_in, cudaStream_t stream) {
    // 如果输入数据与内部缓冲区不同，拷贝数据
    if (d_data_in != d_data) {
        cudaMemcpyAsync(d_data, d_data_in, sizeof(cuFloatComplex) * Q * SampleNumber, cudaMemcpyDeviceToDevice, stream);
    }

    // Set thread and block configuration for CUDA kernel
    dim3 block(BLOCK_SIZE);
    dim3 grid((SampleNumber + BLOCK_SIZE - 1) / BLOCK_SIZE);

    // Call the CUDA kernel to perform FFT shift
    fftShiftKernel2d<<<grid, block, 0, stream>>>(d_data, d_abs_result, Q, SampleNumber);

    return d_abs_result;
}

cuFloatComplex* FFTShift2DHandler::execute2(cuFloatComplex* d_data_in, cudaStream_t stream) {
    // 如果输入数据与内部缓冲区不同，拷贝数据
    if (d_data_in != d_data) {
        cudaMemcpyAsync(d_data, d_data_in, sizeof(cuFloatComplex) * Q * SampleNumber, cudaMemcpyDeviceToDevice, stream);
    }

    // Set thread and block configuration for CUDA kernel
    dim3 block(BLOCK_SIZE);
    dim3 grid((SampleNumber + BLOCK_SIZE - 1) / BLOCK_SIZE);

    // Call the CUDA kernel to perform FFT shift
    fftShiftKernel2d<<<grid, block, 0, stream>>>(d_data, Q, SampleNumber);

    return d_data;
}

void FFTShift2DHandler::execute(cuFloatComplex* d_data_in, cuFloatComplex* d_data_in1) {

    // Set thread and block configuration for CUDA kernel
    dim3 block(256);
    dim3 grid((SampleNumber + 256 - 1) / 256);

    // Call the CUDA kernel to perform FFT shift
    fftShiftKernel2d<<<grid, block, 0, stream1>>>(d_data_in, Q, SampleNumber);
    fftShiftKernel2d<<<grid, block, 0, stream2>>>(d_data_in1, Q, SampleNumber);

}

void FFTShift2DHandler::executeAndABS(cuFloatComplex* d_data_in, float* output,cuFloatComplex *d_data_in1,float* output1) {

    // Set thread and block configuration for CUDA kernel
    dim3 block(256);
    dim3 grid((SampleNumber + 256 - 1) / 256);

    // Call the CUDA kernel to perform FFT shift
    fftShiftKernel2d<<<grid, block, 0, stream1>>>(d_data_in, output,Q, SampleNumber);
    fftShiftKernel2d<<<grid, block, 0, stream2>>>(d_data_in1, output1,Q, SampleNumber);

}


// ---------------------- 可选：Tensor Core加速版本 ----------------------
// #if __CUDA_ARCH__ >= 800  // 仅限Ampere及以上架构
// __global__ void computeAbsTensorCore(const cuFloatComplex* input, __half* output, int total) {
//     const int idx = blockIdx.x * BLOCK_SIZE + threadIdx.x;  // 每个warp处理4个元素
//     if (idx >= total)
//         return;

//     // 使用WMMA指令加速计算
//     float2 vec = ((float2*) input)[idx];
//     float abs_val = sqrtf(vec.x * vec.x + vec.y * vec.y);
//     output[idx] = __float2half_rn(abs_val);
// }
// #endif

#include "test.h"
// ---------------------- 修改接口函数 ----------------------
void MTD_CUDA_SIM_2D_C_Style(__half* d_MFout, float* h_MTDabsout, int rows, int cols) {
    // 初始化处理器
    // FFTHandler fftHandler(rows, cols);
    // FFTShift2DHandler fftShift2Dhandler(rows, cols);
    static FFTHandler fftHandler(rows, cols);
    static FFTShift2DHandler fftShift2Dhandler(rows, cols);

    // 执行流水线（全部同步到同一个流）
    PROFILE_START(fft_fftshift);
    cuFloatComplex* fft_result = fftHandler.execute(d_MFout);
    float* d_abs_res = fftShift2Dhandler.execute(fft_result);

    // 同步并拷贝结果
    cudaError_t err = cudaMemcpyAsync(h_MTDabsout, d_abs_res, sizeof(float) * rows * cols, cudaMemcpyDeviceToHost);
    if (err != cudaSuccess) {
        std::cout << "寄" << std::endl;
    }
    PROFILE_END(fft_fftshift, "FFT_FFTSHIFT TIME");
}

void MTD_CUDA_SIM_2D_C_Style(cuFloatComplex* d_SVDout, float* h_MTDabsout, int rows, int cols) {
    // 初始化处理器
    static FFTHandler fftHandler(rows, cols);
    static FFTShift2DHandler fftShift2Dhandler(rows, cols);

    // 执行流水线（全部同步到同一个流）
    cuFloatComplex* fft_result = fftHandler.execute(d_SVDout);
    float* d_abs_res = fftShift2Dhandler.execute(fft_result);

    // 同步并拷贝结果
    cudaError_t err = cudaMemcpyAsync(h_MTDabsout, d_abs_res, sizeof(float) * rows * cols, cudaMemcpyDeviceToHost);
    if (err != cudaSuccess) {
        std::cout << "寄" << std::endl;
    }
}

void MTD_CUDA_SIM_2D_C_Style(cuFloatComplex* d_SVDout, cuFloatComplex* d_MTDout, int rows, int cols) {
    // 初始化处理器
    FFTHandler fftHandler(rows, cols);
    FFTShift2DHandler fftShift2Dhandler(rows, cols);

    // 执行流水线（全部同步到同一个流）
    cuFloatComplex* fft_result = fftHandler.execute(d_SVDout);
    cuFloatComplex* fftshift_result = fftShift2Dhandler.execute2(fft_result);

    // 如果输入数据与内部缓冲区不同，拷贝数据
    if (d_MTDout != fftshift_result) {
        cudaMemcpyAsync(d_MTDout, fftshift_result, sizeof(cuFloatComplex) * rows * cols, cudaMemcpyDeviceToDevice);
    }

}