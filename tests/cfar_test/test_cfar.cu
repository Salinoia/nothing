#include "utils.h"
#include "test.h"
int main() {
    cudaFree(0);
    PROFILE_START(cfar);
    // 矩阵尺寸
    const int rows = 500;
    const int cols = 800 *3;
    const int num_elements = rows * cols;

    // 配置 CFAR 参数（可自行调整）
    int guard_rows = 15, guard_cols = 5;
    int train_rows = 15, train_cols = 10;
    // float threshold_scale = 1.4f;
    float pfa = pow(10.0f, -6.5f);
    float threshold_scale = (pow(pfa, -1.0f / 10920.0f) - 1.0f) * 10920.0f;

    // 分配主机和设备内存
    cuFloatComplex* h_in = (cuFloatComplex*) malloc(num_elements * sizeof(cuFloatComplex));
    cuFloatComplex* h_out = (cuFloatComplex*) malloc(num_elements * sizeof(cuFloatComplex));
    cuFloatComplex* d_in;
    cuFloatComplex* d_out;
    cudaMalloc((void**) &d_in, num_elements * sizeof(cuFloatComplex));
    cudaMalloc((void**) &d_out, num_elements * sizeof(cuFloatComplex));

    // 初始化输入数据：随机赋值，并在中心插入一个明显的目标
    for (int i = 0; i < num_elements; i++) {
        float r = (float) rand() / RAND_MAX;
        float im = (float) rand() / RAND_MAX;
        h_in[i] = make_cuFloatComplex(r, im);
    }
    // 中心位置放大以模拟目标
    int target_row = rows / 2;
    int target_col = cols / 2;
    h_in[target_row * cols + target_col] = make_cuFloatComplex(10.0f, 10.0f);

    // 拷贝数据到设备
    cudaMemcpy(d_in, h_in, num_elements * sizeof(cuFloatComplex), cudaMemcpyHostToDevice);

    // 使用 cudaEvent 计时
    cudaEvent_t start, stop;
    cudaEventCreate(&start);
    cudaEventCreate(&stop);

    cudaEventRecord(start);
    // 调用 CFAR 内核
    launch_ca_cfar(d_in, d_out, rows, cols, guard_rows, guard_cols, train_rows, train_cols, threshold_scale);
    cudaEventRecord(stop);
    cudaEventSynchronize(stop);

    float milliseconds = 0.0f;
    cudaEventElapsedTime(&milliseconds, start, stop);

    // 将结果从设备拷贝回主机
    cudaMemcpy(h_out, d_out, num_elements * sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);

    // 统计检测到的目标数量（输出非0的点）
    int detected_count = 0;
    for (int i = 0; i < num_elements; i++) {
        if (fabs(h_out[i].x) > 0.0f || fabs(h_out[i].y) > 0.0f) {
            detected_count++;
            std::cout << i << std::endl;
        }
    }

    printf("CFAR kernel execution time: %f ms\n", milliseconds);
    printf("Detected target count: %d\n", detected_count);
    printf("Center target output: (%f, %f)\n", h_out[target_row * cols + target_col].x, h_out[target_row * cols + target_col].y);

    // 释放资源
    free(h_in);
    free(h_out);
    cudaFree(d_in);
    cudaFree(d_out);
    cudaEventDestroy(start);
    cudaEventDestroy(stop);

    PROFILE_END(cfar, "CFAR Time");

    return 0;
}
