#include <thrust/device_ptr.h>
#include <thrust/device_vector.h>
#include <thrust/functional.h>  // For thrust::multiplies
#include <thrust/host_vector.h>
#include <thrust/transform.h>

#include "utils.h"

typedef thrust::complex<float> Complex;  // 单精度复数类型

//------------------------ 数据I/O工具函数 ------------------------

// 打印三维张量指定通道数据
void printChannel(const Eigen::Tensor<Complex, 3>& tensor, int channel) {
    if (channel < 0 || channel >= tensor.dimension(2))
        return;

    std::cout << "通道 " << channel << ":" << std::endl;
    for (int y = 0; y < tensor.dimension(1); ++y) {
        for (int x = 0; x < tensor.dimension(0); ++x) {
            std::cout << tensor(x, y, channel) << " ";
        }
        std::cout << std::endl;
    }
}

// 从二进制文件读取复数矩阵
Eigen::MatrixXcf readComplexMatrixFromBin(const std::string& filePath, int rows, int cols) {
    Eigen::MatrixXcf matrix(rows, cols);
    std::ifstream file(filePath, std::ios::binary);

    if (!file) {
        std::cerr << "文件打开失败: " << filePath << std::endl;
        exit(EXIT_FAILURE);
    }

    // 批量读取实部/虚部数据
    std::vector<float> realParts(rows * cols);
    std::vector<float> imagParts(rows * cols);
    file.read(reinterpret_cast<char*>(realParts.data()), sizeof(float) * realParts.size());
    file.read(reinterpret_cast<char*>(imagParts.data()), sizeof(float) * imagParts.size());

    // 填充Eigen矩阵
    for (int j = 0; j < cols; ++j) {
        for (int i = 0; i < rows; ++i) {
            matrix(i, j) = Complex(realParts[i + j * rows], imagParts[i + j * rows]);
        }
    }
    return matrix;
}

// 读取复数向量的函数
Eigen::VectorXcf readComplexVectorFromBin(const std::string& filePath, int size) {
    Eigen::VectorXcf vec(size);
    std::ifstream file(filePath, std::ios::binary);

    if (!file) {
        std::cerr << "无法打开文件: " << filePath << std::endl;
        exit(EXIT_FAILURE);
    }

    // 读取实部
    for (int i = 0; i < size; ++i) {
        float realPart;
        file.read(reinterpret_cast<char*>(&realPart), sizeof(float));
        vec(i).real(realPart);
    }

    // 读取虚部
    for (int i = 0; i < size; ++i) {
        float imagPart;
        file.read(reinterpret_cast<char*>(&imagPart), sizeof(float));
        vec(i).imag(imagPart);
    }

    file.close();
    return vec;
}

void saveTensorToBinaryFile(const Eigen::Tensor<Complex, 3>& tensor, const std::string& filePath) {
    // 打开二进制文件用于写入
    std::ofstream file(filePath, std::ios::binary);
    if (!file) {
        std::cerr << "Error opening file for writing: " << filePath << std::endl;
        return;
    }

    // 获取矩阵的维度
    int M = tensor.dimension(0);
    int N = tensor.dimension(1);
    int P = tensor.dimension(2);

    // 计算总元素个数
    int numElements = M * N * P;

    // 读取实部和虚部到临时数组
    std::vector<float> realPart(numElements);
    std::vector<float> imagPart(numElements);

    // 分别提取实部和虚部
    for (int i = 0; i < numElements; ++i) {
        realPart[i] = tensor.data()[i].real();
        imagPart[i] = tensor.data()[i].imag();
    }

    // 写入实部
    file.write(reinterpret_cast<const char*>(realPart.data()), numElements * sizeof(float));

    // 写入虚部
    file.write(reinterpret_cast<const char*>(imagPart.data()), numElements * sizeof(float));

    // 关闭文件
    file.close();
}

//------------------------ CUDA核函数 ------------------------

// IFFT结果归一化核函数
__global__ void normalizeKernel(cuFloatComplex* data, int length, float scale) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx < length) {
        data[idx].x *= scale;  // 实部缩放
        data[idx].y *= scale;  // 虚部缩放
    }
}

//------------------------ 核心处理函数 ------------------------

