#include <utils.h>

/**
 * @brief 判断当前系统是否为小端字节序
 * @return true 如果是小端序，false 如果是大端序
 */
bool isLittleEndian() {
    uint16_t num = 1;
    return *(reinterpret_cast<uint8_t*>(&num)) == 1;
}

/**
 * @brief 交换uint16_t的字节序（大端转小端或小端转大端）
 * @param val 要交换的16位无符号整数
 * @return 交换后的16位无符号整数
 */
uint16_t swapEndian(uint16_t val) {
    return (val >> 8) | (val << 8);
}

/**
 * @brief 从字节数组读取数据并转换为uint16_t向量
 * @param byteArray 输入的字节数组
 * @param data_16bitlen 数据长度（以16bit为单位）
 * @return 包含转换后数据的vector<uint16_t>
 */
std::vector<uint16_t> readFromByteArray(const char* byteArray, size_t data_16bitlen) {
    std::vector<uint16_t> data(data_16bitlen);

    // printf("U08 data:\n");
    // for(int c = 0; c < 32; c++){
    //     printf("0x%02X ", byteArray[c]);
    // }
    // printf("\n");
    // 将字节数组的数据复制到vector中
    std::memcpy(data.data(), byteArray, data_16bitlen * sizeof(uint16_t));
    // printf("U16data:\n");
    // for(int c = 0; c < 16; c++){
    //     printf("0x%04X ", data[c]);
    // }
    // printf("\n");

    // 如果当前系统不是小端序，则需要对数据进行字节序转换
    if (!isLittleEndian()) {
        for (size_t i = 0; i < data_16bitlen; ++i) {
            data[i] = swapEndian(data[i]);
        }
    }

    return data;
}

/**
 * @brief 将24位无符号整数转换为有符号整数
 * @param Origin 24位无符号整数
 * @return 转换后的有符号整数
 */
int transform_Unsigned24Int_To_Int(uint32_t Origin) {
    int max_24bit_signed_val = std::pow(2, 23);
    if (Origin > max_24bit_signed_val) {
        return Origin - std::pow(2, 24);  // 处理负数
    } else {
        return Origin;  // 正数直接返回
    }
}

void WriteMatlabBin(const std::string& filename,  const cuFloatComplex* data,  int rows, int cols) 
{
    // 新增指针有效性验证
    if (data == nullptr) {
        std::cerr << "Error: Data pointer is null!" << std::endl;
        exit(EXIT_FAILURE);
    }

    // 通过维度计算数据量
    const size_t num_elements = rows * cols;

    // 维度合理性验证（替换原vector大小检查）
    if (rows <= 0 || cols <= 0) {
        std::cerr << "Error: Invalid dimensions. rows: " << rows
                 << ", cols: " << cols << std::endl;
        exit(EXIT_FAILURE);
    }

    // 打开文件（保持原有逻辑）
    std::ofstream out(filename, std::ios::binary | std::ios::trunc);
    if (!out.is_open()) {
        std::cerr << "Error: Cannot create output file: " << filename << std::endl;
        exit(EXIT_FAILURE);
    }

    // 构建交错数据（直接操作指针）
    std::vector<float> interleaved(2 * num_elements);
    for (size_t i = 0; i < num_elements; ++i) {
        interleaved[2*i] = data[i].x;    // 实部
        interleaved[2*i + 1] = data[i].y; // 虚部
    }

    // 写入文件（保持原有逻辑）
    out.write(reinterpret_cast<const char*>(interleaved.data()),
             interleaved.size() * sizeof(float));

    // 检查写入状态（保持原有逻辑）
    if (!out.good()) {
        std::cerr << "Error: Failed during file writing!" << std::endl;
        exit(EXIT_FAILURE);
    }
    out.close();
}


