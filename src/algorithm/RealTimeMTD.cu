#include <iomanip>

#include "DataPool.h"
#include "parameters.h"
#include "utils.h"
#include "ThreadLogger.h"

/**
 * @brief 打印表格头信息
 * @note 用于输出性能计时表格的表头
 */
void printTableHeader() {
    std::cout << std::left << std::setw(40) << "Function Name" << std::setw(20) << "Execution Time (µs)" << std::endl;
    std::cout << std::setfill('-') << std::setw(60) << "" << std::endl;
    std::cout << std::setfill(' ');
}

/**
 * @brief 打印函数执行时间
 * @param functionName 函数名称
 * @param duration 执行时间(微秒)
 */
void printFunctionTime(const std::string& functionName, std::chrono::microseconds duration) {
    std::cout << std::left << std::setw(40) << functionName << std::setw(20) << duration.count() << std::endl;
}

/**
 * @brief 实时MTD处理主函数
 * @param data0 第一组雷达数据
 * @param data1 第二组雷达数据
 * @return 处理后的目标位置信息
 */
Eigen::VectorXf RealTimeMTD(Modified_DataStruct* data0, Modified_DataStruct* data1) {
    auto pre_start = std::chrono::high_resolution_clock::now();

    // 初始化雷达参数
    RadarParameter_R pt;
    InitializationRadarParameter_R(pt);

    // 定义导弹距离和速度信息矩阵
    Eigen::Matrix3f Missle_Range_Info;
    Eigen::Matrix3f Missle_Speed_Info;

    /*********************** 获取导弹信息 ***********************/
    // 获取弹二(接收站)距离信息(单位转换为米)
    float missle_r1_pos_x = static_cast<float>(data0->self_missle_range_x[2]) / 10;
    float missle_r1_pos_y = static_cast<float>(data0->self_missle_range_y[2]) / 10;
    float missle_r1_pos_z = static_cast<float>(data0->self_missle_range_z[2]) / 10;
    Missle_Range_Info(0, 1) = missle_r1_pos_x;
    Missle_Range_Info(1, 1) = missle_r1_pos_y;
    Missle_Range_Info(2, 1) = missle_r1_pos_z;

    // 获取弹二速度信息(单位转换为米/秒)
    float missle_r1_speed_x = static_cast<float>(data0->self_missle_speed_x[2]) / 100;
    float missle_r1_speed_y = static_cast<float>(data0->self_missle_speed_y[2]) / 100;
    float missle_r1_speed_z = static_cast<float>(data0->self_missle_speed_z[2]) / 100;
    Missle_Speed_Info(1, 0) = missle_r1_speed_x;
    Missle_Speed_Info(1, 1) = missle_r1_speed_y;
    Missle_Speed_Info(1, 2) = missle_r1_speed_z;

    // 获取弹三(发射站1)信息(2024/11/08修改:从data1获取)
    float missle_t1_pos_x = static_cast<float>(data1->side_missle_range_x[2]) / 10;
    float missle_t1_pos_y = static_cast<float>(data1->side_missle_range_y[2]) / 10;
    float missle_t1_pos_z = static_cast<float>(data1->side_missle_range_z[2]) / 10;
    Missle_Range_Info(0, 2) = missle_t1_pos_x;
    Missle_Range_Info(1, 2) = missle_t1_pos_y;
    Missle_Range_Info(2, 2) = missle_t1_pos_z;

    float missle_t1_speed_x = static_cast<float>(data0->side_missle_speed_x[2]) / 100;
    float missle_t1_speed_y = static_cast<float>(data0->side_missle_speed_y[2]) / 100;
    float missle_t1_speed_z = static_cast<float>(data0->side_missle_speed_z[2]) / 100;
    Missle_Speed_Info(2, 0) = missle_t1_speed_x;
    Missle_Speed_Info(2, 1) = missle_t1_speed_y;
    Missle_Speed_Info(2, 2) = missle_t1_speed_z;

    // 获取弹一(发射站2)信息
    float missle_t2_pos_x = static_cast<float>(data1->self_missle_range_x[2]) / 10;
    float missle_t2_pos_y = static_cast<float>(data1->self_missle_range_y[2]) / 10;
    float missle_t2_pos_z = static_cast<float>(data1->self_missle_range_z[2]) / 10;
    Missle_Range_Info(0, 0) = missle_t2_pos_x;
    Missle_Range_Info(1, 0) = missle_t2_pos_y;
    Missle_Range_Info(2, 0) = missle_t2_pos_z;

    float missle_t2_speed_x = static_cast<float>(data1->self_missle_speed_x[2]) / 100;
    float missle_t2_speed_y = static_cast<float>(data1->self_missle_speed_y[2]) / 100;
    float missle_t2_speed_z = static_cast<float>(data1->self_missle_speed_z[2]) / 100;
    Missle_Speed_Info(0, 0) = missle_t2_speed_x;
    Missle_Speed_Info(0, 1) = missle_t2_speed_y;
    Missle_Speed_Info(0, 2) = missle_t2_speed_z;

    /*********************** 获取目标信息 ***********************/
    float target_position_x = static_cast<float>(data0->target_pos_x[2]) / 10;
    float target_position_y = static_cast<float>(data0->target_pos_y[2]) / 10;
    float target_position_z = static_cast<float>(data0->target_pos_z[2]) / 10;
    float3 target_position{target_position_x, target_position_y, target_position_z};

    // 设置雷达参数
    std::array<float, 6> doppler_frequency;
    int M = pt.M;
    int N = pt.N;
    Eigen::Vector3f Target_Position(3);
    pt.position_r = Missle_Range_Info;
    pt.vt_r = Missle_Speed_Info;
    pt.SampleNumber = data0->len[2];
    Target_Position << target_position_x, target_position_y, target_position_z;

    /*********************** 计算距离信息 ***********************/
    std::array<short, 6> range_cell;
    std::array<short, 6> doppler_cell;
    std::array<float, 6> r_range;

    // 计算各通道距离(2024/11/10修改为通用循环)
    for (int j = 0; j < N; ++j) {
        for (int i = 0; i < M; ++i) {
            r_range[j * M + i] = (Missle_Range_Info.col(j * M + i) - Target_Position).norm();
        }
    }

    // 计算修正后的距离单元(3T1R配置)
    std::array<float, 6> r_range_calculated;
    for (int j = 0; j < N; ++j) {
        for (int i = 0; i < M; ++i) {
            // 3T1R接收站是弹二
            r_range_calculated[j * M + i] = std::fmod(r_range[j * M + i] + r_range[j * M + 1], 6000.0f) / 2;

            // 2024/11/26 调整时间延迟补偿
            if (i == 0)
                r_range_calculated[j * M + i] += 1130.0f + 5.0f;
            if (i == 1)
                r_range_calculated[j * M + i] += 1070.0f - 5.0f;
            if (i == 2)
                r_range_calculated[j * M + i] += 1065.0f + 5.0f;

            range_cell[j * M + i] = std::round(r_range_calculated[j * M + i] / 5.0f);
        }
    }

    /*********************** 计算多普勒信息 ***********************/
    // 计算真实多普勒频率
    std::array<float, 6> real_fd;
    std::array<float, 6> corrections = {29.7e3, 29.7e3, 44.5e3};

    for (int j = 0; j < N; ++j) {
        for (int i = 0; i < M; ++i) {
            // 计算目标到发射站和接收站的距离
            float R_T = (Missle_Range_Info.col(i) - Target_Position).norm();
            float R_R = (Missle_Range_Info.col(1) - Target_Position).norm();  // 3T1R接收站是弹二

            // 计算方向向量和多普勒频率
            Eigen::Vector3f S_T = (Missle_Range_Info.col(i) - Target_Position) / R_T;
            Eigen::Vector3f S_R = (Missle_Range_Info.col(1) - Target_Position) / R_R;
            float Fd = -((Missle_Speed_Info.row(i).dot(S_T)) + (Missle_Speed_Info.row(1).dot(S_R))) / pt.lambda;
            doppler_frequency[j * M + i] = Fd;
        }
    }

    // 处理多普勒频率(2024/11/09修改)
    for (int j = 0; j < N; ++j) {
        for (int i = 0; i < M; ++i) {
            // 处理负频率
            float real_fd_orin = std::fmod(doppler_frequency[j * M + i], 50000.0f);
            if (real_fd_orin < 0)
                real_fd_orin += 50e3;

            // 计算多普勒单元号
            real_fd[j * M + i] = std::fmod(corrections[j * M + i] - real_fd_orin, 50000.0f);
            doppler_cell[j * M + i] = std::floor(real_fd[j * M + i] / (pt.PRF / pt.Q));

            // FFT移位
            if (doppler_cell[j * M + i] <= (pt.Q / 2))
                doppler_cell[j * M + i] += pt.Q / 2;
            else
                doppler_cell[j * M + i] -= pt.Q / 2;
        }
    }

    auto pre_end = std::chrono::high_resolution_clock::now();
    auto pre_duration = std::chrono::duration_cast<std::chrono::microseconds>(pre_end - pre_start);

    /*********************** MTD处理 ***********************/
    // 准备MTD处理数据
    __half* MFout = data0->pri_data_sum_flat.data();
    __half* d_MFout;
    int numElements = MY_ROWS * PROCESS_SIZE * 3;
    cudaMalloc(&d_MFout, sizeof(half) * numElements * 2);
    cudaMemcpy(d_MFout, MFout, sizeof(__half) * numElements * 2, cudaMemcpyHostToDevice);

    // 执行MTD处理
    std::vector<float> MTDabsout;
    MTDabsout.resize(numElements);
    auto MTD_start = std::chrono::high_resolution_clock::now();
    MTD_CUDA_SIM_2D_C_Style(d_MFout, MTDabsout.data(), MY_ROWS, 3 * PROCESS_SIZE);
    auto MTD_end = std::chrono::high_resolution_clock::now();
    auto MTD_time = std::chrono::duration_cast<std::chrono::microseconds>(MTD_end - MTD_start);

    /*********************** 后处理 ***********************/
    auto process_start = std::chrono::high_resolution_clock::now();
    Eigen::VectorXf processed_data = RD_LH_MTD_cut_re_C_Style(target_position, doppler_frequency, MTDabsout.data(), pt);
    auto process_end = std::chrono::high_resolution_clock::now();
    auto process_time = std::chrono::duration_cast<std::chrono::microseconds>(process_end - process_start);

    /*********************** 输出性能信息 ***********************/
    printTableHeader();
    printFunctionTime("Pre Operation Time", pre_duration);
    printFunctionTime("MTD_CUDA_SIM_2D_C_Style", MTD_time);
    printFunctionTime("RD_LH_MTD_cut_re_C_Style", process_time);

    // 清理资源
    // delete[] MTDabsout;
    cudaFree(d_MFout);

    return processed_data;
}

