#ifndef UDP_CONFIG_H
#define UDP_CONFIG_H

#include <string>

#define UDP_CONFIG_FILE "/home/nvidia/workspace/cuda/pcie_streamed/config/udpConfig.txt"
// const char* UDP_CONFIG_FILE = "/home/nvidia/workspace/cuda/pcie_streamed/config/udpConfig.txt";


// 20241028: udp上报接口控制信息
struct UDPConfig {
    char target_ip[16];
    int target_port;
    int local_port;
};

bool load_udp_config(const char* filename, UDPConfig* config);

#endif