void ReadMatlabBin(const std::string& filename, cuFloatComplex* data, int rows, int cols)
{
    std::ifstream in(filename, std::ios::binary);
    if (!in) {
        std::cerr << "Error: Cannot open file " << filename << std::endl;
        exit(1);
    }

    // 计算预期文件大小（复数数量 x 2个float）
    const size_t expected_size = 2 * rows * cols * sizeof(float);
    in.seekg(0, std::ios::end);
    size_t actual_size = in.tellg();
    in.seekg(0, std::ios::beg);

    if (actual_size != expected_size) {
        std::cerr << "Error: File size mismatch. Expected " << expected_size
        << " bytes, got " << actual_size << " bytes." << std::endl;
        exit(1);
    }

    // 读取交替存储的实部虚部数据
    std::vector<float> interleaved_data(2 * rows * cols);
    in.read(reinterpret_cast<char*>(interleaved_data.data()), actual_size);

    // 重建复数数组（直接填充用户提供的指针）
    for (int i = 0; i < rows * cols; ++i) {
        data[i] = make_cuFloatComplex(
            interleaved_data[2*i],      // 实部
            interleaved_data[2*i + 1]   // 虚部
        );
    }

    // 验证输出
    std::cout << "BIn文件前三个读取数据为:\n";
    for (int i = 0; i < 5; ++i) {
      printf("    [%d] (%.6f, %.6f)\n", i, data[i].x, data[i].y);
    }
}



/**
 * @brief 读取二进制文件内容到缓冲区
 *
 * @param filename 文件名
 * @param data_16bitlen 数据长度（以16bit为单位）
 * @param buffer 输出缓冲区
 * @param flag 读取模式标志：true表示读取1倍长度，false表示读取3倍长度
 */
void readBinaryFile(const std::string& filename, size_t data_16bitlen, char* buffer, bool flag) {
    // 以二进制模式打开文件
    std::ifstream infile(filename, std::ios::binary);
    if (!infile) {
        std::cerr << "无法打开文件: " << filename << std::endl;
        return;
    }

    // 获取文件大小
    infile.seekg(0, std::ios::end);
    size_t fileSize = infile.tellg();
    infile.seekg(0, std::ios::beg);
    std::cout << "文件大小: " << fileSize << " 字节" << std::endl;

    // 根据标志决定读取的数据量
    if (flag) {
        infile.read(buffer, data_16bitlen * sizeof(uint16_t));  // 读取1倍长度的uint16_t数据
    } else {
        infile.read(buffer, 3 * data_16bitlen * sizeof(uint16_t));  // 读取3倍长度的uint16_t数据
    }

    infile.close();
}

/**
 * @brief 帧解析函数（C风格数组处理）
 * @param dataArray 输入数据数组
 * @param data_16bitlen 数据长度（以16bit为单位）
 * @param data 输出数据存储结构体指针
 */
