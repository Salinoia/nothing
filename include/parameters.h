#pragma once
#include <Eigen/Dense>
#include <cmath>
#include <eigen3/Eigen/Dense>
#include <vector>

/**
 * @class RadarParameter_S
 * @brief 模拟雷达参数配置（头文件完全版，实现隐式内联）
 *
 * 所有成员函数直接在类内实现，默认内联，适合头文件使用。
 */
class RadarParameter_S {
public:
    // ================ 成员变量 ================
    // 基础物理参数
    const float c = 3e8;  // 光速，单位：m/s
    std::vector<float> fc_Factor = {1, 1.0003, 1.0006, 1.0009};  // 载波频率因子
    std::vector<float> fc;  // 载波频率，单位：Hz
    std::vector<float> lambda;  // 波长，单位：m
    const float BandWidth = 10e6;  // 带宽，单位：Hz
    const float SamplePerHz = 2;  // 采样率因子(奈奎斯特采样)

    // 系统配置参数
    const int M = 3;  // 发射通道数
    const int N = 2;  // 接收通道数
    const float EIRP = 36.5;  // 等效全向辐射功率，单位：dB
    const float Gr = 4.5;  // 接收增益，单位：dB
    const float DBF = 25 - 2;  // 数字波束形成增益，单位：dB
    const float RCS = 0.1;  // 雷达截面积，单位：m²

    // 信号处理参数
    float delta_R;  // 距离分辨率，单位：m
    float Fs;  // 采样频率，单位：Hz
    float ts;  // 采样间隔，单位：s
    float RangeCell;  // 距离单元长度，单位：m
    const float ratio = 0.4;  // 占空比
    float PRF;  // 脉冲重复频率，单位：Hz
    float PRI;  // 脉冲重复间隔，单位：s
    float Tp;  // 脉冲宽度，单位：s
    int Q;  // 10ms内积分脉冲数
    int SampleNumber;  // 快时间采样点数
    int L;  // 发射波形采样点数

    // 雷达状态参数
    Eigen::Matrix3f vt;  // 雷达速度矩阵，单位：m/s [3x3]
    Eigen::Matrix3f position;  // 雷达位置矩阵，单位：m [3x3]

    // 噪声参数
    const float kT0 = 4e-21;  // 热噪声密度
    const float Fn = 3;  // 噪声系数
    float NoisePower;  // 噪声功率
    const int Nprot = 3;  // 保护单元数
    const int halfN = 10;  // 参考单元数
    const float pfa = std::pow(10, -1.5);  // 虚警概率
    float threshold;  // 检测门限

    // ================ 成员函数 ================
    /**
     * @brief 构造函数（类内直接实现）
     */
    RadarParameter_S() {
        // 计算载波频率和波长
        for (float factor : fc_Factor) {
            fc.push_back(35e9 * factor);
            lambda.push_back(c / (35e9 * factor));
        }
        // 记于2024/09/16 14.30
        // 改了五天的单弹程序，最后问题还是参数初始化
        // 目标速度反向很早就发现了，但是始终未查看雷达参数反向
        // 当程序算法很早以前就确定了没有问题且强独立程序语境下
        // 程序出现根本不可能出现的错误的时候，排查一切结果都没有问题以后，一定要去看参数

        // 初始化雷达速度矩阵（注意历史速度方向问题）
        vt = (Eigen::Matrix3f() << 385, 475, 275, 385, 475, 275, 385, 475, 275).finished();

        // 初始化雷达位置矩阵
        position = (Eigen::Matrix3f() << 3000, 1000, 3544, 2000, 2950, 3100, 500, 3250, 3500).finished();

        // 计算信号处理参数
        delta_R = c / (2 * BandWidth);
        Fs = SamplePerHz * BandWidth;
        ts = 1 / Fs;
        RangeCell = c * ts / 2;
        PRF = 60e6 / 545;
        PRI = 1 / PRF;
        Tp = ratio * PRI;
        Q = std::floor(PRF * 10e-3);
        SampleNumber = 2 * std::round(0.5 * PRI / ts);
        L = std::round(Tp * Fs);

        // 计算噪声和检测参数
        NoisePower = std::pow(10, Fn / 10) * kT0 * BandWidth;
        threshold = (std::pow(pfa, -1.0 / (2 * halfN)) - 1) * halfN * 2;
    }

