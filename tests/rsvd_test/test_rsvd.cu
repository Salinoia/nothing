#include <cublas_v2.h>
#include <cusolverDn.h>
#include "test.h"
#include <fstream>
#include "prepareData.h"
#include "test.h"
#include "utils.h"
#include "ThreadPool.h"


// 定义两个二进制文件的路径
const std::string output0Path = "/home/nvidia/workspace/cuda/pcie_streamed/bin/output1.bin";

const std::string rsvdoutPath = "/home/nvidia/workspace/cuda/pcie_streamed/bin/rsvdout.bin";
const std::string cultter_rsvdoutPath = "/home/nvidia/workspace/cuda/pcie_streamed/bin/cultter_rsvdout.bin";

const std::string mtdoutPath = "/home/nvidia/workspace/cuda/pcie_streamed/bin/mtdout.bin";
const std::string cfaroutPath = "/home/nvidia/workspace/cuda/pcie_streamed/bin/cfarout.bin";
//         // WriteMatlabBin(cfaroutPath,  h_out,  rows, cols);      




// void getMFout(Modified_DataStruct& process_data0){
//     PROFILE_START(pre);
//     // 定义数据长度为50MB（以16bit为单位计算）
//     constexpr size_t data_16bitlen = 50 * 1024 * 1024 / 2;

//     // 打印文件路径信息
//     std::cout << "output0.bin 路径: " << output0Path << std::endl;

//     // 分配缓冲区内存（每个缓冲区大小 = 数据长度 * 2字节）
//     char* ptr0 = new char[data_16bitlen * 2];

//     // 读取两个二进制文件
//     readBinaryFile(output0Path, data_16bitlen, ptr0, true);

//     // 解析帧数据
//     frameParser_C_Style(ptr0, data_16bitlen, &process_data0);
//     PROFILE_END(pre, "解帧处理");
//     delete[] ptr0;
//     return;
// }


