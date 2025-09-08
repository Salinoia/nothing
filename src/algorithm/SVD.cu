#include <cublas_v2.h>
#include <cuda_runtime.h>
#include <cusolverDn.h>

#include <cassert>
#include <cmath>
#include <iomanip>
#include <stdexcept>

#include "test.h"
#include "utils.h"

void printFullMatrix(const std::vector<cuFloatComplex>& matrix, int rows, int cols, const std::string& title) {
    std::cout << "\n" << title << " (列主序 " << rows << "x" << cols << "):" << std::endl;
    std::cout << "[";
    for (int j = 0; j < cols; ++j) {
        if (j > 0)
            std::cout << " ";
        for (int i = 0; i < rows; ++i) {
            cuFloatComplex val = matrix[i + j * rows];
            std::cout << std::fixed << std::setprecision(4) << "(" << val.x << (val.y >= 0 ? "+" : "") << val.y << "i)";
            if (i < rows - 1)
                std::cout << ",";
        }
        if (j < cols - 1)
            std::cout << ";\n";
    }
    std::cout << "]" << std::endl;
}
// 从设备拷贝数据到主机并打印
void printDeviceMatrix(cuFloatComplex* d_matrix, int rows, int cols, const std::string& title) {
    std::vector<cuFloatComplex> h_matrix(rows * cols);
    cudaMemcpy(h_matrix.data(), d_matrix, rows * cols * sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
    printFullMatrix(h_matrix, rows, cols, title);
    return;
}


__global__ void compute_pc_kernel(const cuFloatComplex* U, const cuFloatComplex* Vt, cuFloatComplex* Pc, int L, int N) {
    int row = blockIdx.x * blockDim.x + threadIdx.x;
    int col = blockIdx.y * blockDim.y + threadIdx.y;

    if (row < L && col < L) {
        cuFloatComplex sum = make_cuFloatComplex(0.0f, 0.0f);
        for (int i = 0; i < N; ++i) {
            cuFloatComplex u = U[row + i * L];
            cuFloatComplex v = Vt[i + col * L];  // Vt is already transposed
            sum = cuCaddf(sum, cuCmulf(u, v));
        }
        Pc[row + col * L] = sum;
    }
}

__global__ void compute_p_kernel(cuFloatComplex* P, const cuFloatComplex* PcPcH, int L) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx < L * L) {
        int row = idx % L;
        int col = idx / L;
        cuFloatComplex I_val = (row == col) ? make_cuFloatComplex(1.0f, 0.0f) : make_cuFloatComplex(0.0f, 0.0f);
        P[idx] = cuCsubf(I_val, PcPcH[idx]);
    }
}

/**
 * @brief CUDA 核函数：构造对角矩阵 Σ
 * @param d_Sigma 输出的奇异值矩阵（复数形式）
 * @param d_S 输入的奇异值数组（实数）
 * @param n 矩阵维度（rank + oversampling）
 */
__global__ void setupSigmaMatrix(cuFloatComplex* d_Sigma, const float* d_S, int n) {
    // 计算全局索引
    int row = blockIdx.y * blockDim.y + threadIdx.y;
    int col = blockIdx.x * blockDim.x + threadIdx.x;

    if (row < n && col < n) {
        if (row == col) {
            // 对角线元素：奇异值（实数 -> 复数）
            d_Sigma[row * n + col] = make_cuFloatComplex(d_S[row], 0.0f);
        } else {
            // 非对角线元素：0
            d_Sigma[row * n + col] = make_cuFloatComplex(0.0f, 0.0f);
        }
    }
}