    /**
     * @brief 获取速度矩阵（类内直接实现）
     */
    Eigen::Matrix3f getVt() const { return vt; }

    /**
     * @brief 获取位置矩阵（类内直接实现）
     */
    Eigen::Matrix3f getPosition() const { return position; }
};

// 实测雷达参数配置
class RadarParameter_R {
public:
    // 保持原有常量定义方式
    const float Decimation_factor = 4.0f;  // 距离精度抽取率
    const float PRF = 50e3f;  // 脉冲重复频率(Hz)
    const float T_CPI = 10e-3f;  // 相参积累时间(s)
    const float BandWith = 10e6f;  // 信号带宽(Hz)
    const float Fc = 35.14e9f;  // 载频(Hz)
    const float c = 3e8f;  // 光速(m/s)

    // 保持原有矫正因子定义
    const int fd_Correction = 30e3;  // 频率维矫正因子(Hz)
    const int R_Correction = 1150;  // 距离维矫正因子(m)

    // 保持原有变量声明方式
    int Q;  // 积累脉冲数
    float v_fd;  // 多普勒单元(Hz)
    float lambda;  // 波长(m)
    float v_cell;  // 速度单元(m/s)
    float r_cell;  // 距离单元(m)
    double ts;  // 时间精度(s)

    int SampleNumber;  // 采样点数
    Eigen::Matrix3f vt_r;  // 速度矩阵
    Eigen::Matrix3f position_r;  // 位置矩阵

    int M;  // 处理矩阵维度M
    int N;  // 处理矩阵维度N

    /**
     * @brief 构造函数 - 保持与原有代码相同的初始化逻辑
     */
    RadarParameter_R() {
        Q = static_cast<int>(PRF * T_CPI);
        v_fd = PRF / Q;
        lambda = c / Fc;
        v_cell = v_fd * lambda / 2.0f;
        r_cell = Decimation_factor * 2.5f;
        ts = 10.0 / c;

        vt_r = Eigen::Matrix3f::Zero();
        position_r = Eigen::Matrix3f::Zero();

        // 注意：原构造函数未初始化M和N，保持相同行为
    }

    // 保持原有接口
    Eigen::Matrix3f get_vt_r() const { return vt_r; }
    Eigen::Matrix3f get_position_r() const { return position_r; }
};

/**
 * @brief InitializationRadarParameter_R 函数 - 保持与原有完全相同的接口和行为
 */
inline void InitializationRadarParameter_R(RadarParameter_R& pt) {
    // 注意：此函数内部定义的常量不会影响类成员常量
    const float Decimation_factor = 2.0f;  // 距离精度抽取率
    const float PRF = 50e3f;  // 脉冲重复频率(Hz)
    const float T_CPI = 10e-3f;  // 相参积累时间(s)
    const float BandWith = 10e6f;  // 信号带宽(Hz)
    const float Fc = 35.14e9f;  // 载频(Hz)
    const float c = 3e8f;  // 光速(m/s)

    // 矫正因子
    int fd_Correction = 30e3;  // 频率维矫正因子(Hz)
    int R_Correction = 1150;  // 距离维矫正因子(m)

    float Q = PRF * T_CPI;  // 积累脉冲数
    float DeltaFd = PRF / Q;  // 多普勒分辨率
    float lambda = c / Fc;  // 波长
    float DeltaV = DeltaFd * lambda / 2.0f;  // 速度分辨率
    float DeltaR = Decimation_factor * 2.5f;  // 距离分辨率

    pt.M = 3;
    pt.N = 1;
    pt.Q = static_cast<int>(Q);
    pt.v_cell = DeltaV;
    pt.r_cell = DeltaR;
    pt.lambda = lambda;
    pt.v_fd = DeltaFd;

    // 注意：原有函数未修改 ts、SampleNumber、vt_r 和 position_r
}
