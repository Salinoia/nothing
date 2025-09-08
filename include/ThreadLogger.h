#ifndef THREADLOGGER_H
#define THREADLOGGER_H

#include <pthread.h>
#include <semaphore.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <unistd.h>

#include <chrono>
#include <cstring>
#include <iostream>

#include <csignal>
#include <atomic>

const int MAX_LOG_LENGTH = 1024 * 1024;
const int LOG_QUEUE_SIZE = 100;

typedef struct {
    char log[MAX_LOG_LENGTH];
} LogEntry;

typedef struct {
    LogEntry logs[LOG_QUEUE_SIZE];
    int head;
    int tail;
    int count;
    pthread_mutex_t mutex;
    pthread_cond_t cond_full;
    pthread_cond_t cond_empty;
} LogQueue;

typedef struct {
    std::atomic<bool>* terminate;
} LoggerParams;

void init_log_queue();
void* logger_thread(void* arg);
void* logger_thread2(void* arg);
void threadLogger(const char* format, ...);

#define PROFILE_END2(var, msg)                                                                             \
    auto var##_end = std::chrono::high_resolution_clock::now();                                           \
    auto var##_duration = std::chrono::duration_cast<std::chrono::microseconds>(var##_end - var##_start); \
    threadLogger("%s: %ld us\n", (msg), (var##_duration.count()));
    // std::cout << (msg) << ": " << var##_duration.count() << " μs" << std::endl

#endif