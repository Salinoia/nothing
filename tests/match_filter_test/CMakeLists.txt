# 独立测试可执行
add_executable(match_filter_test test_match_filter.cu)

# 链接主算法库和依赖
target_link_libraries(match_filter_test PRIVATE
    radar_algorithms  # 来自src的库
    CUDA::cufft
)

# 通过CMakeLists.txt的设定直接避免内部自定义查找运行路径的代码
target_compile_definitions(match_filter_test PRIVATE SOURCE_DIR="${CMAKE_SOURCE_DIR}")
# 设置测试的工作目录为二进制目录
add_test(
    NAME match_filter_test
    COMMAND $<TARGET_FILE:match_filter_test>  # 使用生成器表达式确保路径正确
    WORKING_DIRECTORY ${CMAKE_CURRENT_BINARY_DIR}  # 改为构建目录
)