void frameParser_C_Style(char* dataArray, size_t data_16bitlen, Modified_DataStruct* data) {
    // 参数有效性检查
    if (!dataArray || data_16bitlen < 4 || !data) {
        std::cerr << "Invalid input parameters" << std::endl;
        return;
    }

    // printf("U08 data:\n");
    // for(int c = 0; c < 32; c++){
    //     printf("0x%02X ", dataArray[c]);
    // }
    // printf("\n");

    // 读取并转换数据，处理字节序
    // 大小端转换(没有必要)
    std::vector<uint16_t> adata = readFromByteArray(dataArray, data_16bitlen);
    if (adata.empty()) {
        std::cerr << "读取失败或数据为空" << std::endl;
        return;
    }

    // printf("U16data:\n");
    // for(int c = 0; c < 16; c++){
    //     printf("0x%04X ", adata[c]);
    // }
    // printf("\n");

    // 初始化变量
    size_t start_index = 0;
    // 单个PRI的数据长度
    size_t prf_range_num = 0;
    size_t data_prf_fram_len_16bit = 112;
    bool frame_header_found = false;

    // 寻找帧头（0xBABA）
    for (size_t i = 0; i < data_16bitlen; ++i) {
        if (adata[i] == 0xBABA) {
            start_index = i;
            prf_range_num = (adata[i + 4] + 1) * 8;                 // 单个PRI的数据长度
            size_t data_prf_fram_len_byte = ((adata[i + 4] + 1) * 8 * 4 * 5 + 2 * 32);
            // printf("[frameParser_C_Style]:single prf data len 0x%02X prf frame data len %d\n", adata[i + 4], data_prf_fram_len_byte);
            data_prf_fram_len_16bit = data_prf_fram_len_byte / 2;
            frame_header_found = true;
            break;
        }
    }

    // 检查是否找到有效帧头
    if (!frame_header_found || data_prf_fram_len_16bit == 112) {
        std::cout << "数据流错误，请断电重新测试" << std::endl;
    }

    // 检查数据长度是否足够
    size_t count = adata.size();
    if (count < data_prf_fram_len_16bit) {
        std::cerr << "count 小于 data_prf_fram_len_16bit,无法处理" << std::endl;
    }

    // 计算总帧数
    data_16bitlen = count - data_prf_fram_len_16bit;
    size_t prf_frame_total = (data_16bitlen / data_prf_fram_len_16bit) - 1;

    // 查找帧头索引
    std::vector<size_t> buffer_headindex;
    int plus_count = 500;  // 500 -> 1500
    // 取第1000-1499帧，放入buffer_headindex
    for (size_t i = 0; i < data_16bitlen - 3; ++i) {
        if (adata[i] == 0xBABA && adata[i + 1] == 0xBABA && adata[i + 2] == 0xBABA && adata[i + 3] == 0xBABA && plus_count) {
            plus_count--;
            if (plus_count >= 1 && plus_count <= MY_ROWS) {
                buffer_headindex.push_back(i);
            } else {
                break;
            }
        }
    }
    plus_count = 0;

    // 检查是否找到帧头
    if (buffer_headindex.empty()) {
        std::cerr << "未找到帧头" << std::endl;
    }

    // 初始化处理变量
    int interval = MY_ROWS / FIXED_SIZE;
    int16_t temp_re;
    int16_t temp_im;
    // 定义各通道偏移量
    size_t offset_150m = prf_range_num * 2;
    size_t offset_210m = prf_range_num * 4;
    size_t offset_180mzai = prf_range_num * 6;
    size_t offset_180mele = prf_range_num * 8;
    // 定义和通道矩阵偏移量
    size_t sum_offset_180m = 0;
    size_t sum_offset_150m = MY_SIZE * MY_ROWS * 2;
    size_t sum_offset_210m = MY_SIZE * MY_ROWS * 4;

    // 处理每一帧数据
    for (size_t i = 0; i < MY_ROWS; ++i) {
        size_t data_buffer_index = buffer_headindex[i];

        // 检查索引边界
        if (data_buffer_index + prf_range_num * 8 + 64 >= adata.size()) {
            std::cerr << "访问越界，越界时的帧标识信息为第 " << data_buffer_index << " 帧" << std::endl;
            break;
        }

        // 处理间隔帧的元数据
        if ((i + 1) % (interval) == 0) {
            // 提取并存储各种参数（雷达ID、PRT计数、CPI计数等）
            // 单个PRI的数据长度 10Bytes
            data->len[(i + 1) / interval] = (adata[data_buffer_index + 4] + 1) * 8;  // 10Bytes
            // 雷达ID 12Bytes
            data->radarID[(i + 1) / interval] = adata[data_buffer_index + 5];  // 12Bytes
            // PRT计数 14Bytes
            data->prtcnt[(i + 1) / interval] = adata[data_buffer_index + 6];  // 14Bytes
            // CPI计数 16Bytes
            data->cpicnt[(i + 1) / interval] = adata[data_buffer_index + 7];  // 16Bytes
            // 波形索引 18Bytes
            data->waveindex[(i + 1) / interval] = adata[data_buffer_index + 8];  // 18 Bytes
            // 数据抽取率 20Bytes
            data->downsample_factor[(i + 1) / interval] = adata[data_buffer_index + 9];  // 20Bytes

            // 提取并转换导弹姿态信息（方位角、俯仰角、翻滚角等）

            printf("-----------------------------------------------------------------------------------------------------\n");
            printf("CPI count[0x%X][%lld]\n", data->cpicnt[(i + 1) / interval], pthread_self());
            // printf("U16data:\n");
            for(int c = data_buffer_index; c < data_buffer_index + 16; c++){
                printf("0x%04X ", adata[c]);
            }
            printf("\n");
            printf("[frameParser_C_Style]:before trans[0x%04X][0x%04X]\n", adata[data_buffer_index + 10], adata[data_buffer_index + 11]);
            printf("[frameParser_C_Style]:before trans[0x%02X][0x%02X][0x%02X][0x%02X]\n", 
                adata[data_buffer_index + 10] >> 8, adata[data_buffer_index + 10] & 0xFF, adata[data_buffer_index + 11] >> 8, adata[data_buffer_index + 11] & 0xFF);

            // self_missle_azi
            // 航向角
            uint32_t self_missle_azi = std::fmod(adata[data_buffer_index + 11], 256) * 65536 + adata[data_buffer_index + 10];  // 23Bytes
            printf("[frameParser_C_Style]:temp trans[0x%08X]\n", self_missle_azi);
            data->self_missle_azi[(i + 1) / interval] = transform_Unsigned24Int_To_Int(self_missle_azi);
            printf("[frameParser_C_Style]:after trans[0x%08X]\n", data->self_missle_azi[(i + 1) / interval]);

            // self_missle_ele
            uint32_t self_missle_ele = adata[data_buffer_index + 12] * 256 + adata[data_buffer_index + 11] / 256;  // 25Bytes? 26Bytes? Is Here 2Bytes or 3Bytes？
            data->self_missle_ele[(i + 1) / interval] = transform_Unsigned24Int_To_Int(self_missle_ele);

            // self_missle_roll
            uint32_t self_missle_roll = std::fmod(adata[data_buffer_index + 14], 256) * 65536 + adata[data_buffer_index + 13];  // 29Bytes
            data->self_missle_roll[(i + 1) / interval] = transform_Unsigned24Int_To_Int(self_missle_roll);

            // target_pos_x
            uint32_t self_missle_range_x = adata[data_buffer_index + 15] * 256 + adata[data_buffer_index + 14] / 256;  // 31Bytes?32Bytes?Is Here 2Bytes or 3Bytes？
            data->self_missle_range_x[(i + 1) / interval] = transform_Unsigned24Int_To_Int(self_missle_range_x);

            // target_pos_y
            uint32_t self_missle_range_y = std::fmod(adata[data_buffer_index + 17], 256) * 65536 + adata[data_buffer_index + 16];  // 35Bytes
            data->self_missle_range_y[(i + 1) / interval] = transform_Unsigned24Int_To_Int(self_missle_range_y);

            // target_pos_z
            uint32_t self_missle_range_z = adata[data_buffer_index + 18] * 256 + adata[data_buffer_index + 17] / 256;  // 37Bytes?38Bytes?Is Here 2Bytes or 3Bytes？
            data->self_missle_range_z[(i + 1) / interval] = transform_Unsigned24Int_To_Int(self_missle_range_z);

            // self_missle_speed_x
            uint32_t self_missle_speed_x = std::fmod(adata[data_buffer_index + 20], 256) * 65536 + adata[data_buffer_index + 19];  // 41Bytes
            data->self_missle_speed_x[(i + 1) / interval] = transform_Unsigned24Int_To_Int(self_missle_speed_x);

            // self_missle_speed_y
            uint32_t self_missle_speed_y = adata[data_buffer_index + 21] * 256 + adata[data_buffer_index + 20] / 256;  // 43Bytes?44Bytes?Is Here 2Bytes or 3Bytes？
            data->self_missle_speed_y[(i + 1) / interval] = transform_Unsigned24Int_To_Int(self_missle_speed_y);

            // self_missle_speed_z
            uint32_t self_missle_speed_z = std::fmod(adata[data_buffer_index + 23], 256) * 65536 + adata[data_buffer_index + 22];  // 47Bytes
            data->self_missle_speed_z[(i + 1) / interval] = transform_Unsigned24Int_To_Int(self_missle_speed_z);

            // side_missle_range_x
            uint32_t side_missle_range_x = adata[data_buffer_index + 24] * 256 + adata[data_buffer_index + 23] / 256;  // 49Bytes?50Bytes?Is Here 2Bytes or 3Bytes？
            data->side_missle_range_x[(i + 1) / interval] = transform_Unsigned24Int_To_Int(side_missle_range_x);

            // side_missle_range_y
            uint32_t side_missle_range_y = std::fmod(adata[data_buffer_index + 26], 256) * 65536 + adata[data_buffer_index + 25];  // 53Bytes
            data->side_missle_range_y[(i + 1) / interval] = transform_Unsigned24Int_To_Int(side_missle_range_y);

            // side_missle_range_z
            uint32_t side_missle_range_z = adata[data_buffer_index + 27] * 256 + adata[data_buffer_index + 26] / 256;  // 55Bytes?56Bytes?Is Here 2Bytes or 3Bytes？
            data->side_missle_range_z[(i + 1) / interval] = transform_Unsigned24Int_To_Int(side_missle_range_z);

            // side_missle_roll
            uint32_t side_missle_roll = std::fmod(adata[data_buffer_index + 29], 256) * 65536 + adata[data_buffer_index + 28];  // 59Bytes
            data->side_missle_roll[(i + 1) / interval] = transform_Unsigned24Int_To_Int(side_missle_roll);

            // side_missle_ele
            uint32_t side_missle_ele = adata[data_buffer_index + 30] * 256 + adata[data_buffer_index + 29] / 256;  // 61Bytes?62Bytes?Is Here 2Bytes or 3Bytes？
            data->side_missle_ele[(i + 1) / interval] = transform_Unsigned24Int_To_Int(side_missle_ele);

            // side_missle_azi
            uint32_t side_missle_azi = std::fmod(adata[data_buffer_index + 32], 256) * 65536 + adata[data_buffer_index + 31];  // 65Bytes
            data->side_missle_azi[(i + 1) / interval] = transform_Unsigned24Int_To_Int(side_missle_azi);

            // 提取并转换目标位置和速度信息
            // side_missle_speed_x
            uint32_t side_missle_speed_x = std::fmod(adata[data_buffer_index + 34], 256) * 65536 + adata[data_buffer_index + 33];  // 69Bytes
            data->side_missle_speed_x[(i + 1) / interval] = transform_Unsigned24Int_To_Int(side_missle_speed_x);

            // side_missle_speed_y
            uint32_t side_missle_speed_y = adata[data_buffer_index + 35] * 256 + adata[data_buffer_index + 34] / 256;  // 72Bytes
            data->side_missle_speed_y[(i + 1) / interval] = transform_Unsigned24Int_To_Int(side_missle_speed_y);

            // side_missle_speed_z
            uint32_t side_missle_speed_z = std::fmod(adata[data_buffer_index + 37], 256) * 65536 + adata[data_buffer_index + 36];  // 75Bytes
            data->side_missle_speed_z[(i + 1) / interval] = transform_Unsigned24Int_To_Int(side_missle_speed_z);

            // self_missle_range_x
            uint32_t target_pos_x = adata[data_buffer_index + 38] * 256 + adata[data_buffer_index + 37] / 256;  // 78Bytes
            data->target_pos_x[(i + 1) / interval] = transform_Unsigned24Int_To_Int(target_pos_x);

            // self_missle_range_y
            uint32_t target_pos_y = std::fmod(adata[data_buffer_index + 40], 256) * 65536 + adata[data_buffer_index + 39];  // 81Bytes
            data->target_pos_y[(i + 1) / interval] = transform_Unsigned24Int_To_Int(target_pos_y);

            // self_missle_range_z
            uint32_t target_pos_z = adata[data_buffer_index + 41] * 256 + adata[data_buffer_index + 40] / 256;  // 84Bytes
            data->target_pos_z[(i + 1) / interval] = transform_Unsigned24Int_To_Int(target_pos_z);
        }

        // 处理时钟计数和帧计数
        data->clkcnt[i] = (static_cast<long>(adata[data_buffer_index + 45]) << 48) + (static_cast<long>(adata[data_buffer_index + 44]) << 32) + (static_cast<long>(adata[data_buffer_index + 43]) << 16)
                          + (static_cast<long>(adata[data_buffer_index + 42]));

        uint32_t framecnt = adata[data_buffer_index + 47] << 16 + adata[data_buffer_index + 46];
        data->framecnt[i] = transform_Unsigned24Int_To_Int(framecnt);

        // 处理雷达回波数据
        size_t data_buffer_index1 = data_buffer_index;
        int datashift = 48;
        for (size_t j = 0; j < MY_SIZE; ++j) {
            // === 公用索引计算 ===
            // 单个矩阵的索引（每个复数占2元素）
            size_t idx = (i * MY_SIZE + j) * 2;

            // === 处理180msum ===
            int16_t temp_re = adata[data_buffer_index1 + datashift + 2 * j];
            int16_t temp_im = adata[data_buffer_index1 + datashift + 1 + 2 * j];
            temp_re = (temp_re > 32768) ? temp_re - 65536 : temp_re;
            temp_im = (temp_im > 32768) ? temp_im - 65536 : temp_im;
            // 计算幅度（用float避免精度损失，而且__float2half_rn转化对性能影响几乎可以忽略，不必在此损失精度）
            float magnitude = temp_re * temp_re + temp_im * temp_im;
            if (magnitude > 500.0f * 500.0f) {
                data->pri_data_180msum_flat[idx] = __float2half_rn(0.0f);
                data->pri_data_180msum_flat[idx + 1] = __float2half_rn(0.0f);
                // 和通道矩阵写入0
                data->pri_data_sum_flat[sum_offset_180m + idx] = __float2half_rn(0.0f);  // 180m实部
                data->pri_data_sum_flat[sum_offset_180m + idx + 1] = __float2half_rn(0.0f);  // 180m虚部
            } else {
                data->pri_data_180msum_flat[idx] = __float2half_rn(temp_re);
                data->pri_data_180msum_flat[idx + 1] = __float2half_rn(temp_im);
                // 和通道矩阵写入实际值
                data->pri_data_sum_flat[sum_offset_180m + idx] = data->pri_data_180msum_flat[idx];
                data->pri_data_sum_flat[sum_offset_180m + idx + 1] = data->pri_data_180msum_flat[idx + 1];
            }

            // === 处理150msum ===
            temp_re = adata[data_buffer_index1 + offset_150m + datashift + 2 * j];
            temp_im = adata[data_buffer_index1 + offset_150m + datashift + 1 + 2 * j];
            temp_re = (temp_re > 32768) ? temp_re - 65536 : temp_re;
            temp_im = (temp_im > 32768) ? temp_im - 65536 : temp_im;
            magnitude = temp_re * temp_re + temp_im * temp_im;
            if (magnitude > 500.0f * 500.0f) {
                data->pri_data_150msum_flat[idx] = __float2half_rn(0.0f);
                data->pri_data_150msum_flat[idx + 1] = __float2half_rn(0.0f);
                // 和通道矩阵写入0
                data->pri_data_sum_flat[sum_offset_150m + idx] = __float2half_rn(0.0f);  // 150m实部
                data->pri_data_sum_flat[sum_offset_150m + idx + 1] = __float2half_rn(0.0f);  // 150m虚部
            } else {
                data->pri_data_150msum_flat[idx] = __float2half_rn(temp_re);
                data->pri_data_150msum_flat[idx + 1] = __float2half_rn(temp_im);
                // 和通道矩阵写入实际值
                data->pri_data_sum_flat[sum_offset_150m + idx] = data->pri_data_150msum_flat[idx];
                data->pri_data_sum_flat[sum_offset_150m + idx + 1] = data->pri_data_150msum_flat[idx + 1];
            }

            // === 处理210msum ===
            temp_re = adata[data_buffer_index1 + offset_210m + datashift + 2 * j];
            temp_im = adata[data_buffer_index1 + offset_210m + datashift + 1 + 2 * j];
            temp_re = (temp_re > 32768) ? temp_re - 65536 : temp_re;
            temp_im = (temp_im > 32768) ? temp_im - 65536 : temp_im;
            magnitude = temp_re * temp_re + temp_im * temp_im;
            if (magnitude > 500.0f * 500.0f) {
                data->pri_data_210msum_flat[idx] = __float2half_rn(0.0f);
                data->pri_data_210msum_flat[idx + 1] = __float2half_rn(0.0f);
                // 和通道矩阵写入0
                data->pri_data_sum_flat[sum_offset_210m + idx] = __float2half_rn(0.0f);  // 210m实部
                data->pri_data_sum_flat[sum_offset_210m + idx + 1] = __float2half_rn(0.0f);  // 210m虚部
            } else {
                data->pri_data_210msum_flat[idx] = __float2half_rn(temp_re);
                data->pri_data_210msum_flat[idx + 1] = __float2half_rn(temp_im);
                // 和通道矩阵写入实际值
                data->pri_data_sum_flat[sum_offset_210m + idx] = data->pri_data_210msum_flat[idx];
                data->pri_data_sum_flat[sum_offset_210m + idx + 1] = data->pri_data_210msum_flat[idx + 1];
            }

            // === 处理180mazi（方位角） ===
            temp_re = adata[data_buffer_index1 + offset_180mzai + datashift + 2 * j];
            temp_im = adata[data_buffer_index1 + offset_180mzai + datashift + 1 + 2 * j];
            temp_re = (temp_re > 32768) ? temp_re - 65536 : temp_re;
            temp_im = (temp_im > 32768) ? temp_im - 65536 : temp_im;
            data->pri_data_180mazi_flat[idx] = __float2half_rn(temp_re);
            data->pri_data_180mazi_flat[idx + 1] = __float2half_rn(temp_im);

            // === 处理180mele（俯仰角） ===
            temp_re = adata[data_buffer_index1 + offset_180mele + datashift + 2 * j];
            temp_im = adata[data_buffer_index1 + offset_180mele + datashift + 1 + 2 * j];
            temp_re = (temp_re > 32768) ? temp_re - 65536 : temp_re;
            temp_im = (temp_im > 32768) ? temp_im - 65536 : temp_im;
            data->pri_data_180mele_flat[idx] = __float2half_rn(temp_re);
            data->pri_data_180mele_flat[idx + 1] = __float2half_rn(temp_im);
        }
    }
}