void MTDProcess(Modified_DataStruct* data) {
    /*********************** MTD处理 ***********************/
    // 准备MTD处理数据
    __half* MFout = data->pri_data_sum_flat.data();
    __half* d_MFout;
    int numElements = MY_ROWS * PROCESS_SIZE * 3;
    // cudaMalloc(&d_MFout, sizeof(half) * numElements * 2);
    cudaHostAlloc(&d_MFout, sizeof(half) * numElements * 2, cudaHostAllocDefault);
    cudaMemcpy(d_MFout, MFout, sizeof(__half) * numElements * 2, cudaMemcpyHostToDevice);

    // 执行MTD处理
    // float* MTDabsout = new float[numElements];
    auto MTD_start = std::chrono::high_resolution_clock::now();
    // MTD_CUDA_SIM_2D_C_Style(d_MFout, MTDabsout, MY_ROWS, 3 * PROCESS_SIZE);
    MTD_CUDA_SIM_2D_C_Style(d_MFout, data->MTDabsout.data(), MY_ROWS, 3 * PROCESS_SIZE);

    // cudaFree(d_MFout);
    cudaFreeHost(d_MFout);
    auto MTD_end = std::chrono::high_resolution_clock::now();
    auto MTD_time = std::chrono::duration_cast<std::chrono::microseconds>(MTD_end - MTD_start);

    /*********************** 输出性能信息 ***********************/
    printTableHeader();
    printFunctionTime("MTD_CUDA_SIM_2D_C_Style", MTD_time);
}