/**
 * @brief 匹配滤波处理函数
 * @param MFin 输入信号矩阵(维度: MN × Q*SampleNumber)
 * @param pt 雷达参数(未实际使用)
 * @param St 发射信号参考波形
 * @return 三维处理结果张量(维度: Q × SampleNumber × MN)
 */
Eigen::Tensor<Complex, 3> MatchFilter(const Eigen::MatrixXcf& MFin, const RadarParameter_S& pt, const Eigen::VectorXcf& St, int M, int N) {
    // 参数设置 (实际工程应从pt获取)
    // const int M = 1, N = 1;        // 收发通道数
    const int Q = 1100;  // 脉冲积累数
    const int SampleNumber = 182;  // 采样点数

    Eigen::Tensor<Complex, 3> MFout(Q, SampleNumber, M * N);
    cufftHandle plan;
    // cufftPlan1d(&plan, SampleNumber, CUFFT_Z2Z, 1); // CUFFT_Z2Z表示双精度复数到复数的FFT
    cufftPlan1d(&plan, SampleNumber, CUFFT_C2C, 1);  // CUFFT_C2C表示单精度复数到复数的FFT，记住此处不能混用

    // 设备内存分配
    Complex *d_H, *d_S;
    cudaHostAlloc((void**) &d_H, SampleNumber * sizeof(Complex), cudaHostAllocDefault);
    cudaHostAlloc((void**) &d_S, SampleNumber * sizeof(Complex), cudaHostAllocDefault);

    // 准备匹配滤波器(时域取共轭反转)
    Eigen::VectorXcf H_bu(SampleNumber);
    H_bu.tail(St.size()) = St.conjugate().reverse();

    // 频域处理流程
    cudaMemcpy(d_H, H_bu.data(), SampleNumber * sizeof(Complex), cudaMemcpyHostToDevice);
    cufftExecC2C(plan, (cuFloatComplex*) d_H, (cuFloatComplex*) d_H, CUFFT_FORWARD);

    // 并行处理配置
    const int blockSize = 256;
    const int gridSize = (SampleNumber + blockSize - 1) / blockSize;
    const float scale = 1.0f / SampleNumber;  // IFFT归一化系数

    Eigen::MatrixXcf tempResult(Q, SampleNumber);
    thrust::device_vector<Complex> d_res(SampleNumber);

    for (int n = 0; n < M * N; ++n) {
        for (int q = 0; q < Q; ++q) {
            // 1. 拷贝当前脉冲数据到设备
            Eigen::VectorXcf S = MFin.row(n).segment(q * SampleNumber, SampleNumber);
            cudaMemcpy(d_S, S.data(), SampleNumber * sizeof(Complex), cudaMemcpyHostToDevice);

            // 2. 执行FFT
            cufftExecC2C(plan, (cuFloatComplex*) d_S, (cuFloatComplex*) d_S, CUFFT_FORWARD);

            // 3. 频域相乘（匹配滤波核心操作）
            thrust::transform(thrust::device_ptr<Complex>(d_H), thrust::device_ptr<Complex>(d_H + SampleNumber), thrust::device_ptr<Complex>(d_S), d_res.begin(), thrust::multiplies<Complex>());

            // 4. 执行IFFT并归一化
            cufftExecC2C(plan, (cuFloatComplex*) d_res.data().get(), (cuFloatComplex*) d_res.data().get(), CUFFT_INVERSE);
            normalizeKernel<<<gridSize, blockSize>>>((cuFloatComplex*) d_res.data().get(), SampleNumber, scale);

            // 5. 回传结果到主机
            thrust::host_vector<Complex> h_res(SampleNumber);
            cudaMemcpy(h_res.data(), d_res.data().get(), SampleNumber * sizeof(Complex), cudaMemcpyDeviceToHost);
            tempResult.row(q) = Eigen::Map<Eigen::VectorXcf>((std::complex<float>*) h_res.data(), SampleNumber);
        }

        // 填充输出张量
        for (int q = 0; q < Q; ++q) {
            for (int s = 0; s < SampleNumber; ++s) {
                MFout(q, s, n) = tempResult(q, s);
            }
        }
    }

    // 释放资源
    cudaFreeHost(d_H);
    cudaFreeHost(d_S);
    cufftDestroy(plan);

    return MFout;
}