void svd_denoise(cuFloatComplex* d_in, cuFloatComplex* d_out, int rows, int cols, int N) {
    // 检查输入
    if (rows <= 0 || cols <= 0) {
        throw std::runtime_error("Invalid matrix dimensions");
    }

    // 初始化CUDA
    cusolverDnHandle_t cusolverH;
    cublasHandle_t cublasH;
    cusolverDnCreate(&cusolverH);
    cublasCreate(&cublasH);

    // 分配设备内存
    cuFloatComplex *d_Y, *d_Rc, *d_U, *d_Vt, *d_Pc, *d_P, *d_PcPcH;
    float* d_S;
    cudaMalloc(&d_Y, rows * cols * sizeof(cuFloatComplex));
    cudaMalloc(&d_Rc, rows * rows * sizeof(cuFloatComplex));
    cudaMalloc(&d_U, rows * rows * sizeof(cuFloatComplex));
    cudaMalloc(&d_Vt, rows * rows * sizeof(cuFloatComplex));
    cudaMalloc(&d_S, rows * sizeof(float));
    cudaMalloc(&d_Pc, rows * rows * sizeof(cuFloatComplex));
    cudaMalloc(&d_P, rows * rows * sizeof(cuFloatComplex));
    cudaMalloc(&d_PcPcH, rows * rows * sizeof(cuFloatComplex));

    // 拷贝数据到设备
    cudaMemcpy(d_Y, d_in, rows * cols * sizeof(cuFloatComplex), cudaMemcpyHostToDevice);

    // 1. 计算Rc = Y*Y'
    cuFloatComplex alpha = make_cuFloatComplex(1.0f, 0.0f);
    cuFloatComplex beta = make_cuFloatComplex(0.0f, 0.0f);
    cublasCgemm(cublasH, CUBLAS_OP_N, CUBLAS_OP_C, rows, rows, cols, &alpha, d_Y, rows, d_Y, rows, &beta, d_Rc, rows);

    PROFILE_START(cublasCgemm);
    // 2. 对Rc进行SVD
    int lwork;
    cusolverDnCgesvd_bufferSize(cusolverH, rows, rows, &lwork);
    cuFloatComplex* d_work;
    cudaMalloc(&d_work, lwork * sizeof(cuFloatComplex));

    int* devInfo;
    cudaMalloc(&devInfo, sizeof(int));
    cusolverDnCgesvd(cusolverH, 'A', 'A', rows, rows, d_Rc, rows, d_S, d_U, rows, d_Vt, rows, d_work, lwork, NULL, devInfo);

    PROFILE_END(cublasCgemm, "cublasCgemm Time");
    // 3. 计算Pc = U(:,1:N)*Vt(1:N,:)
    dim3 block(16, 16);
    dim3 grid((rows + 15) / 16, (rows + 15) / 16);
    compute_pc_kernel<<<grid, block>>>(d_U, d_Vt, d_Pc, rows, N);

    // 4. 计算PcPcH = Pc * Pc^H
    cublasCgemm(cublasH, CUBLAS_OP_N, CUBLAS_OP_C, rows, rows, rows, &alpha, d_Pc, rows, d_Pc, rows, &beta, d_PcPcH, rows);
    // 5. 计算P = I - PcPc^H
    compute_p_kernel<<<(rows * rows + 255) / 256, 256>>>(d_P, d_PcPcH, rows);

    // 6. 计算X = P*Y
    cublasCgemm(cublasH, CUBLAS_OP_N, CUBLAS_OP_N, rows, cols, rows, &alpha, d_P, rows, d_Y, rows, &beta, d_out, rows);

    // // 拷贝结果回主机
    // std::vector<cuFloatComplex> X(rows * cols);
    // cudaMemcpy(X.data(), d_out, rows * cols * sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
    // printFullMatrix(X, rows, cols, "Denoised X matrix");

    // 释放资源
    cudaFree(d_work);
    cudaFree(devInfo);
    cudaFree(d_Y);
    cudaFree(d_Rc);
    cudaFree(d_U);
    cudaFree(d_Vt);
    cudaFree(d_S);
    cudaFree(d_Pc);
    cudaFree(d_P);
    cudaFree(d_PcPcH);
    cublasDestroy(cublasH);
    cusolverDnDestroy(cusolverH);
}