#include "ThreadLogger.h"

LogQueue log_queue;

void init_log_queue() {
    log_queue.head = 0;
    log_queue.tail = 0;
    log_queue.count = 0;
    pthread_mutex_init(&log_queue.mutex, NULL);
    pthread_cond_init(&log_queue.cond_full, NULL);
    pthread_cond_init(&log_queue.cond_empty, NULL);
}

int is_log_queue_full(LogQueue* queue) {
    return queue->count == LOG_QUEUE_SIZE;
}

int is_log_queue_empty(LogQueue* queue) {
    return queue->count == 0;
}

void enqueue_log(LogQueue* queue, const char* log) {
    pthread_mutex_lock(&queue->mutex);
    while (is_log_queue_full(queue)) {
        pthread_cond_wait(&queue->cond_full, &queue->mutex);
    }
    strncpy(queue->logs[queue->tail].log, log, MAX_LOG_LENGTH - 1);
    queue->logs[queue->tail].log[MAX_LOG_LENGTH - 1] = '\0';
    queue->tail = (queue->tail + 1) % LOG_QUEUE_SIZE;
    queue->count++;
    pthread_cond_signal(&queue->cond_empty);
    pthread_mutex_unlock(&queue->mutex);
}

void dequeue_log(LogQueue* queue, char* log) {
    pthread_mutex_lock(&queue->mutex);
    while (is_log_queue_empty(queue)) {
        pthread_cond_wait(&queue->cond_empty, &queue->mutex);
    }
    strcpy(log, queue->logs[queue->head].log);
    queue->head = (queue->head + 1) % LOG_QUEUE_SIZE;
    queue->count--;
    pthread_cond_signal(&queue->cond_full);
    pthread_mutex_unlock(&queue->mutex);
}

void* logger_thread(void* arg) {
    LoggerParams* loggerParams = (LoggerParams*)arg;
    std::atomic<bool>* terminate = loggerParams->terminate;
    char log[MAX_LOG_LENGTH];
    while (!terminate->load()) {
        dequeue_log(&log_queue, log);
        printf("%s", log);
        fflush(stdout);
    }
    // 清空剩余的日志
    while (!is_log_queue_empty(&log_queue)) {
        dequeue_log(&log_queue, log);
        printf("%s", log);
        fflush(stdout);
    }
    pthread_mutex_destroy(&log_queue.mutex);
    pthread_cond_destroy(&log_queue.cond_empty);
    pthread_cond_destroy(&log_queue.cond_full);
    printf("[Logger_Thread]: shutting down...\n");
    fflush(stdout);
    return NULL;
}

void* logger_thread2(void* arg) {
    
    char log[MAX_LOG_LENGTH];
    for(;;) {
        dequeue_log(&log_queue, log);
        printf("%s", log);
        fflush(stdout);
    }
    // 清空剩余的日志
    while (!is_log_queue_empty(&log_queue)) {
        dequeue_log(&log_queue, log);
        printf("%s", log);
        fflush(stdout);
    }
    pthread_mutex_destroy(&log_queue.mutex);
    pthread_cond_destroy(&log_queue.cond_empty);
    pthread_cond_destroy(&log_queue.cond_full);
    printf("[Logger_Thread]: shutting down...\n");
    fflush(stdout);
    return NULL;
}

void threadLogger(const char* format, ...) {
    va_list args;
    char log[MAX_LOG_LENGTH];

    va_start(args, format);
    vsnprintf(log, sizeof(log), format, args);
    va_end(args);

    enqueue_log(&log_queue, log);
}