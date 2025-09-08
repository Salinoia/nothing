#include <cfloat>

#include "parameters.h"
#include "utils.h"
#include "ThreadLogger.h"

/**
 * @brief CUDA核函数：计算雷达多普勒频移和距离信息
 * @param pointArray 点云数据数组
 * @param positions 雷达位置数组
 * @param dopplerFrequency 多普勒频率数组
 * @param MTDabsout MTD处理后的幅度数据
 * @param Fusion 输出融合结果数组
 * @param lambda 雷达波长
 * @param Q 多普勒通道数
 * @param SampleNumber 采样点数
 * @param N 发射天线数
 * @param M 接收天线数
 * @param pointSize 点云数据大小
 * @param ts 采样时间间隔
 * @param c 光速
 * @param PRF 脉冲重复频率
 */
__global__ void RD_LH_MTD_Kernel(
    const float* pointArray, const float* positions, const float* dopplerFrequency, const float* MTDabsout, float* Fusion, float lambda, int Q, int SampleNumber, int N, int M, int pointSize, float ts,
    float c, float PRF) {
    // 计算当前线程索引
    int i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= (pointSize / 3))
        return;  // 确保线程不会越界

    int idx = 3 * i;  // 每个点有3个坐标(x,y,z)

    // 获取当前点坐标
    float x = pointArray[idx];
    float y = pointArray[idx + 1];
    float z = pointArray[idx + 2];

    float localFusion = 0.0f;  // 用于局部累加

    // 遍历所有发射和接收天线组合
    for (int k = 0; k < N; ++k) {
        for (int j = 0; j < M; ++j) {
            // 获取接收天线位置
            float Rx = positions[3 * j];
            float Ry = positions[3 * j + 1];
            float Rz = positions[3 * j + 2];

            // 获取发射天线位置(2024/11/11修改为3T1R配置，接收弹为弹二)
            float Rk_x = positions[3 * k + 3];
            float Rk_y = positions[3 * k + 1 + 3];
            float Rk_z = positions[3 * k + 2 + 3];

            // 计算目标到收发天线的距离
            float dist1 = sqrtf((x - Rx) * (x - Rx) + (y - Ry) * (y - Ry) + (z - Rz) * (z - Rz));
            float dist2 = sqrtf((x - Rk_x) * (x - Rk_x) + (y - Rk_y) * (y - Rk_y) + (z - Rk_z) * (z - Rk_z));

            // 补偿距离维信息(取模6000米)
            float real_distance = (fmodf((dist1 + dist2), 6000.0f)) / 2;

            float fd_Correction_channel = 0.0f;
            float fd = fmodf(dopplerFrequency[k * M + j], PRF);

            // 2024/11/09 解多普勒这里使用abs有误, 移动频移操作至补偿前*/
            // 处理负多普勒频率
            if (fd < 0) {
                fd = fd + 50e3;
            }

            // 2024/11/26 调整时间延迟补偿
            // 对不同通道进行不同的距离补偿
            if (j == 0) {
                real_distance = real_distance + 1075 + 60 + 5;  // 通道1补偿，静态补偿，已确定此处较二三通道多一个距离单元
                fd_Correction_channel = 29.7e3;
            } else if (j == 1) {
                real_distance = real_distance + 1075 - 5;  // 通道2补偿
                fd_Correction_channel = 29.7e3;
            } else if (j == 2) {
                real_distance = real_distance + 1075 - 5 + 5;  // 通道3补偿
                fd_Correction_channel = 44.5e3;
            } else
                continue;

            if (real_distance <= 0)
                continue;  // 防止距离为负数或零

            // 计算校正后的多普勒频率
            float Fd_orin = fd_Correction_channel - fd;

            // 修改日期2024/11/08,多普勒索引使用Fd_orin解算
            // 计算多普勒索引
            int doppler_index = floorf((Fd_orin / PRF) * Q);

            // 调整多普勒索引范围
            if (doppler_index <= (Q / 2)) {
                doppler_index += Q / 2;
            } else
                doppler_index -= Q / 2;

            // 确定多普勒搜索范围
            int doppler_index_max = min(doppler_index + 50, Q) - 1;
            int doppler_index_min = max(doppler_index - 50, 1) - 1;

            // 计算距离单元
            // float temp = fmodf((real_distance - delta_R) / (ts * c), static_cast<float>(SampleNumber));
            float temp = fmodf((real_distance) / (5.0f), 735);
            int mtd_distance = roundf(temp) - 1;

            // 在搜索范围内查找最大值
            float maxValue = -FLT_MAX;  // 使用最小的浮点数值来初始化
            for (int lower_bound = doppler_index_min; lower_bound <= doppler_index_max; ++lower_bound) {
                // // int index = lower_bound * SampleNumber * M * N + mtd_distance + (k * M + j) * SampleNumber; // 行主序

                //##################################我认为的SampleNumber的值导入错误了，采样点应该是每个通道800个，即500*800*3，但是这里SampleNumber打印出来一直是100 #################

                int index = (mtd_distance + (k * M + j) * SampleNumber * 8) * Q + lower_bound;  // 列主序索引
                // int index = (mtd_distance + (j * M + k) * SampleNumber) * Q + lower_bound;  // 列主序索引

                if (index >= 0 && index < (Q * SampleNumber * 8 * M * N)) {  // 确保索引合法
                    float tempValue = MTDabsout[index];
                    maxValue = (tempValue > maxValue) ? tempValue : maxValue;
                    // printf("索引index合法: %d , 索引: 0 ~ %d , maxValue = %0.2f;\n", index, (Q * SampleNumber * 8 * M * N), maxValue);
                }
            }

            localFusion += maxValue;  // 累加各通道的最大值
        }
    }

    // 将结果写入输出数组
    Fusion[i] = localFusion;
}

