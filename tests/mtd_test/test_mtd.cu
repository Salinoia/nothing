#include <cmath>
#include <vector>

#include "test.h"
#include "utils.h"

void testFFTAndShift(int Q, int K) {
    // 1. 准备测试数据 (简单正弦波模式)
    std::cout << Q << '*' << K << "矩阵测试时间：" << std::endl;
    PROFILE_START(preparation);
    std::vector<__half> h_input(2 * Q * K);  // 复数: 实部+虚部交错存储
    for (int i = 0; i < K; ++i) {
        for (int j = 0; j < Q; ++j) {
            float val = sinf(2.0f * M_PI * j / Q);  // 实部
            h_input[2 * (i * Q + j)] = __float2half_rn(val);
            h_input[2 * (i * Q + j) + 1] = __float2half_rn(0.0f);  // 虚部
        }
    }
    PROFILE_END(preparation, "Preparation Time");

    // 2. 分配设备内存并拷贝数据
    PROFILE_START(allocate);
    __half* d_input;
    float* d_abs_result;
    CHECK_CUDA(cudaMalloc(&d_input, sizeof(__half) * 2 * Q * K));
    CHECK_CUDA(cudaMalloc(&d_abs_result, sizeof(float) * Q * K));
    CHECK_CUDA(cudaMemcpy(d_input, h_input.data(), sizeof(__half) * 2 * Q * K, cudaMemcpyHostToDevice));
    PROFILE_END(allocate, "GPU Allocation Time");
    // 3. 调用处理函数
    PROFILE_START(mtd);
    MTD_CUDA_SIM_2D_C_Style(d_input, d_abs_result, Q, K);
    PROFILE_END(mtd, "MTD Time");

    // 4. 回传结果验证
    std::vector<float> h_result(Q * K);
    CHECK_CUDA(cudaMemcpy(h_result.data(), d_abs_result, sizeof(float) * Q * K, cudaMemcpyDeviceToHost));

    // 5. 简单验证 (检查峰值位置是否正确)
    int peak_pos = Q / 2;  // FFTShift后峰值应该在中间
    float max_val = 0.0f;
    int max_idx = 0;
    for (int i = 0; i < Q * K; ++i) {
        if (h_result[i] > max_val) {
            max_val = h_result[i];
            max_idx = i % Q;
        }
    }

    std::cout << "Test " << Q << "x" << K << ": ";
    if (abs(max_idx - peak_pos) <= 1) {  // 允许1个位置的误差
        std::cout << "PASSED (Peak at " << max_idx << ", expected near " << peak_pos << ")" << std::endl;
    } else {
        std::cout << "FAILED (Peak at " << max_idx << ", expected near " << peak_pos << ")" << std::endl;
    }

    // 6. 清理
    CHECK_CUDA(cudaFree(d_input));
    CHECK_CUDA(cudaFree(d_abs_result));
}

int main() {
    // 测试不同尺寸
    testFFTAndShift(256, 100);  // 常规大小
    // testFFTAndShift(128, 50);  // 较小尺寸
    // testFFTAndShift(1500, 800);  // 较大尺寸
    // testFFTAndShift(127, 33);  // 奇数尺寸
    std::cout << "----------------------------------------------------------------" << std::endl;
    for (int i = 0; i < 10; i++){
        testFFTAndShift(2048, 256);
    }

    return 0;
}
