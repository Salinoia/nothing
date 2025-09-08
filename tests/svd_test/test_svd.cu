#include <cublas_v2.h>
#include <cusolverDn.h>

#include <fstream>

#include "test.h"
#include "utils.h"

// 定义两个二进制文件的路径
const std::string output0Path = "/home/salinoia/Temp/radar_test/tests/frame_parser_test/output0.bin";

#include "test.h"
int main() {
    // 定义数据长度为50MB（以16bit为单位计算）
    constexpr size_t data_16bitlen = 50 * 1024 * 1024 / 2;

    // 打印文件路径信息
    std::cout << "output0.bin 路径: " << output0Path << std::endl;

    // 创建两个数据处理器结构体
    Modified_DataStruct process_data0;

    // 分配缓冲区内存（每个缓冲区大小 = 数据长度 * 2字节）
    char* ptr0 = new char[data_16bitlen * 2];

    // 读取两个二进制文件
    readBinaryFile(output0Path, data_16bitlen, ptr0, true);

    // 解析帧数据
    PROFILE_START(frame_parser);
    frameParser_C_Style(ptr0, data_16bitlen, &process_data0);
    PROFILE_END(frame_parser, "Frame Parser Time");

    int numElements = MY_ROWS * 3 * PROCESS_SIZE;
    std::vector<__half> h_MFout;
    h_MFout.resize(numElements * 2);
    h_MFout.assign(process_data0.pri_data_sum_flat.begin(), process_data0.pri_data_sum_flat.end());
    __half* d_MFout;
    cuFloatComplex* d_MFout_Float;
    CHECK_CUDA(cudaMalloc(&d_MFout, sizeof(__half) * numElements * 2));
    CHECK_CUDA(cudaMalloc(&d_MFout_Float, sizeof(cuFloatComplex) * numElements));
    CHECK_CUDA(cudaMemcpy(d_MFout, h_MFout.data(), sizeof(__half) * numElements * 2, cudaMemcpyHostToDevice));
    const int block = 256;
    const int grid = (numElements * 2 + block - 1) / block;
    convertHalfToFloat_Optimized<<<block, grid, 0>>>(d_MFout, d_MFout_Float, numElements);


    cuFloatComplex* d_SVDout;
    CHECK_CUDA(cudaMalloc(&d_SVDout, sizeof(cuFloatComplex) * numElements));
    PROFILE_START(svd);
    svd_denoise(d_MFout_Float, d_SVDout, MY_ROWS, 3 * PROCESS_SIZE, 1);
    std::cout << &d_SVDout << std::endl;
    std::vector<cuFloatComplex> h_SVDout(numElements);
    cudaMemcpy(h_SVDout.data(), d_SVDout, sizeof(cuFloatComplex) * numElements, cudaMemcpyDeviceToHost);
    PROFILE_END(svd, "SVD Time");
    std::vector<float> h_MTDabsout;
    h_MTDabsout.resize(numElements);
    PROFILE_START(mtd);
    MTD_CUDA_SIM_2D_C_Style(d_SVDout, h_MTDabsout.data(), MY_ROWS, 3 * PROCESS_SIZE);
    PROFILE_END(mtd, "MTD Time");

    delete[] ptr0;
    return 0;
}