/**
 * @brief 启动CUDA核函数进行MTD处理
 * @param pointArray 点云数据
 * @param positions 雷达位置
 * @param dopplerFrequency 多普勒频率
 * @param MTDabsout MTD处理后的幅度数据
 * @param pt 雷达参数
 * @return 融合结果向量
 */
std::vector<float> lanuchKernelMTD_C_Style(std::vector<float> pointArray, std::array<float, 9> positions, std::array<float, 6> dopplerFrequency, float* MTDabsout, const RadarParameter_R& pt) {
    // 分配页锁定内存
    float *h_pointArray, *h_positions, *h_dopplerFrequency, *h_MTDabsout, *h_Fusion;
    h_Fusion = nullptr;

    int pointSize = pointArray.size();

    // 为各数组分配主机内存
    cudaHostAlloc(&h_pointArray, pointArray.size() * sizeof(float), cudaHostAllocDefault);
    cudaHostAlloc(&h_positions, positions.size() * sizeof(float), cudaHostAllocDefault);
    cudaHostAlloc(&h_dopplerFrequency, dopplerFrequency.size() * sizeof(float), cudaHostAllocDefault);
    cudaHostAlloc(&h_MTDabsout, MY_ROWS * PROCESS_SIZE * pt.M * pt.N * sizeof(float), cudaHostAllocDefault);
    cudaHostAlloc(&h_Fusion, ((pointSize + 2) / 3) * sizeof(float), cudaHostAllocDefault);
    
    // 初始化Fusion数组
    // memset(h_Fusion, 0, ((pointSize + 2) / 3) * sizeof(float));
    cudaMemset(h_Fusion, 0, (pointSize + 2) / 3 * sizeof(float));
    
    // 将数据拷贝到页锁定内存
    memcpy(h_pointArray, pointArray.data(), pointArray.size() * sizeof(float));
    memcpy(h_positions, positions.data(), positions.size() * sizeof(float));
    memcpy(h_dopplerFrequency, dopplerFrequency.data(), dopplerFrequency.size() * sizeof(float));
    memcpy(h_MTDabsout, MTDabsout, MY_ROWS * PROCESS_SIZE * pt.M * pt.N * sizeof(float));

    // 设置CUDA核函数参数
    int blockSize = BLOCK_SIZE;
    int numBlocks = (pointSize / 3 + blockSize - 1) / blockSize;
    
    // 调用核函数
    RD_LH_MTD_Kernel<<<numBlocks, blockSize>>>(h_pointArray, h_positions, h_dopplerFrequency, h_MTDabsout, h_Fusion, pt.lambda, pt.Q, pt.SampleNumber, pt.N, pt.M, pointSize, pt.ts, pt.c, pt.PRF);
    
    // 同步设备
    cudaDeviceSynchronize();
    
    // 将结果拷贝回主机
    std::vector<float> Fusion(pointSize / 3);
    memcpy(Fusion.data(), h_Fusion, (pointSize / 3) * sizeof(float));
    
    // 释放内存
    cudaFreeHost(h_pointArray);
    cudaFreeHost(h_positions);
    cudaFreeHost(h_dopplerFrequency);
    cudaFreeHost(h_MTDabsout);
    cudaFreeHost(h_Fusion);

    return Fusion;
}

/**
 * @brief 雷达目标检测处理主函数
 * @param targetPosition 目标初始位置
 * @param dopplerFrequency 多普勒频率
 * @param MTDabsout MTD处理后的幅度数据
 * @param pt 雷达参数
 * @return 检测结果矩阵(包含位置和幅度信息)
 */
