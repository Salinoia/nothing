#include <cublas_v2.h>
#include <cuda_runtime.h>
#include <cusolverDn.h>

#include <memory>
#include <stdexcept>
#include "test.h"
#include "utils.h"

RSVDDeClutter::RSVDDeClutter(int m, int n, int N, int k, int p, int niters) : m_m(m), m_n(n), m_N(N), m_k(k), m_p(p), m_niters(niters) {
    // 初始化 CUDA 资源
    cusolverDnCreate(&m_cusolverH);
    cusolverDnCreateParams(&m_params);
    cublasCreate(&m_cublasH);
    cudaStreamCreate(&m_stream);
    cusolverDnSetStream(m_cusolverH, m_stream);
    cublasSetStream(m_cublasH, m_stream);



    this-> m_m = m;
    this-> m_n = n; 
    this-> m_N = N;
    this-> m_k = k;
    this-> m_p = p;
    this-> m_niters = niters;
}

RSVDDeClutter::~RSVDDeClutter() {
    // 清理资源
    if (m_d_fc)
        cudaFree(m_d_fc);
    if (m_d_S)
        cudaFree(m_d_S);
    if (m_d_work)
        cudaFree(m_d_work);
    if (m_d_info)
        cudaFree(m_d_info);
    if(m_h_work)
        free(m_h_work);
    if (m_cusolverH)
        cusolverDnDestroy(m_cusolverH);
    if (m_cublasH)
        cublasDestroy(m_cublasH);
    if (m_stream)
        cudaStreamDestroy(m_stream);
    if (m_params)
        cusolverDnDestroyParams(m_params);

}

// 主处理函数（完整实现原始功能）
void RSVDDeClutter::process(cuFloatComplex* d_in, cuFloatComplex* d_out) {
    // 1. 统一分配内存（复用已分配内存）
   
    if (!m_d_fc) {
        cudaMalloc(&m_d_fc, sizeof(cuFloatComplex) * (4 * m_m * m_m + 3 * m_m * m_k));
        m_d_Rc = m_d_fc;
        m_d_U = m_d_Rc + m_m * m_m;
        m_d_Vt = m_d_U + m_m * m_k;
        m_d_Vh = m_d_Vt + m_k * m_m;
        m_d_Pc = m_d_Vh + m_k * m_m;
        cudaMemset(m_d_Pc, 0, m_m * m_m * sizeof(cuFloatComplex));
        m_d_P = m_d_Pc + m_m * m_m;
        m_d_I = m_d_P + m_m * m_m;

        cudaMalloc(&m_d_S, m_k * sizeof(float));

        // 计算工作空间大小
        // size_t h_ws_size;
        // cusolverDnXgesvdr_bufferSize(
        //     m_cusolverH, m_params, 'S', 'S', m_m, m_m, m_k, m_p, m_niters, CUDA_C_32F, m_d_Rc, m_m, CUDA_R_32F, m_d_S, CUDA_C_32F, m_d_U, m_m, CUDA_C_32F, m_d_Vt, m_m, CUDA_C_32F, &m_d_ws_size,
        //     &m_h_ws_size);
        cudaMalloc(&m_d_work, m_d_ws_size);
        cudaMalloc(&m_d_info, sizeof(int));
    }


    cudaMemset(m_d_Pc, 0, m_m * m_m * sizeof(cuFloatComplex));

    
    // 2. 计算 Rc = Y*Y'
    const cuFloatComplex alpha = make_cuFloatComplex(1.0f, 0.0f);
    const cuFloatComplex beta = make_cuFloatComplex(0.0f, 0.0f);
    cublasCgemm(m_cublasH, CUBLAS_OP_N, CUBLAS_OP_C, m_m, m_m, m_n, &alpha, d_in, m_m, d_in, m_m, &beta, m_d_Rc, m_m);


    // 3. 执行rSVD分解
    // cusolverDnXgesvdr(
    //     m_cusolverH, m_params, 'S', 'S', m_m, m_m, m_k, m_p, m_niters, CUDA_C_32F, m_d_Rc, m_m, CUDA_R_32F, m_d_S, CUDA_C_32F, m_d_U, m_m, CUDA_C_32F, m_d_Vt, m_m, CUDA_C_32F, m_d_work, m_d_ws_size,
    //     m_h_work, m_h_ws_size, m_d_info);

    // cudaDeviceSynchronize();

    // 4. 计算共轭转置 V^H
    cublasCgeam(m_cublasH, CUBLAS_OP_C, CUBLAS_OP_N, m_k, m_m, &alpha, m_d_Vt, m_m, &beta, nullptr, m_k, m_d_Vh, m_k);

    // 5. 计算 Pc = sum(U(:,1:N)*V(:,1:N)')
    for (int i = 0; i < m_N; ++i) {
        cublasCgeru(m_cublasH, m_m, m_m, &alpha, m_d_U + i * m_m, 1, m_d_Vh + i * m_k, m_k, m_d_Pc, m_m);
    }

    // 6. 计算 P = I - Pc*Pc'
    // 6.1 计算 Pc*Pc'
    cublasCgemm(m_cublasH, CUBLAS_OP_N, CUBLAS_OP_C, m_m, m_m, m_m, &alpha, m_d_Pc, m_m, m_d_Pc, m_m, &beta, m_d_P, m_m);



    // 6.2 创建单位矩阵
    dim3 block(16, 16);
    dim3 grid((m_m + 15) / 16, (m_m + 15) / 16);
    setIdentity<<<grid, block>>>(m_d_I, m_m);

    // 6.3 P = I - Pc*Pc'
    const cuFloatComplex neg_alpha = make_cuFloatComplex(-1.0f, 0.0f);
    cublasCaxpy(m_cublasH, m_m * m_m, &neg_alpha, m_d_P, 1, m_d_I, 1);

    // 7. 计算 X = P*Y
    cublasCgemm(m_cublasH, CUBLAS_OP_N, CUBLAS_OP_N, m_m, m_n, m_m, &alpha, m_d_I, m_m, d_in, m_m, &beta, d_out, m_m);

}


