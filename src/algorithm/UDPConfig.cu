#include "UDPConfig.h"
#include <iostream>
#include <fstream>
#include <sstream>

/**
 * 读取udp配置信息
*/
bool load_udp_config(const char* filename, UDPConfig* config) {
    FILE* file = fopen(filename, "r");
    if (!file) {
        fprintf(stderr, "Failed to open config file: %s\n", filename);
        return false;
    }

    char line[256];
    while (fgets(line, sizeof(line), file)) {
        char key[64], value[64];
        if (sscanf(line, "%[^=]=%s", key, value) == 2) {
            if (strcmp(key, "target_ip") == 0) {
                strncpy(config->target_ip, value, sizeof(config->target_ip));
                config->target_ip[sizeof(config->target_ip) - 1] = '\0'; // Ensure null-termination
            } else if (strcmp(key, "target_port") == 0) {
                config->target_port = atoi(value);
            } else if (strcmp(key, "local_port") == 0) {
                config->local_port = atoi(value);
            }
        }
    }

    fclose(file);
    return true;
}