Eigen::MatrixXf RD_LH_MTD_cut_re_C_Style(float3 targetPosition, std::array<float, 6> dopplerFrequency, float* MTDabsout, const RadarParameter_R& pt) {
    int Q = pt.Q;
    int N = pt.N;
    int M = pt.M;
    int SampleNumber = pt.SampleNumber;

    // 获取目标初始位置
    float position_x = targetPosition.x;
    float position_y = targetPosition.y;
    float position_z = targetPosition.z;

    // 设置点云生成参数
    float point_list_cell = 7.5;
    std::vector<float> point_list;

    // 在目标周围生成点云(40×10×40的网格)
    for (float x = position_x - point_list_cell * 20; x < position_x + point_list_cell * 20; x += 7.5) {
        for (float y = position_y - point_list_cell * 5; y < position_y + point_list_cell * 5; y += 7.5) {  // 2024/11/17 信号相对于目标不敏感，变化幅值过小，只能缩小栅格范围压低物理层面影响
            for (float z = position_z - point_list_cell * 20; z < position_z + point_list_cell * 20; z += 7.5) {
                point_list.push_back(x);
                point_list.push_back(y);
                point_list.push_back(z);
            }
        }
    }

    // 设置雷达位置(2024/11/11修改为按列主序读取)
    std::array<float, 9> positions;
    for (int i = 0; i < 3; ++i) {
        for (int j = 0; j < 3; ++j) {
            positions[i * 3 + j] = pt.position_r(j, i);
        }
    }

    // 调用核函数处理数据
    std::vector<float> Fusion1 = lanuchKernelMTD_C_Style(point_list, positions, dopplerFrequency, MTDabsout, pt);
    // threadLogger("[RD_LH_MTD_cut_re_C_Style]: lanuchKernelMTD_C_Style...\n");
    
    
    // 创建索引向量用于排序
    std::vector<size_t> indices(Fusion1.size());
    for (size_t i = 0; i < Fusion1.size(); ++i) {
        indices[i] = i;
    }

    // 按幅度值降序排序
    std::sort(indices.begin(), indices.end(), [&Fusion1](size_t a, size_t b) { return Fusion1[a] > Fusion1[b]; });

    // 提取前80个强散射点
    int threshold = 80;
    Eigen::MatrixXf detection_out(threshold, 4);
    for (int i = 0; i < threshold; i++) {
        detection_out.row(i)(0) = point_list[3 * indices[i]];
        detection_out.row(i)(1) = point_list[3 * indices[i] + 1];
        detection_out.row(i)(2) = point_list[3 * indices[i] + 2];
        detection_out.row(i)(3) = Fusion1[indices[i]];
    }
    // threadLogger("[RD_LH_MTD_cut_re_C_Style]: detection_out...\n");

    // 打印前10个强散射点信息
    for (int i = 0; i < 10; ++i) {
        std::cout << detection_out.row(i) << "\n";
    }

    // 输出统计信息
    std::cout << "-------Raw Estimation Info-------\n";
    std::cout << "Max Fusion Position:\n" << detection_out(0, 0) << "\n" << detection_out(0, 1) << "\n" << detection_out(0, 2) << "\n" << detection_out(0, 3) << "\n";
    std::cout << "Avearge Fusion Position(First three elements):\n " << detection_out.block(0, 0, 3, 3).colwise().mean()(0) << "\n"
              << detection_out.block(0, 0, 3, 3).colwise().mean()(1) << "\n"
              << detection_out.block(0, 0, 3, 3).colwise().mean()(2) << "\n";
    std::cout << "Avearge Fusion Position(First sixty elements):\n " << detection_out.block(0, 0, 60, 3).colwise().mean()(0) << "\n"
              << detection_out.block(0, 0, 60, 3).colwise().mean()(1) << "\n"
              << detection_out.block(0, 0, 60, 3).colwise().mean()(2) << "\n";

    if (detection_out.rows() == 0) {
        return Eigen::MatrixXf();
    }

    // 精确估计目标位置(取最大值附近点平均)
    Eigen::VectorXf Target_est_last;
    std::cout << "-------Precise Estiamtion Info-------\n";

    // 找出所有与最大值相近的点
    std::vector<int> maxIndices;
    float maxValue = detection_out.col(3).maxCoeff();
    for (int i = 0; i < detection_out.rows(); ++i) {
        if (std::abs(detection_out(i, 3) - maxValue) < 1e-6) {
            maxIndices.emplace_back(i);
        }
    }
    // threadLogger("[RD_LH_MTD_cut_re_C_Style]: maxIndices[%d]...\n", maxIndices.size());

    std::cout << "Processed Channel Size:\n" << maxIndices.size() << std::endl;
    
    // 计算这些点的平均位置
    Eigen::MatrixXf sub_matrix(maxIndices.size(), 3);
    for (int i = 0; i < maxIndices.size(); ++i) {
        sub_matrix.row(i) = detection_out.row(maxIndices[i]).head(3);
    }
    Target_est_last = sub_matrix.colwise().mean();
    // threadLogger("[RD_LH_MTD_cut_re_C_Style]: Target_est_last...\n");

    // 输出最终检测结果
    std::cout << "Detected Position Will be shown as below: \n";
    std::cout << Target_est_last(0) << "\n" << Target_est_last(1) << "\n" << Target_est_last(2) << std::endl;

    // // --------------------------几何判决逻辑--------------------------------------

    // Eigen::MatrixXf second_path(1, 2);
    // second_path(0, 0) = (detection_out.row(0) - pt.position_r.row(1)).norm() +
    //                     (detection_out.row(0) - pt.position_r.row(2)).norm();
    // second_path(0, 1) = 1;

    // for (int i = 1; i < detection_out.rows(); ++i) {
    //     bool flag2 = true;

    //     float distance_2 = (detection_out.row(i) - pt.position_r.row(1)).norm() +
    //                         (detection_out.row(i) - pt.position_r.row(2)).norm();
    //     for (int j = 0; j < second_path.rows(); ++j) {
    //         if (std::abs(distance_2 - second_path(j, 0)) < 15) {
    //             second_path(j, 1) += 1;
    //             flag2 = false;
    //             break;
    //         }
    //     }
    //     if (flag2) {
    //         second_path.conservativeResize(second_path.rows() + 1, 2);
    //         second_path.row(second_path.rows() - 1) << distance_2, 1;
    //     }
    // }

    // int num2 = second_path.col(1).maxCoeff();

    // Eigen::MatrixXf First_path, Second_path;

    // for (int i = 0; i < second_path.rows(); ++i) {
    //     bool flag = true;
    //     if (second_path(i, 1) > num2 / 2) {
    //         for (int j = 0; j < Second_path.rows(); ++j) {
    //             if (std::abs(second_path(i, 0) - Second_path(j, 0)) < 15) {
    //                 if (second_path(i, 1) > Second_path(j, 1)) {
    //                     Second_path.row(j) = second_path.row(i);
    //                 }
    //                 flag = false;
    //             }
    //         }
    //         if (flag) {
    //             Second_path.conservativeResize(Second_path.rows() + 1, 2);
    //             Second_path.row(Second_path.rows() - 1) = second_path.row(i);
    //         }
    //     }
    // }

    // Eigen::MatrixXf target_est;

    // for (int i = 0; i < detection_out.rows(); ++i) {

    //     Eigen::VectorXf distance_2(Second_path.rows());
    //     for (int j = 0; j < Second_path.rows(); ++j) {
    //         distance_2(j) = (detection_out.row(i) - pt.position_r.row(1)).norm() +
    //                         (detection_out.row(i) - pt.position_r.row(2)).norm() - Second_path(j, 0);
    //     }

    //     for(int n = 0; n < Second_path.rows(); ++n){
    //         if(distance_2(n) < 15){
    //             target_est.conservativeResize(target_est.rows() + 1, 4);
    //             target_est.row(target_est.rows() - 1) = detection_out.row(i);
    //         }
    //     }
    // }

    // // std::cout << target_est.rows() << std::endl;
    // Eigen::VectorXf Target_est_last;

    // if (target_est.rows() == 0) {
    //     return Eigen::MatrixXf();
    // } else {
    //     // // 获取单个最大值的逻辑（适用于高信噪比场景）
    //     // Eigen::Index maxIndex;
    //     // target_est.col(3).maxCoeff(&maxIndex);
    //     // Target_est_last = target_est.row(maxIndex).head(3);

    //     // 获取多个最大值取均值的逻辑（适用于低信噪比场景）
    //     std::vector<int> maxIndices;
    //     float maxValue = target_est.col(3).maxCoeff();
    //     for(int i = 0; i < target_est.rows(); ++i){
    //         if((target_est(i, 3) - maxValue) < 1e-6){
    //             maxIndices.emplace_back(i);
    //         }
    //     }
    //     std::cout << "Processed Channel Size:\n" << maxIndices.size() << std::endl;
    //     Eigen::MatrixXf sub_matrix(maxIndices.size(), 3);
    //     for(int i = 0; i < maxIndices.size(); ++i){
    //         sub_matrix.row(i) = target_est.row(maxIndices[i]).head(3);
    //     }
    //     Target_est_last = sub_matrix.colwise().mean();
    // }
    // std::cout << "Detected Position Will be shown as below: \n";
    // std::cout << Target_est_last << std::endl;

    // return Target_est_last.head(3);
    // 返回结果(包含精确估计和最强散射点信息)
    Eigen::VectorXf res(13);
    res.setZero();
    res << Target_est_last, detection_out.row(0).transpose();
    return res;
}