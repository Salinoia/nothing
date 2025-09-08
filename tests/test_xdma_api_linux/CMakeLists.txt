# 独立测试可执行
add_executable(test_xdma_api_linux test_xdma_api_linux.cu)

# 链接主算法库和依赖
target_link_libraries(test_xdma_api_linux PRIVATE
    radar_algorithms  # 来自src的库
    CUDA::cublas
    CUDA::cufft
)

# 通过CMakeLists.txt的设定直接避免内部自定义查找运行路径的代码
target_compile_definitions(test_xdma_api_linux PRIVATE SOURCE_DIR="${CMAKE_SOURCE_DIR}")
# 设置测试的工作目录为二进制目录
add_test(
    NAME test_xdma_api_linux
    COMMAND $<TARGET_FILE:test_xdma_api_linux>  # 使用生成器表达式确保路径正确
    WORKING_DIRECTORY ${CMAKE_CURRENT_BINARY_DIR}  # 改为构建目录
)