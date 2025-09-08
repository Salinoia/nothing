#include "utils.h"
// 定义两个二进制文件的路径
const std::string matrixFilePath = SOURCE_DIR "/tests/match_filter_test/Sr_N.bin";
const std::string vectorFilePath = SOURCE_DIR "/tests/match_filter_test/St.bin";
// //
// -------------------------------------------------------------------------接口函数----------------------------------------------------------------------

int main() {
    // 设置 RadarParameter_S 参数
    RadarParameter_S pt;

    // int rows = pt.M * pt.N;
    int rows = 1;
    int cols = pt.Q * pt.SampleNumber;
    Eigen::MatrixXcf MFin = readComplexMatrixFromBin(matrixFilePath, rows, cols);
    // for (int i = 0; i < cols; ++i) {
    //     // 访问矩阵元素：行索引为 0，列索引为 i
    //     std::complex<float> element = MFin(0, i);
    //     // 打印复数：实部和虚部
    //     std::cout << "Element " << i << ": " << element.real() << " + " << element.imag() << "i" << std::endl;
    // }
    Eigen::VectorXcf S = MFin.row(1).segment(1 * 1100, 1100);

    Eigen::VectorXcf St = readComplexVectorFromBin(vectorFilePath, 73);

    Eigen::Tensor<thrust::complex<float>, 3> MFout = MatchFilter(MFin, pt, St, 1, 1);
    std::string tensorFilePath = SOURCE_DIR "/tests/match_filter_test/MFout.bin";
    saveTensorToBinaryFile(MFout, tensorFilePath);
    return 0;
}