/**
 * @brief 实时MTD处理主函数
 * @param data0 第一组雷达数据
 * @param data1 第二组雷达数据
 * @return 处理后的目标位置信息
 */
Eigen::VectorXf RealTime_RD_LH(Modified_DataStruct* data0, Modified_DataStruct* data1) {
    auto pre_start = std::chrono::high_resolution_clock::now();

    // 初始化雷达参数
    RadarParameter_R pt;
    InitializationRadarParameter_R(pt);

    // 定义导弹距离和速度信息矩阵
    Eigen::Matrix3f Missle_Range_Info;
    Eigen::Matrix3f Missle_Speed_Info;

    /*********************** 获取导弹信息 ***********************/
    // 获取弹二(接收站)距离信息(单位转换为米)
    float missle_r1_pos_x = static_cast<float>(data0->self_missle_range_x[2]) / 10;
    float missle_r1_pos_y = static_cast<float>(data0->self_missle_range_y[2]) / 10;
    float missle_r1_pos_z = static_cast<float>(data0->self_missle_range_z[2]) / 10;
    Missle_Range_Info(0, 1) = missle_r1_pos_x;
    Missle_Range_Info(1, 1) = missle_r1_pos_y;
    Missle_Range_Info(2, 1) = missle_r1_pos_z;

    // 获取弹二速度信息(单位转换为米/秒)
    float missle_r1_speed_x = static_cast<float>(data0->self_missle_speed_x[2]) / 100;
    float missle_r1_speed_y = static_cast<float>(data0->self_missle_speed_y[2]) / 100;
    float missle_r1_speed_z = static_cast<float>(data0->self_missle_speed_z[2]) / 100;
    Missle_Speed_Info(1, 0) = missle_r1_speed_x;
    Missle_Speed_Info(1, 1) = missle_r1_speed_y;
    Missle_Speed_Info(1, 2) = missle_r1_speed_z;

    // 获取弹三(发射站1)信息(2024/11/08修改:从data1获取)
    float missle_t1_pos_x = static_cast<float>(data1->side_missle_range_x[2]) / 10;
    float missle_t1_pos_y = static_cast<float>(data1->side_missle_range_y[2]) / 10;
    float missle_t1_pos_z = static_cast<float>(data1->side_missle_range_z[2]) / 10;
    Missle_Range_Info(0, 2) = missle_t1_pos_x;
    Missle_Range_Info(1, 2) = missle_t1_pos_y;
    Missle_Range_Info(2, 2) = missle_t1_pos_z;

    float missle_t1_speed_x = static_cast<float>(data0->side_missle_speed_x[2]) / 100;
    float missle_t1_speed_y = static_cast<float>(data0->side_missle_speed_y[2]) / 100;
    float missle_t1_speed_z = static_cast<float>(data0->side_missle_speed_z[2]) / 100;
    Missle_Speed_Info(2, 0) = missle_t1_speed_x;
    Missle_Speed_Info(2, 1) = missle_t1_speed_y;
    Missle_Speed_Info(2, 2) = missle_t1_speed_z;

    // 获取弹一(发射站2)信息
    float missle_t2_pos_x = static_cast<float>(data1->self_missle_range_x[2]) / 10;
    float missle_t2_pos_y = static_cast<float>(data1->self_missle_range_y[2]) / 10;
    float missle_t2_pos_z = static_cast<float>(data1->self_missle_range_z[2]) / 10;
    Missle_Range_Info(0, 0) = missle_t2_pos_x;
    Missle_Range_Info(1, 0) = missle_t2_pos_y;
    Missle_Range_Info(2, 0) = missle_t2_pos_z;

    float missle_t2_speed_x = static_cast<float>(data1->self_missle_speed_x[2]) / 100;
    float missle_t2_speed_y = static_cast<float>(data1->self_missle_speed_y[2]) / 100;
    float missle_t2_speed_z = static_cast<float>(data1->self_missle_speed_z[2]) / 100;
    Missle_Speed_Info(0, 0) = missle_t2_speed_x;
    Missle_Speed_Info(0, 1) = missle_t2_speed_y;
    Missle_Speed_Info(0, 2) = missle_t2_speed_z;

    /*********************** 获取目标信息 ***********************/
    float target_position_x = static_cast<float>(data0->target_pos_x[2]) / 10;
    float target_position_y = static_cast<float>(data0->target_pos_y[2]) / 10;
    float target_position_z = static_cast<float>(data0->target_pos_z[2]) / 10;
    float3 target_position{target_position_x, target_position_y, target_position_z};

    // 设置雷达参数
    std::array<float, 6> doppler_frequency;
    int M = pt.M;
    int N = pt.N;
    Eigen::Vector3f Target_Position(3);
    pt.position_r = Missle_Range_Info;
    pt.vt_r = Missle_Speed_Info;
    pt.SampleNumber = data0->len[2];
    Target_Position << target_position_x, target_position_y, target_position_z;

    /*********************** 计算距离信息 ***********************/
    std::array<short, 6> range_cell;
    std::array<short, 6> doppler_cell;
    std::array<float, 6> r_range;

    // 计算各通道距离(2024/11/10修改为通用循环)
    for (int j = 0; j < N; ++j) {
        for (int i = 0; i < M; ++i) {
            r_range[j * M + i] = (Missle_Range_Info.col(j * M + i) - Target_Position).norm();
        }
    }

    // 计算修正后的距离单元(3T1R配置)
    std::array<float, 6> r_range_calculated;
    for (int j = 0; j < N; ++j) {
        for (int i = 0; i < M; ++i) {
            // 3T1R接收站是弹二
            r_range_calculated[j * M + i] = std::fmod(r_range[j * M + i] + r_range[j * M + 1], 6000.0f) / 2;

            // 2024/11/26 调整时间延迟补偿
            if (i == 0) r_range_calculated[j * M + i] += 1130.0f + 5.0f;
            if (i == 1) r_range_calculated[j * M + i] += 1070.0f - 5.0f;
            if (i == 2) r_range_calculated[j * M + i] += 1065.0f + 5.0f;

            range_cell[j * M + i] = std::round(r_range_calculated[j * M + i] / 5.0f);
        }
    }

    /*********************** 计算多普勒信息 ***********************/
    // 计算真实多普勒频率
    std::array<float, 6> real_fd;
    std::array<float, 6> corrections = {29.7e3, 29.7e3, 44.5e3};

    for (int j = 0; j < N; ++j) {
        for (int i = 0; i < M; ++i) {
            // 计算目标到发射站和接收站的距离
            float R_T = (Missle_Range_Info.col(i) - Target_Position).norm();
            float R_R = (Missle_Range_Info.col(1) - Target_Position).norm();  // 3T1R接收站是弹二

            // 计算方向向量和多普勒频率
            Eigen::Vector3f S_T = (Missle_Range_Info.col(i) - Target_Position) / R_T;
            Eigen::Vector3f S_R = (Missle_Range_Info.col(1) - Target_Position) / R_R;
            float Fd = -((Missle_Speed_Info.row(i).dot(S_T)) + (Missle_Speed_Info.row(1).dot(S_R))) / pt.lambda;
            doppler_frequency[j * M + i] = Fd;
        }
    }

    // 处理多普勒频率(2024/11/09修改)
    for (int j = 0; j < N; ++j) {
        for (int i = 0; i < M; ++i) {
            // 处理负频率
            float real_fd_orin = std::fmod(doppler_frequency[j * M + i], 50000.0f);
            if (real_fd_orin < 0) real_fd_orin += 50e3;

            // 计算多普勒单元号
            real_fd[j * M + i] = std::fmod(corrections[j * M + i] - real_fd_orin, 50000.0f);
            doppler_cell[j * M + i] = std::floor(real_fd[j * M + i] / (pt.PRF / pt.Q));

            // FFT移位
            if (doppler_cell[j * M + i] <= (pt.Q / 2))
                doppler_cell[j * M + i] += pt.Q / 2;
            else
                doppler_cell[j * M + i] -= pt.Q / 2;
        }
    }

    auto pre_end = std::chrono::high_resolution_clock::now();
    auto pre_duration = std::chrono::duration_cast<std::chrono::microseconds>(pre_end - pre_start);

    

    /*********************** 后处理 ***********************/
    auto process_start = std::chrono::high_resolution_clock::now();
    // Eigen::VectorXf processed_data = RD_LH_MTD_cut_re_C_Style(target_position, doppler_frequency, MTDabsout, pt);
    Eigen::VectorXf processed_data = RD_LH_MTD_cut_re_C_Style(target_position, doppler_frequency, data0 -> MTDabsout.data(), pt);
    auto process_end = std::chrono::high_resolution_clock::now();
    auto process_time = std::chrono::duration_cast<std::chrono::microseconds>(process_end - process_start);

    /*********************** 输出性能信息 ***********************/
    printTableHeader();
    printFunctionTime("Pre Operation Time", pre_duration);
    // printFunctionTime("MTD_CUDA_SIM_2D_C_Style", MTD_time);
    printFunctionTime("RD_LH_MTD_cut_re_C_Style", process_time);

    // 清理资源
    // delete[] MTDabsout;

    return processed_data;
}


