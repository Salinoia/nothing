#pragma once
#include <chrono>
#include <iostream>
// -------------------- 匹配滤波，CFAR接口 -------------------------
#include <thrust/complex.h>

#include <eigen3/unsupported/Eigen/CXX11/Tensor>
#include <fstream>

#include "parameters.h"
Eigen::MatrixXcf readComplexMatrixFromBin(const std::string& filePath, int rows, int cols);
Eigen::VectorXcf readComplexVectorFromBin(const std::string& filePath, int size);
void saveTensorToBinaryFile(const Eigen::Tensor<thrust::complex<float>, 3>& tensor, const std::string& filePath);
Eigen::Tensor<thrust::complex<float>, 3> MatchFilter(const Eigen::MatrixXcf& MFin, const RadarParameter_S& pt, const Eigen::VectorXcf& St, int M, int N);

Eigen::MatrixXcf CFAR(const Eigen::Tensor<thrust::complex<float>, 3>& h_CFARin, const RadarParameter_S& pt, int rows, int cols, int depth);
// --------------------- MTD相关函数接口 ------------------------------
#include <cuComplex.h>
#include <cuda_fp16.h>
#include <cuda_runtime.h>
#include <cufft.h>

#include <unordered_map>
constexpr int BLOCK_SIZE = 256;
// ---------------------- FFTShift2DHandler 定义 ----------------------
class FFTShift2DHandler {
    public:
        FFTShift2DHandler(int Q, int SampleNumber);
        ~FFTShift2DHandler();
        float* execute(cuFloatComplex* d_data_in, cudaStream_t stream = 0);
        cuFloatComplex* execute2(cuFloatComplex* d_data_in, cudaStream_t stream = 0);
        void execute(cuFloatComplex* d_data_in, cuFloatComplex* d_data_in1);
        void executeAndABS(cuFloatComplex* d_data_in, float* output,cuFloatComplex *d_data_in1,float* output1) ;
    
    
    private:
        int Q, SampleNumber;
        cuFloatComplex* d_data;
        cuFloatComplex* d_data1;
        float* d_abs_result;
        cudaStream_t stream1, stream2;
        // Disable copying and assignment
        FFTShift2DHandler(const FFTShift2DHandler&) = delete;
        FFTShift2DHandler& operator=(const FFTShift2DHandler&) = delete;
};
// ---------------------- FFTHandler 定义 ----------------------
class FFTHandler {
    public:
        FFTHandler(int Q, int SampleNumber);
        ~FFTHandler();
        cuFloatComplex* execute(__half* d_data_in, cudaStream_t stream = 0);
        cuFloatComplex* execute(cuFloatComplex* d_data_in, cudaStream_t stream = 0);
        void execute(cuFloatComplex* d_data_in1,cuFloatComplex* d_data_in2) ;
    
    private:
        int Q, SampleNumber;
    
        cuFloatComplex* d_data_out_float;// 单精度计算缓冲区
        cuFloatComplex* d_data_in_float;//
        cufftHandle plan;
        cufftHandle plan1, plan2;
        cudaStream_t stream1, stream2;
        // Disable copying and assignment
        FFTHandler(const FFTHandler&) = delete;
        FFTHandler& operator=(const FFTHandler&) = delete;
};
void MTD_CUDA_SIM_2D_C_Style(__half* d_MFout, float* h_MTDabsout, int rows, int cols);
void MTD_CUDA_SIM_2D_C_Style(cuFloatComplex* d_SVDout, float* h_MTDabsout, int rows, int cols);
void MTD_CUDA_SIM_2D_C_Style(cuFloatComplex* d_SVDout, cuFloatComplex* d_MTDout, int rows, int cols);
    

// ------------------------ 解帧函数相关接口 -------------------------------
#include <cuda_fp16.h>

#include <cstdint>
#include <cstring>
#include <iostream>
#include <stdexcept>
#include <vector>
constexpr int FIXED_SIZE = 5;
constexpr int MY_ROWS = 500;
constexpr int MY_SIZE = 800;
constexpr int PROCESS_SIZE = 800;
struct Modified_DataStruct{
    // // 20241030:修改定义， 增加prev、next指针实现双向链表
    // int id;
    // bool isUsed;
    // Modified_DataStruct* prev;
    // Modified_DataStruct* next;

