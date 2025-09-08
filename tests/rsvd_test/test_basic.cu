#include "utils.h"

int main() {
    cudaFree(0);
    // Matrix dimensions
    const int m = 3;  // rows
    const int n = 5;  // cols

    // Create a non-symmetric, non-special complex matrix on host
    cuFloatComplex h_input[m * n];
    for (int i = 0; i < m; ++i) {
        for (int j = 0; j < n; ++j) {
            // Create non-symmetric pattern with different real/imaginary parts
            float real = 0.1f * (i * n + j + 1);
            float imag = 0.1f * (i * n + j + 1) + 0.5f;
            h_input[i * n + j] = make_cuFloatComplex(real, imag);
        }
    }

    // Print input matrix
    std::cout << "Input matrix (" << m << "x" << n << "):\n";
    for (int i = 0; i < m; ++i) {
        for (int j = 0; j < n; ++j) {
            auto val = h_input[i * n + j];
            std::cout << "(" << val.x << "," << val.y << ") ";
        }
        std::cout << "\n";
    }

    // Allocate device memory for input and outputs
    cuFloatComplex *d_input, *d_rsvd_out, *d_mtd_out, *d_cfar_out;
    cudaMalloc(&d_input, m * n * sizeof(cuFloatComplex));
    cudaMalloc(&d_rsvd_out, m * n * sizeof(cuFloatComplex));
    cudaMalloc(&d_mtd_out, m * n * sizeof(cuFloatComplex));
    cudaMalloc(&d_cfar_out, m * n * sizeof(cuFloatComplex));


    // Copy input to device
    cudaMemcpy(d_input, h_input, m * n * sizeof(cuFloatComplex), cudaMemcpyHostToDevice);

    // Step 1: rSVD processing
    const int N = 2;  // Number of dominant components to remove
    const int k = 2;  // Target rank for rSVD
    const int p = 2;  // Oversampling parameter
    const int niters = 2;  // Power iterations
    de_clutter_rsvd(d_input, d_rsvd_out, m, n, N, k, p, niters);
    cudaError_t err0 = cudaGetLastError();
    if (err0 != cudaSuccess) {
        std::cout << ("CUDA kernel launch error: %s\n", cudaGetErrorString(err0)) << std::endl;
    }

    // Step 2: MTD processing
    MTD_CUDA_SIM_2D_C_Style(d_rsvd_out, d_mtd_out, m, n);

    // Step 3: CFAR processing
    const int guard_rows = 1, guard_cols = 1;
    const int train_rows = 1, train_cols = 1;
    const float threshold_scale = 1.5f;
    launch_ca_cfar(d_mtd_out, d_cfar_out, m, n, guard_rows, guard_cols, train_rows, train_cols, threshold_scale);

    // Copy results back to host for verification
    cuFloatComplex h_rsvd_out[m * n], h_mtd_out[m * n], h_cfar_out[m * n];
    cudaMemcpy(h_rsvd_out, d_rsvd_out, m * n * sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
    cudaMemcpy(h_mtd_out, d_mtd_out, m * n * sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
    cudaMemcpy(h_cfar_out, d_cfar_out, m * n * sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);

    // Print results (you might want to format this better)
    std::cout << "\nrSVD output:\n";
    for (int i = 0; i < m; ++i) {
        for (int j = 0; j < n; ++j) {
            auto val = h_rsvd_out[i * n + j];
            std::cout << "(" << val.x << "," << val.y << ") ";
        }
        std::cout << "\n";
    }

    std::cout << "\nMTD output:\n";
    for (int i = 0; i < m; ++i) {
        for (int j = 0; j < n; ++j) {
            auto val = h_mtd_out[i * n + j];
            std::cout << "(" << val.x << "," << val.y << ") ";
        }
        std::cout << "\n";
    }

    std::cout << "\nCFAR output:\n";
    for (int i = 0; i < m; ++i) {
        for (int j = 0; j < n; ++j) {
            auto val = h_cfar_out[i * n + j];
            std::cout << "(" << val.x << "," << val.y << ") ";
        }
        std::cout << "\n";
    }

    // Cleanup
    cudaFree(d_input);
    cudaFree(d_rsvd_out);
    cudaFree(d_mtd_out);
    cudaFree(d_cfar_out);

    return 0;
}