int main() {
    cudaFree(0);
    PROFILE_START(preop);
    



     
    // Modified_DataStruct process_data0;
    // getMFout(process_data0);
     
    
    // std::vector<__half> h_MFout;
    // h_MFout.resize(numElements * 2);
    // h_MFout.assign(process_data0.pri_data_sum_flat.begin(), process_data0.pri_data_sum_flat.end());
    
    // 半精度内存分配
    // __half* d_MFout;
    // cudaMalloc(&d_MFout, sizeof(__half) * numElements * 2);
    size_t currentModePackets = PACKET_NUM[2];
    int all_bytes_num = PACKET_NUM[2] * FRAME_DATA_SIZE * sizeof(U08);

    int rows = currentModePackets ;
    int cols = 2048;
    int numElements = rows * cols;

    U08* output = (U08*)malloc(currentModePackets * FRAME_DATA_SIZE * sizeof(U08));//单位字节
    U08* d_input_data ;
    cuFloatComplex * output1;
    cuFloatComplex * output2;
    cuFloatComplex * output3;
    cuFloatComplex * output4;
    cuFloatComplex * output5;
    cudaMalloc(&d_input_data,  all_bytes_num);
    cudaMalloc(&output1,  TARGET_POINT_COUNT*currentModePackets*sizeof(cuFloatComplex));
    cudaMalloc(&output2,  TARGET_POINT_COUNT*currentModePackets*sizeof(cuFloatComplex));
    cudaMalloc(&output3,  TARGET_POINT_COUNT*currentModePackets*sizeof(cuFloatComplex));
    cudaMalloc(&output4,  TARGET_POINT_COUNT*currentModePackets*sizeof(cuFloatComplex));
    cudaMalloc(&output5,  TARGET_POINT_COUNT*currentModePackets*sizeof(cuFloatComplex));


    // 维度转换相关资源分配
    cuFloatComplex* d_temp_transposed1;
    cudaMalloc((void**)&d_temp_transposed1, rows * cols * sizeof(cuFloatComplex));
    cuFloatComplex* d_temp_transposed2;
    cudaMalloc((void**)&d_temp_transposed2, rows * cols * sizeof(cuFloatComplex));

     // rsvd相关资源分配
    RSVDDeClutter rsvd( rows, cols, 1, 10, 2, 2);
    RSVDDeClutter rsvd1( rows, cols, 1, 10, 2, 2);
    RSVDDeClutter rsvd2( rows, cols, 1, 10, 2, 2);
    RSVDDeClutter rsvd3( rows, cols, 1, 10, 2, 2);
    RSVDDeClutter rsvd4( rows, cols, 1, 10, 2, 2);

    cuFloatComplex* d_SVDout;
    cudaMalloc(&d_SVDout, sizeof(cuFloatComplex) * numElements);
    cuFloatComplex* d_SVDout1;
    cudaMalloc(&d_SVDout1, sizeof(cuFloatComplex) * numElements);
    cuFloatComplex* d_SVDout2;
    cudaMalloc(&d_SVDout2, sizeof(cuFloatComplex) * numElements);
    cuFloatComplex* d_SVDout3;
    cudaMalloc(&d_SVDout3, sizeof(cuFloatComplex) * numElements);
    cuFloatComplex* d_SVDout4;
    cudaMalloc(&d_SVDout4, sizeof(cuFloatComplex) * numElements);


    // mtd资源分配
    cuFloatComplex* d_MTDabsout;
    cudaMalloc(&d_MTDabsout, sizeof(cuFloatComplex) * numElements);
    FFTHandler fftHandler(rows, cols);
    FFTHandler fftHandler1(rows, cols);
    FFTHandler fftHandler2(rows, cols);
    FFTHandler fftHandler3(rows, cols);
    FFTHandler fftHandler4(rows, cols);
    FFTShift2DHandler fftShift2Dhandler(rows, cols);

    // cfar资源分配
    float* d_cfar_out1;
    cudaMalloc(&d_cfar_out1, sizeof(float) * numElements );
    float* d_cfar_out2;
    cudaMalloc(&d_cfar_out2, sizeof(float) * numElements );

    // 配置 CFAR 参数（可自行调整）
    int guard_rows = 0, guard_cols = 3;
    int train_rows = 0, train_cols = 10;
    float pfa = pow(10.0f, -6.5f);
    float threshold_scale = (pow(pfa, -1.0 / (2.0 * 10)) - 1.0) * 10 * 2.0;

    // 配置提取目标资源
    

    ThreadPool pool(5);

    //float threshold_scale = (pow(pfa, -1.0f / 10920.0f) - 1.0f) * 10920.0f;
    //pt.threshold = ((pt.pfa).^(-1/(2*pt.halfN))-1)*pt.halfN*2;
    PROFILE_END(preop, "预处理");


    
    //for(int i = 0;i<1;i++){
    for(;;){
        PROFILE_START(whole);
        
        PROFILE_START(read);
        frame_parse(currentModePackets, d_input_data, output, output1, output2);
       // PROFILE_START(trans);
        //rearrangeMatrix(d_temp_transposed1,output1, cols,rows);
        rearrangeDualMatrices(d_temp_transposed1,d_temp_transposed2,output1,output2,cols,rows);
       // PROFILE_END(trans, "维度转换");
        PROFILE_END(read, "解帧");
        cudaMemcpy(output3 ,output2, numElements*sizeof(cuFloatComplex), cudaMemcpyDeviceToDevice);
        cudaMemcpy(output4 ,output2, numElements*sizeof(cuFloatComplex), cudaMemcpyDeviceToDevice);
        cudaMemcpy(output5 ,output2, numElements*sizeof(cuFloatComplex), cudaMemcpyDeviceToDevice);


        PROFILE_START(rsvd);
        auto task_rsvd = pool.submit([&rsvd1, output2, d_SVDout1,&fftHandler]() {
            rsvd1.process(output2, d_SVDout1);
        fftHandler.execute(output2,d_SVDout1);

        });
        auto task_rsvd1 = pool.submit([&rsvd2, output3, d_SVDout2,&fftHandler1]() {
            rsvd2.process(output3, d_SVDout2);
        fftHandler1.execute(output3, d_SVDout2);

         });
 
        auto task_rsvd2 = pool.submit([&rsvd3, output4, d_SVDout3,&fftHandler2]() {
            rsvd3.process(output4, d_SVDout3);
            fftHandler2.execute(output4, d_SVDout3);

        });
 
        auto task_rsvd3 = pool.submit([&rsvd4, output5, d_SVDout4,&fftHandler3]() {
            rsvd4.process(output5, d_SVDout4);
            fftHandler3.execute(output5, d_SVDout4);
        });
 
        for(int i = 0;i<5;i++){
            rsvd.process(output1, d_SVDout);
            fftHandler4.execute(output1, d_SVDout);
        }

        task_rsvd.wait();
        task_rsvd1.wait();
        task_rsvd2.wait();
        task_rsvd3.wait();
        PROFILE_END(rsvd, "RSVD and mtd");


//         PROFILE_START(mtd);
//         // cuFloatComplex* fft_result = fftHandler.execute(d_SVDout);
//         // d_MTDabsout = fftShift2Dhandler.execute2(fft_result);
//         fftHandler.execute(d_SVDout,d_SVDout1);
//         fftShift2Dhandler.execute(d_SVDout,d_SVDout1);
//         PROFILE_END(mtd, "MTD Time");


//         // int print_num=5;
//         // cuFloatComplex* temp = (cuFloatComplex*) malloc(print_num* sizeof(cuFloatComplex));
//         // cudaMemcpy(temp,d_SVDout1, print_num * sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
//         // std::cout << "read result:\n";
//         // for (int i = 0; i < print_num; ++i) {
//         //   printf("    [%d] (%.6f, %.6f)\n", i, temp[i].x, temp[i].y);
//         // }
//         // free(temp);










//         PROFILE_START(cfar);
// //       launch_ca_cfar(d_MTDabsout, d_cfar_out, rows, cols , guard_rows, guard_cols, train_rows, train_cols, threshold_scale);
//         launch_ca_cfar(d_SVDout,d_cfar_out1,d_SVDout1,d_cfar_out2, rows, cols , guard_rows, guard_cols, train_rows, train_cols, threshold_scale);

//         PROFILE_END(cfar, "CFAR Time");


//         // cuFloatComplex* h_out = (cuFloatComplex*) malloc(numElements* sizeof(cuFloatComplex));
//         // cudaMemcpy(h_out, d_cfar_out, numElements* sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
//         // WriteMatlabBin(cfaroutPath,  h_out,  rows, cols);      
//         // free(h_out);



//         // cuFloatComplex* h_out = (cuFloatComplex*) malloc(numElements* sizeof(cuFloatComplex));
//         // cudaMemcpy(h_out,d_cfar_out, numElements* sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);

//         PROFILE_END(whole, "total process");
    }

    

    cudaFree(d_MTDabsout);
    cudaFree(d_cfar_out1);
    cudaFree(d_cfar_out2);

    cudaFree(d_SVDout);
    cudaFree(d_SVDout1);
    cudaFree(d_SVDout2);
    cudaFree(d_SVDout3);
    cudaFree(d_SVDout4);

    free(output);
    cudaFree(output1);
    cudaFree(output2);
    cudaFree(output3);
    cudaFree(output4);
    cudaFree(output5);
    cudaFree(d_input_data);
    cudaFree(d_temp_transposed1);
    cudaFree(d_temp_transposed2);





    return 0;
}



        // int print_num=5;
        // cuFloatComplex* temp = (cuFloatComplex*) malloc(print_num* sizeof(cuFloatComplex));
        // cudaMemcpy(temp,d_MTDabsout, print_num * sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
        // std::cout << "read result:\n";
        // for (int i = 0; i < print_num; ++i) {
        //   printf("    [%d] (%.6f, %.6f)\n", i, temp[i].x, temp[i].y);
        // }
        // free(temp);


        // int print_num=50;
        // __half* temp = (__half*) malloc(print_num* sizeof(__half)*2);
        // cudaMemcpy(temp,d_MFout, print_num * sizeof(__half)*2, cudaMemcpyDeviceToHost);
        // std::cout << "read result:\n";
        // for (int i = 0; i < print_num; ++i) {
        //   printf("    [%d] (%.6f)\n", i,__half2float( temp[i]));
        // }
        // free(temp);

        



        // std::vector<cuFloatComplex> h_SVDout(numElements);
        // CHECK_CUDA(cudaMemcpy(h_SVDout.data(), d_SVDout, sizeof(cuFloatComplex) * numElements, cudaMemcpyDeviceToHost));
        
        // std::vector<cuFloatComplex> h_MTDabsout;
        // h_MTDabsout.resize(numElements);

        
        // MTD_CUDA_SIM_2D_C_Style(d_SVDout, h_MTDabsout.data(), MY_ROWS, 3 * PROCESS_SIZE);
        // MTD_CUDA_SIM_2D_C_Style(d_SVDout, d_MTDabsout, MY_ROWS, 3 * PROCESS_SIZE);



        
        // cuFloatComplex* h_out = (cuFloatComplex*) malloc(numElements* sizeof(cuFloatComplex));
        // cudaMemcpy(h_out,  d_cfar_out, numElements* sizeof(cuFloatComplex), cudaMemcpyDeviceToHost);
        //WriteMatlabBin(cfaroutPath,  h_out,  rows, cols);      
        // free(h_out);