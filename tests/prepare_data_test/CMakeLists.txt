# 独立测试可执行
add_executable(prepare_data_test prepare_data_test.cu)

# 链接主算法库和依赖
target_link_libraries(prepare_data_test PRIVATE
    radar_algorithms  # 来自src的库
    CUDA::cublas
    CUDA::cufft
)
# 设置测试的工作目录为二进制目录
add_test(
    NAME prepare_data_test
    COMMAND $<TARGET_FILE:prepare_data_test>  # 使用生成器表达式确保路径正确
    WORKING_DIRECTORY ${CMAKE_CURRENT_BINARY_DIR}  # 改为构建目录
)
