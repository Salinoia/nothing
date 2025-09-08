//
// Created by kuangchen on 2025/4/27.
//

#ifndef SIMULATEDSTREAM_H
#define SIMULATEDSTREAM_H

#include <cstddef>
#include "DataTypeDef.h"

template<typename T>
class SimulatedStream {
protected:
    T* simulatedData;
    size_t simulatedDataLen;
    T* simulatedReadPtr;

public:
    SimulatedStream(T* data, size_t length);
    virtual ~SimulatedStream();

    void readFromStream(T* dest, size_t readLength);
};

#endif // SIMULATEDSTREAM_H
