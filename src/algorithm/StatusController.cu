#include "StatusController.h"


CommonStatusContrller::CommonStatusContrller(int initialStatus) {
    this -> currentStatus = initialStatus;
    pthread_mutex_init(&status_mutex, NULL);
}


CommonStatusContrller::~CommonStatusContrller() {
    pthread_mutex_destroy(&status_mutex);
}


int CommonStatusContrller::getStatus() {
    int returnStatus = 0;
    pthread_mutex_lock(&status_mutex);
    returnStatus = this -> currentStatus;
    pthread_mutex_unlock(&status_mutex);
    return returnStatus;
}


void CommonStatusContrller::setStatus(int status) {
    pthread_mutex_lock(&status_mutex);
    this -> currentStatus = status;
    pthread_mutex_unlock(&status_mutex);
}


RSVDProcessStatusController::RSVDProcessStatusController(int initialStauts) : CommonStatusContrller(initialStauts){
    // singleParseLength[0] = SINGLE_PARSE_LENGTH_MODE0;
    // singleParseLength[1] = SINGLE_PARSE_LENGTH_MODE1;
    // singleParseLength[2] = SINGLE_PARSE_LENGTH_MODE2;

    // singleReadSize[0] = SINGLE_READ_SIZE_MODE0;
    // singleReadSize[1] = SINGLE_READ_SIZE_MODE1;
    // singleReadSize[2] = SINGLE_READ_SIZE_MODE2;

    // frameParseOutputSize[0] = FRAME_PARSE_OUTPUT_SIZE_MODE0;
    // frameParseOutputSize[1] = FRAME_PARSE_OUTPUT_SIZE_MODE1;
    // frameParseOutputSize[2] = FRAME_PARSE_OUTPUT_SIZE_MODE2;

    // modePacketNum[0] = PARKET_NUM_MODE0;
    // modePacketNum[1] = PARKET_NUM_MODE1;
    // modePacketNum[2] = PARKET_NUM_MODE2;
}


// size_t RSVDProcessStatusController::getSingleParseLenth(){
//     return singleParseLength[getStatus()];
// }


// size_t RSVDProcessStatusController::getSingleReadSize(){
//     return singleReadSize[getStatus()];
// }


// size_t RSVDProcessStatusController::getFrameParseOutputSize(){
//     return frameParseOutputSize[getStatus()];
// }


// int RSVDProcessStatusController::getModePacketNum(){
//     return modePacketNum[getStatus()];
// }