    // // Modified To C-Style Arrays, assume rows = 750
    // 单个PRI的数据长度
    short len[FIXED_SIZE];
    // 雷达ID号
    short radarID[FIXED_SIZE];
    // PRT计数
    short prtcnt[FIXED_SIZE];
    // CPI计数
    short cpicnt[FIXED_SIZE];
    // 波形索引
    short waveindex[FIXED_SIZE];
    // 数据抽取率
    short downsample_factor[FIXED_SIZE];

    // 航向角
    int self_missle_azi[FIXED_SIZE];
    // 俯仰角度
    int self_missle_ele[FIXED_SIZE];
    // 横滚角度
    int self_missle_roll[FIXED_SIZE];
    // 目标距离x
    int self_missle_range_x[FIXED_SIZE];
    // 目标距离y
    int self_missle_range_y[FIXED_SIZE];
    // 目标距离z
    int self_missle_range_z[FIXED_SIZE];
    // 目标速度x
    int self_missle_speed_x[FIXED_SIZE];
    // 目标速度y
    int self_missle_speed_y[FIXED_SIZE];
    // 目标速度z
    int self_missle_speed_z[FIXED_SIZE];

    int side_missle_azi[FIXED_SIZE];
    int side_missle_roll[FIXED_SIZE];
    int side_missle_ele[FIXED_SIZE];
    int side_missle_range_x[FIXED_SIZE];
    int side_missle_range_y[FIXED_SIZE];
    int side_missle_range_z[FIXED_SIZE];
    int side_missle_speed_x[FIXED_SIZE];
    int side_missle_speed_y[FIXED_SIZE];
    int side_missle_speed_z[FIXED_SIZE];

    int target_pos_x[FIXED_SIZE];
    int target_pos_y[FIXED_SIZE];
    int target_pos_z[FIXED_SIZE];

    long clkcnt[MY_ROWS];
    int framecnt[MY_ROWS];

    // 2025/02/17 修改单精度原数据至半精度
    std::vector<__half> pri_data_180msum_flat;
    std::vector<__half> pri_data_150msum_flat;
    std::vector<__half> pri_data_210msum_flat;
    std::vector<__half> pri_data_180mele_flat;
    std::vector<__half> pri_data_180mazi_flat;

    // 三合一Sum矩阵（180m + 150m + 210m，每个复数实虚交替，总长度=800*1500*6）
    std::vector<__half> pri_data_sum_flat;  // 三合一合并矩阵

    // 20250331: 用于接收MTD处理的结果
    std::vector<float> MTDabsout;

    // 构造函数初始化
    Modified_DataStruct() : 
    pri_data_180msum_flat(MY_SIZE * MY_ROWS * 2),
    pri_data_150msum_flat(MY_SIZE * MY_ROWS * 2),
    pri_data_210msum_flat(MY_SIZE * MY_ROWS * 2),
    pri_data_180mele_flat(MY_SIZE * MY_ROWS * 2),
    pri_data_180mazi_flat(MY_SIZE * MY_ROWS * 2),
    pri_data_sum_flat(MY_SIZE * MY_ROWS * 6),
    MTDabsout(MY_ROWS * PROCESS_SIZE * 3) {}
};

void frameParser_C_Style(char* dataArray, size_t data_16bitlen, Modified_DataStruct* data);
std::vector<uint16_t> readFromByteArray(const char* byteArray, size_t data_16bitlen);
void readBinaryFile(const std::string& filename, size_t data_16bitlen, char* buffer, bool flag);
void WriteMatlabBin(const std::string& filename,  const cuFloatComplex* data,  int rows, int cols) ;
void ReadMatlabBin(const std::string& filename, cuFloatComplex* data, int rows, int cols);


// ---------------------- 栅格函数相关接口 ----------------------------

Eigen::MatrixXf RD_LH_MTD_cut_re_C_Style(float3 targetPosition, std::array<float, 6> dopplerFrequency, float* MTDabsout, const RadarParameter_R& pt);
Eigen::VectorXf RealTimeMTD(Modified_DataStruct* data0, Modified_DataStruct* data1);
void MTDProcess(Modified_DataStruct* data);
Eigen::VectorXf RealTime_RD_LH(Modified_DataStruct* data0, Modified_DataStruct* data1);
class ParseProcessBlock;
Eigen::VectorXf RealTime_RD_LH(ParseProcessBlock* data0, ParseProcessBlock* data1);

