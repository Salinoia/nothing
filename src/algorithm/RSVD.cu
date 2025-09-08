#include <cuComplex.h>
#include <cublas_v2.h>
#include <cuda_runtime.h>
#include <cusolverDn.h>

#include <fstream>
#include <iostream>
#include <vector>

#include "utils.h"

void read_matlab_bin(const char* filename, std::vector<cuFloatComplex>& data, int rows, int cols) {
    std::ifstream in(filename, std::ios::binary);
    if (!in) {
        std::cerr << "Error: Cannot open file " << filename << std::endl;
        exit(1);
    }

    // 此段代码为极为常见的文件读取检测方式，，主要用于校验二进制文件
    // 通过seekg移动指针位置，tellg返回当前指针位置，高效判断读取字节数是否符合预期
    // 计算预期文件大小（复数数量 x 2个float）
    const size_t expected_size = 2 * rows * cols * sizeof(float);
    in.seekg(0, std::ios::end);
    size_t actual_size = in.tellg();
    in.seekg(0, std::ios::beg);

    if (actual_size != expected_size) {
        std::cerr << "Error: File size mismatch. Expected " << expected_size << " bytes, got " << actual_size << " bytes." << std::endl;
        exit(1);
    }

    // 读取交替存储的实部虚部数据
    std::vector<float> interleaved_data(2 * rows * cols);
    in.read(reinterpret_cast<char*>(interleaved_data.data()), actual_size);

    // 重建复数数组（关键修正点）
    data.resize(rows * cols);
    for (int i = 0; i < rows * cols; ++i) {
        data[i] = make_cuFloatComplex(interleaved_data[2 * i], interleaved_data[2 * i + 1]);
    }

    // 验证输出
    std::cout << "First 3 elements (MATLAB compatible):\n";
    for (int i = 0; i < 3; ++i) {
        printf("[%d] (%.6f, %.6f)\n", i, data[i].x, data[i].y);
    }
}

void write_matlab_bin(const char* filename, const std::vector<cuFloatComplex>& data, int rows, int cols) {
    // 验证数据大小
    if (data.size() != rows * cols) {
        std::cerr << "Error: Data size does not match dimensions. "
                  << "Expected " << rows * cols << " elements, got " << data.size() << std::endl;
        exit(1);
    }

    // 打开文件
    std::ofstream out(filename, std::ios::binary | std::ios::trunc);
    if (!out.is_open()) {
        std::cerr << "Error: Cannot create output file: " << filename << std::endl;
        exit(1);
    }

    // 关键修改：按照MATLAB格式（实部虚部交替）写入
    std::vector<float> interleaved(2 * data.size());
    for (size_t i = 0; i < data.size(); ++i) {
        interleaved[2 * i] = data[i].x;  // 实部
        interleaved[2 * i + 1] = data[i].y;  // 虚部
    }

    out.write(reinterpret_cast<const char*>(interleaved.data()), interleaved.size() * sizeof(float));

    // 检查写入状态
    if (!out.good()) {
        std::cerr << "Error: Failed during file writing!" << std::endl;
        exit(1);
    }
    out.close();
}

// 打印复数矩阵（列主序）
void printMatrix(const char* name, const cuFloatComplex* h_mat, int rows, int cols) {
    std::cout << name << " (" << rows << "x" << cols << "):\n";
    for (int r = 0; r < rows; ++r) {
        for (int c = 0; c < cols; ++c) {
            cuFloatComplex val = h_mat[r + c * rows];
            printf("(%.6f%+.6fi)\t", val.x, val.y);
        }
        std::cout << "\n";
    }
    std::cout << "\n";
}

// 核函数：创建单位矩阵（列主序）
__global__ void setIdentity(cuFloatComplex* mat, int size) {
    int row = blockIdx.y * blockDim.y + threadIdx.y;
    int col = blockIdx.x * blockDim.x + threadIdx.x;
    if (row < size && col < size) {
        mat[row + col * size] = make_cuFloatComplex((row == col) ? 1.0f : 0.0f, 0.0f);
    }
}