Eigen::VectorXf RealTime_RD_LH(ParseProcessBlock* data0, ParseProcessBlock* data1) {
    RadarParameter_R pt;
    InitializationRadarParameter_R(pt);
    // 定义导弹距离和速度信息矩阵
    Eigen::Matrix3f Missile_Range_Info;
    Eigen::Matrix3f Missile_Speed_Info;

    /*********************** 获取导弹信息 ***********************/
    // 获取弹二(接收站)距离信息(单位转换为米)
    float missile_r1_pos_x = static_cast<float>(data0->prtInfo[0].self_missile_range_x) / 10;
    float missile_r1_pos_y = static_cast<float>(data0->prtInfo[0].self_missile_range_y) / 10;
    float missile_r1_pos_z = static_cast<float>(data0->prtInfo[0].self_missile_range_z) / 10;
    Missile_Range_Info(0, 1) = missile_r1_pos_x;
    Missile_Range_Info(1, 1) = missile_r1_pos_y;
    Missile_Range_Info(2, 1) = missile_r1_pos_z;

    // 获取弹二速度信息(单位转换为米/秒)
    float missile_r1_speed_x = static_cast<float>(data0->prtInfo[0].self_missile_speed_x) / 100;
    float missile_r1_speed_y = static_cast<float>(data0->prtInfo[0].self_missile_speed_y) / 100;
    float missile_r1_speed_z = static_cast<float>(data0->prtInfo[0].self_missile_speed_z) / 100;
    Missile_Speed_Info(1, 0) = missile_r1_speed_x;
    Missile_Speed_Info(1, 1) = missile_r1_speed_y;
    Missile_Speed_Info(1, 2) = missile_r1_speed_z;

    // 获取弹三(发射站1)信息(2024/11/08修改:从data1获取)
    float missile_t1_pos_x = static_cast<float>(data1->prtInfo[0].side_missile_range_x) / 10;
    float missile_t1_pos_y = static_cast<float>(data1->prtInfo[0].side_missile_range_y) / 10;
    float missile_t1_pos_z = static_cast<float>(data1->prtInfo[0].side_missile_range_z) / 10;
    Missile_Range_Info(0, 2) = missile_t1_pos_x;
    Missile_Range_Info(1, 2) = missile_t1_pos_y;
    Missile_Range_Info(2, 2) = missile_t1_pos_z;

    float missile_t1_speed_x = static_cast<float>(data0->prtInfo[0].side_missile_speed_x) / 100;
    float missile_t1_speed_y = static_cast<float>(data0->prtInfo[0].side_missile_speed_y) / 100;
    float missile_t1_speed_z = static_cast<float>(data0->prtInfo[0].side_missile_speed_z) / 100;
    Missile_Speed_Info(2, 0) = missile_t1_speed_x;
    Missile_Speed_Info(2, 1) = missile_t1_speed_y;
    Missile_Speed_Info(2, 2) = missile_t1_speed_z;

    // 获取弹一(发射站2)信息
    float missile_t2_pos_x = static_cast<float>(data1->prtInfo[0].self_missile_range_x) / 10;
    float missile_t2_pos_y = static_cast<float>(data1->prtInfo[0].self_missile_range_y) / 10;
    float missile_t2_pos_z = static_cast<float>(data1->prtInfo[0].self_missile_range_z) / 10;
    Missile_Range_Info(0, 0) = missile_t2_pos_x;
    Missile_Range_Info(1, 0) = missile_t2_pos_y;
    Missile_Range_Info(2, 0) = missile_t2_pos_z;

    float missile_t2_speed_x = static_cast<float>(data1->prtInfo[0].self_missile_speed_x) / 100;
    float missile_t2_speed_y = static_cast<float>(data1->prtInfo[0].self_missile_speed_y) / 100;
    float missile_t2_speed_z = static_cast<float>(data1->prtInfo[0].self_missile_speed_z) / 100;
    Missile_Speed_Info(0, 0) = missile_t2_speed_x;
    Missile_Speed_Info(0, 1) = missile_t2_speed_y;
    Missile_Speed_Info(0, 2) = missile_t2_speed_z;

    /*********************** 获取目标信息 ***********************/
    float target_position_x = static_cast<float>(data0->prtInfo[0].target_pos_x) / 10;
    float target_position_y = static_cast<float>(data0->prtInfo[0].target_pos_y) / 10;
    float target_position_z = static_cast<float>(data0->prtInfo[0].target_pos_z) / 10;
    float3 target_position{target_position_x, target_position_y, target_position_z};

    // 设置雷达参数
    std::array<float, 6> doppler_frequency;
    int M = pt.M;
    int N = pt.N;
    Eigen::Vector3f Target_Position(3);
    pt.position_r = Missile_Range_Info;
    pt.vt_r = Missile_Speed_Info;
    pt.SampleNumber = data0->prtInfo[0].singlePRILen;
    Target_Position << target_position_x, target_position_y, target_position_z;

    /*********************** 计算距离信息 ***********************/
    std::array<short, 6> range_cell;
    std::array<short, 6> doppler_cell;
    std::array<float, 6> r_range;

    // 计算各通道距离(2024/11/10修改为通用循环)
    for (int j = 0; j < N; ++j) {
        for (int i = 0; i < M; ++i) {
            r_range[j * M + i] = (Missile_Range_Info.col(j * M + i) - Target_Position).norm();
        }
    }

    // 计算修正后的距离单元(3T1R配置)
    std::array<float, 6> r_range_calculated;
    for (int j = 0; j < N; ++j) {
        for (int i = 0; i < M; ++i) {
            // 3T1R接收站是弹二
            r_range_calculated[j * M + i] = std::fmod(r_range[j * M + i] + r_range[j * M + 1], 6000.0f) / 2;

            // 2024/11/26 调整时间延迟补偿
            if (i == 0) r_range_calculated[j * M + i] += 1130.0f + 5.0f;
            if (i == 1) r_range_calculated[j * M + i] += 1070.0f - 5.0f;
            if (i == 2) r_range_calculated[j * M + i] += 1065.0f + 5.0f;

            range_cell[j * M + i] = std::round(r_range_calculated[j * M + i] / 5.0f);
        }
    }

    /*********************** 计算多普勒信息 ***********************/
    // 计算真实多普勒频率
    std::array<float, 6> real_fd;
    std::array<float, 6> corrections = {29.7e3, 29.7e3, 44.5e3};

    for (int j = 0; j < N; ++j) {
        for (int i = 0; i < M; ++i) {
            // 计算目标到发射站和接收站的距离
            float R_T = (Missile_Range_Info.col(i) - Target_Position).norm();
            float R_R = (Missile_Range_Info.col(1) - Target_Position).norm();  // 3T1R接收站是弹二

            // 计算方向向量和多普勒频率
            Eigen::Vector3f S_T = (Missile_Range_Info.col(i) - Target_Position) / R_T;
            Eigen::Vector3f S_R = (Missile_Range_Info.col(1) - Target_Position) / R_R;
            float Fd = -((Missile_Speed_Info.row(i).dot(S_T)) + (Missile_Speed_Info.row(1).dot(S_R))) / pt.lambda;
            doppler_frequency[j * M + i] = Fd;
        }
    }

    // 处理多普勒频率(2024/11/09修改)
    for (int j = 0; j < N; ++j) {
        for (int i = 0; i < M; ++i) {
            // 处理负频率
            float real_fd_orin = std::fmod(doppler_frequency[j * M + i], 50000.0f);
            if (real_fd_orin < 0) real_fd_orin += 50e3;

            // 计算多普勒单元号
            real_fd[j * M + i] = std::fmod(corrections[j * M + i] - real_fd_orin, 50000.0f);
            doppler_cell[j * M + i] = std::floor(real_fd[j * M + i] / (pt.PRF / pt.Q));

            // FFT移位
            if (doppler_cell[j * M + i] <= (pt.Q / 2))
                doppler_cell[j * M + i] += pt.Q / 2;
            else
                doppler_cell[j * M + i] -= pt.Q / 2;
        }
    }
    Eigen::VectorXf processed_data = RD_LH_MTD_cut_re_C_Style(target_position, doppler_frequency, data0->MTDAbsOut, pt);
    return processed_data;
}