// ------------------------ rsvd -----------------------------------------
#include <curand.h>
void svd_denoise(cuFloatComplex* d_in, cuFloatComplex* d_out, int rows, int cols, int N);
__global__ void convertHalfToFloat_Optimized(__half* d_in, cuFloatComplex* d_out, int n);
__global__ void convertHalfToFloat(__half* in, cuFloatComplex* out, int n) ;
__global__ void ConvertHalfToFloatComplex(__half* input, cuFloatComplex* output, int numElements);
void LaunchConvertKernel(
    __half* input,
    cuFloatComplex* output,
    int numElements,
    cudaStream_t stream
);
void printDeviceMatrix(cuFloatComplex* d_matrix, int rows, int cols, const std::string& title);
void rsvd_bintest(
    const std::vector<cuFloatComplex>& h_Y,  // 输入矩阵 (m x n)
    int m, int n,  // 矩阵维度
    int N, int k, int p,  // rSVD参数
    int niters  // 幂迭代次数
);
__global__ void setIdentity(cuFloatComplex* mat, int size);
void de_clutter_rsvd(cuFloatComplex* d_in, cuFloatComplex* d_out, int m, int n, int N, int k, int p, int niters);
void launch_ca_cfar(const cuFloatComplex* d_in, cuFloatComplex* d_out, int rows, int cols, int guard_rows, int guard_cols, int train_rows, int train_cols, float threshold_scale, cudaStream_t stream = 0);
void launch_ca_cfar(const cuFloatComplex* d_in, cuFloatComplex* d_out,const cuFloatComplex* d_in1, cuFloatComplex* d_out1, int rows, int cols, int guard_rows, int guard_cols, int train_rows, int train_cols, float threshold_scale, cudaStream_t stream = 0);
void launch_ca_cfar(const cuFloatComplex* d_in, float* d_out,const cuFloatComplex* d_in1, float* d_out1, int rows, int cols, int guard_rows, int guard_cols, int train_rows, int train_cols, float threshold_scale, cudaStream_t stream = 0) ;
#include <cublas_v2.h>
#include <cusolverDn.h>
#include <cuda_runtime.h>
#include <memory>
#include <stdexcept>

class RSVDDeClutter {
    public:
        RSVDDeClutter(int m, int n, int N, int k, int p, int niters);
    
        ~RSVDDeClutter();
    
        // 主处理函数（完整实现原始功能）
        void process(cuFloatComplex* d_in, cuFloatComplex* d_out);

    
    private:
        // 参数
        int m_m, m_n, m_N, m_k, m_p, m_niters;
        size_t m_h_ws_size = 0;
        size_t m_d_ws_size = 0;
    
    
        // CUDA 资源
        cusolverDnHandle_t m_cusolverH = nullptr;
        cublasHandle_t m_cublasH = nullptr;
        cudaStream_t m_stream = nullptr;
        cusolverDnParams_t m_params = nullptr;
        
        // 设备内存
        cuFloatComplex* m_d_fc = nullptr;  // 主内存块
        float* m_d_S = nullptr;
        void* m_d_work = nullptr;
        int* m_d_info = nullptr;
        void* m_h_work = malloc(m_h_ws_size);
    
    
        // 子矩阵指针
        cuFloatComplex* m_d_Rc = nullptr;
        cuFloatComplex* m_d_U = nullptr;
        cuFloatComplex* m_d_Vt = nullptr;
        cuFloatComplex* m_d_Vh = nullptr;
        cuFloatComplex* m_d_Pc = nullptr;
        cuFloatComplex* m_d_P = nullptr;
        cuFloatComplex* m_d_I = nullptr;
    
    };




    // ---------------------- 测角函数相关接口 ----------------------------
void launch_kernel_processColumns(cuFloatComplex* d_input, cuFloatComplex* d_output,cuFloatComplex* d_input1, cuFloatComplex* d_output1, int rows) ;
void launch_kernel_angle(float* d_input, float* d_output,float* d_input1, float* d_output1,int rows, int cols,float thata1,float thata2,float thata3) ;