void rsvd_bintest(
    const std::vector<cuFloatComplex>& h_Y,  // 输入矩阵 (m x n)
    int m, int n,  // 矩阵维度
    int N, int k, int p,  // rSVD参数
    int niters  // 幂迭代次数
) {
    // 初始化 CUDA 
    cusolverDnHandle_t cusolverH = nullptr;
    cublasHandle_t cublasH = nullptr;
    cudaStream_t stream = nullptr;
    cusolverDnParams_t params = nullptr;

    cusolverDnCreate(&cusolverH);
    cusolverDnCreateParams(&params);
    cublasCreate(&cublasH);
    cudaStreamCreate(&stream);
    cusolverDnSetStream(cusolverH, stream);
    cublasSetStream(cublasH, stream);

    // 1. 打印输入矩阵
    printMatrix("Input Y", h_Y.data(), m, n);

    // 2. 计算 Rc = Y*Y'（m x m）
    cuFloatComplex *d_Y, *d_Rc;
    cudaMalloc(&d_Y, m * n * sizeof(cuFloatComplex));
    cudaMalloc(&d_Rc, m * m * sizeof(cuFloatComplex));
    cudaMemcpy(d_Y, h_Y.data(), m * n * sizeof(cuFloatComplex), cudaMemcpyHostToDevice);

    cuFloatComplex alpha = make_cuFloatComplex(1.0f, 0.0f);
    cuFloatComplex beta = make_cuFloatComplex(0.0f, 0.0f);
    cublasCgemm(cublasH, CUBLAS_OP_N, CUBLAS_OP_C, m, m, n, &alpha, d_Y, m, d_Y, m, &beta, d_Rc, m);

    std::vector<cuFloatComplex> h_Rc(m * m);
    cudaMemcpy(h_Rc.data(), d_Rc, m * m * sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
    printMatrix("Rc = Y*Y'", h_Rc.data(), m, m);

    // 3. 执行rSVD分解
    cuFloatComplex *d_U, *d_Vt;
    float* d_S;
    cudaMalloc(&d_U, m * k * sizeof(cuFloatComplex));
    cudaMalloc(&d_Vt, k * m * sizeof(cuFloatComplex));
    cudaMalloc(&d_S, k * sizeof(float));

    size_t d_ws_size, h_ws_size;
    // cusolverDnXgesvdr_bufferSize(cusolverH, params, 'S', 'S', m, m, k, p, niters, CUDA_C_32F, d_Rc, m, CUDA_R_32F, d_S, CUDA_C_32F, d_U, m, CUDA_C_32F, d_Vt, m, CUDA_C_32F, &d_ws_size, &h_ws_size);

    void* d_work;
    cudaMalloc(&d_work, d_ws_size);
    void* h_work = malloc(h_ws_size);
    int* d_info;
    cudaMalloc(&d_info, sizeof(int));

    // cusolverDnXgesvdr(
    //     cusolverH, params, 'S', 'S', m, m, k, p, niters, CUDA_C_32F, d_Rc, m, CUDA_R_32F, d_S, CUDA_C_32F, d_U, m, CUDA_C_32F, d_Vt, m, CUDA_C_32F, d_work, d_ws_size, h_work, h_ws_size, d_info);

    // 打印SVD结果
    std::vector<cuFloatComplex> h_U(m * k), h_Vt(k * m);  // Vt现在是k x n
    std::vector<float> h_S(k);
    cudaMemcpy(h_U.data(), d_U, m * k * sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
    cudaMemcpy(h_Vt.data(), d_Vt, k * m * sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
    cudaMemcpy(h_S.data(), d_S, k * sizeof(float), cudaMemcpyDeviceToHost);

    printMatrix("U", h_U.data(), m, k);
    std::cout << "Singular Values:\n";
    for (int i = 0; i < k; ++i)
        printf("%.8f ", h_S[i]);
    std::cout << "\n\n";
    printMatrix("Vt (k x m)", h_Vt.data(), m, k);

    cuFloatComplex* d_Vh;
    cudaMalloc(&d_Vh, k * m * sizeof(cuFloatComplex));
    // 2. 使用 cublasCgeam 进行共轭转置（V^H = conj(V)^T）

    cublasCgeam(
        cublasH,
        CUBLAS_OP_C,  // 共轭转置 (conj-transpose)
        CUBLAS_OP_N,  // 不转置
        k,  // V^H 的行数
        m,  // V^H 的列数
        &alpha,  // alpha = 1
        d_Vt,  // 输入的 V (m×k)
        m,  // lda = V 的 leading dimension
        &beta,  // beta = 0
        NULL,  // 不使用的矩阵
        k,  // ldb (不适用)
        d_Vh,  // 输出的 V^H (k×m)
        k  // ldc = V^H 的 leading dimension
    );

    // 4. 计算 Pc = sum(U(:,1:N)*V(:,1:N)')（m x m）
    cuFloatComplex* d_Pc;
    cudaMalloc(&d_Pc, m * m * sizeof(cuFloatComplex));
    cudaMemset(d_Pc, 0, m * m * sizeof(cuFloatComplex));

    for (int i = 0; i < N; ++i) {
        // U的第i列 (m x 1) 与 Vt的第i行 (1 x n) 的外积（需要调整内存访问）
        cublasCgeru(
            cublasH, m, m, &alpha, d_U + i * m, 1,  // U的第i列
            d_Vh + i * k, k,  // Vt的第i行（跨度为k）
            d_Pc, m);
    }

    std::vector<cuFloatComplex> h_Pc(m * m);
    cudaMemcpy(h_Pc.data(), d_Pc, m * m * sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
    printMatrix("Pc = sum(U(:,i)*Vt(i,:))", h_Pc.data(), m, m);

    // 5. 计算 P = I - Pc*Pc'（m x m）
    cuFloatComplex *d_P, *d_I;
    cudaMalloc(&d_P, m * m * sizeof(cuFloatComplex));
    cudaMalloc(&d_I, m * m * sizeof(cuFloatComplex));

    // 计算 Pc*Pc'
    cublasCgemm(cublasH, CUBLAS_OP_N, CUBLAS_OP_C, m, m, m, &alpha, d_Pc, m, d_Pc, m, &beta, d_P, m);
    cudaError_t err = cudaGetLastError();
    if (err != cudaSuccess) {
        std::cout << "rsvd-CUDA kernel launch error:" << cudaGetErrorString(err) << std::endl;
    }

    // 创建单位矩阵
    dim3 block(16, 16);
    dim3 grid((m + 15) / 16, (m + 15) / 16);
    setIdentity<<<grid, block>>>(d_I, m);

    // P = I - Pc*Pc'
    cuFloatComplex neg_alpha = make_cuFloatComplex(-1.0f, 0.0f);
    cublasCaxpy(cublasH, m * m, &neg_alpha, d_P, 1, d_I, 1);

    std::vector<cuFloatComplex> h_P(m * m);
    cudaMemcpy(h_P.data(), d_I, m * m * sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
    printMatrix("P = I - Pc*Pc'", h_P.data(), m, m);

    // 6. 计算 X = P*Y（m x n）
    std::vector<cuFloatComplex> h_X(m * n);
    cuFloatComplex* d_X;
    cudaMalloc(&d_X, m * n * sizeof(cuFloatComplex));
    cublasCgemm(cublasH, CUBLAS_OP_N, CUBLAS_OP_N, m, n, m, &alpha, d_I, m, d_Y, m, &beta, d_X, m);
    cudaMemcpy(h_X.data(), d_X, m * n * sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
    printMatrix("Final Result X", h_X.data(), m, n);
    write_matlab_bin("/home/ll1559058283/test2/output.bin", h_X, m, n);

    // 清理资源
    cudaFree(d_Y);
    cudaFree(d_Rc);
    cudaFree(d_U);
    cudaFree(d_Vt);
    cudaFree(d_S);
    cudaFree(d_Pc);
    cudaFree(d_P);
    cudaFree(d_X);
    cudaFree(d_I);
    cudaFree(d_work);
    free(h_work);
    cudaFree(d_info);
    cusolverDnDestroy(cusolverH);
    cublasDestroy(cublasH);
    cudaStreamDestroy(stream);
}

#include "test.h"
/**
 * @brief 使用随机化SVD（Randomized SVD）方法对复矩阵进行低秩分解，适用于去噪或数据压缩（如杂波抑制）
 * @param d_in  设备端输入指针，指向待分解的复矩阵数据（大小为 m×n，按行优先存储）
 * @param d_out 设备端输出指针，用于存储分解后的结果。
 * @param m     输入矩阵的行数（原始信号维度，如距离单元数）
 * @param n     输入矩阵的列数（原始信号维度，如多普勒单元数）
 * @param N     原始信号的采样点数（可选参数，可能用于内部计算或校验）
 * @param k     目标秩（期望保留的主成分数量，k ≪ min(m, n)）
 * @param p     随机投影的过采样量（通常为5~10，用于提高数值稳定性）
 * @param niters 正交化迭代次数（如Power Iteration次数，默认为0或1，可提升小奇异值的精度）
 *
 * @note
 * 1. 函数假设输入矩阵在GPU设备内存中（d_in），输出结果直接写入设备内存（d_out）
 * 2. 随机化SVD通过随机投影近似计算奇异值分解，适合大规模矩阵的快速低秩近似
 * 3. 参数选择建议：
 *    - k: 根据实际需求设定（如保留能量占比≥95%）
 *    - p: 过采样量越大，精度越高但计算量增加（常用k+p ≤ min(m,n)）
 *    - niters: 对小奇异值敏感的场景可设为1~2
 * 4. 调用前需确保GPU内存已正确分配，且m/n/k等参数合法
 */

void de_clutter_rsvd(cuFloatComplex* d_in, cuFloatComplex* d_out, int m, int n, int N, int k, int p, int niters) {
    // 初始化 CUDA 
    cusolverDnHandle_t cusolverH = nullptr;
    cublasHandle_t cublasH = nullptr;
    cudaStream_t stream = nullptr;
    cusolverDnParams_t params = nullptr;

    cusolverDnCreate(&cusolverH);
    cusolverDnCreateParams(&params);
    cublasCreate(&cublasH);
    cudaStreamCreate(&stream);
    cusolverDnSetStream(cusolverH, stream);
    cublasSetStream(cublasH, stream);

    // 统一分配CUDA内存
    cuFloatComplex* d_fc;
    cudaMalloc(&d_fc, sizeof(cuFloatComplex) * (4 * m * m + 3 * m * k));
    cuFloatComplex* d_Rc = d_fc;
    cuFloatComplex* d_U = d_Rc + m * m;
    cuFloatComplex* d_Vt = d_U + m * k;
    cuFloatComplex* d_Vh = d_Vt + k * m;
    cuFloatComplex* d_Pc = d_Vh + k * m;
    cudaMemset(d_Pc, 0, m * m * sizeof(cuFloatComplex));
    cuFloatComplex* d_P = d_Pc + m * m;
    cuFloatComplex* d_I = d_P + m * m;



    // 1. 计算 Rc = Y*Y'（m x m）
    cuFloatComplex alpha = make_cuFloatComplex(1.0f, 0.0f);
    cuFloatComplex beta = make_cuFloatComplex(0.0f, 0.0f);
    cublasCgemm(cublasH, CUBLAS_OP_N, CUBLAS_OP_C, m, m, n, &alpha, d_in, m, d_in, m, &beta, d_Rc, m);




    // 2. 执行rSVD分解
    float* d_S;
    cudaMalloc(&d_S, k * sizeof(float));

    size_t d_ws_size, h_ws_size;
    PROFILE_START(cusolverDnXgesvdr_func);
    // cusolverDnXgesvdr_bufferSize(cusolverH, params, 'S', 'S', m, m, k, p, niters, CUDA_C_32F, d_Rc, m, CUDA_R_32F, d_S, CUDA_C_32F, d_U, m, CUDA_C_32F, d_Vt, m, CUDA_C_32F, &d_ws_size, &h_ws_size);

    void* d_work;
    cudaMalloc(&d_work, d_ws_size);
    void* h_work = malloc(h_ws_size);
    int* d_info;
    cudaMalloc(&d_info, sizeof(int));

    // cusolverDnXgesvdr(
    //     cusolverH, params, 'S', 'S', m, m, k, p, niters, CUDA_C_32F, d_Rc, m, CUDA_R_32F, d_S, CUDA_C_32F, d_U, m, CUDA_C_32F, d_Vt, m, CUDA_C_32F, d_work, d_ws_size,
    //     h_work, h_ws_size, d_info);
    PROFILE_END(cusolverDnXgesvdr_func, "rsvd分解");


    
    // int print_num0=5;
    // cuFloatComplex* temp0 = (cuFloatComplex*) malloc(print_num0* sizeof(cuFloatComplex));
    // cudaMemcpy(temp0,d_S, print_num0 * sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
    // std::cout << " input:\n";
    // for (int i = 0; i < 5; ++i) {
    // printf("    [%d] (%.6f, %.6f)\n", i, temp0[i].x, temp0[i].y);
    // }
    // free(temp0);



    // 3. 使用 cublasCgeam 进行共轭转置（V^H = conj(V)^T）
    PROFILE_START(cublasCgeam_func);
    cublasCgeam(
        cublasH,
        CUBLAS_OP_C,  // 共轭转置 (conj-transpose)
        CUBLAS_OP_N,  // 不转置
        k,  // V^H 的行数
        m,  // V^H 的列数
        &alpha,  // alpha = 1
        d_Vt,  // 输入的 V (m×k)
        m,  // lda = V 的 leading dimension
        &beta,  // beta = 0
        NULL,  // 不使用的矩阵
        k,  // ldb (不适用)
        d_Vh,  // 输出的 V^H (k×m)
        k  // ldc = V^H 的 leading dimension
    );
    PROFILE_END(cublasCgeam_func, "计算共轭转置");
    // 4. 计算 Pc = sum(U(:,1:N)*V(:,1:N)')（m x m）
    PROFILE_START(sum);
    for (int i = 0; i < N; ++i) {
        // U的第i列 (m x 1) 与 Vt的第i行 (1 x n) 的外积（需要调整内存访问）
        cublasCgeru(
            cublasH, m, m, &alpha, d_U + i * m, 1,  // U的第i列
            d_Vh + i * k, k,  // Vt的第i行（跨度为k）
            d_Pc, m);
    }
    PROFILE_END(sum, "计算Pc");


    // 5. 计算 P = I - Pc*Pc'（m x m）
    PROFILE_START(P);
    // 计算 Pc*Pc'
    cublasCgemm(cublasH, CUBLAS_OP_N, CUBLAS_OP_C, m, m, m, &alpha, d_Pc, m, d_Pc, m, &beta, d_P, m);

    // 创建单位矩阵
    dim3 block(16, 16);
    dim3 grid((m + 15) / 16, (m + 15) / 16);
    setIdentity<<<grid, block>>>(d_I, m);

    // P = I - Pc*Pc'
    cuFloatComplex neg_alpha = make_cuFloatComplex(-1.0f, 0.0f);
    cublasCaxpy(cublasH, m * m, &neg_alpha, d_P, 1, d_I, 1);
    PROFILE_END(P, "计算P");
    // 6. 计算 X = P*Y（m x n）
    PROFILE_START(X);
    cublasCgemm(cublasH, CUBLAS_OP_N, CUBLAS_OP_N, m, n, m, &alpha, d_I, m, d_in, m, &beta, d_out, m);
    PROFILE_END(X, "计算X");

    

    // 清理资源
    cudaFree(d_fc);
    cudaFree(d_work);
    free(h_work);
    cudaFree(d_info);
    cusolverDnDestroy(cusolverH);
    cublasDestroy(cublasH);
    cudaStreamDestroy(stream);
}