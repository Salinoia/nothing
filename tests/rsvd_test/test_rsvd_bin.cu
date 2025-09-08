
// int main() {
//     // 参数设置
//     const int m = 256, n = 256;  // 矩阵维度
//     const int N = 1, k = 10, p = 2, niters = 2;

//     // 1. 从MATLAB生成的bin文件读取数据
//     std::vector<cuFloatComplex> h_Y(m * n);
//     read_matlab_bin("/home/ll1559058283/test2/rsvd_input.bin", h_Y, m, n);
//     printMatrix("Input Y", h_Y.data(), m, n);

//     // 2. 执行rSVD去噪
//     de_clutter_rsvd_cuda(h_Y, m, n, N, k, p, niters);

//     // 3. 将结果保存为bin文件（例如保存去噪后的矩阵X）
//     // write_matlab_bin("/home/ll1559058283/test2/output.bin", h_Y, m, n);
//     // std::vector<cuFloatComplex> h_O(m * n);
//     // read_matlab_bin("/home/ll1559058283/test2/output.bin", h_O, m, n);
//     // printMatrix("onput O", h_O.data(), m, n);

//     return 0;
// }
