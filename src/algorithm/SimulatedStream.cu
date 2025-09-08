//
// Created by kuangchen on 2025/4/27.
//

#include <cstring>
#include "SimulatedStream.h"
#include "DataTypeDef.h"

template<typename T>
SimulatedStream<T>::SimulatedStream(T* data, size_t length)
        : simulatedData(data), simulatedDataLen(length), simulatedReadPtr(data) {}

template<typename T>
SimulatedStream<T>::~SimulatedStream() {}

template<typename T>
void SimulatedStream<T>::readFromStream(T* dest, size_t readLength) {
    size_t bytesRead = 0;
    while (bytesRead < readLength) {
        size_t remainingInBuffer = simulatedDataLen - (simulatedReadPtr - simulatedData);
        size_t bytesToCopy = remainingInBuffer < (readLength - bytesRead) ? remainingInBuffer : (readLength - bytesRead);

        std::memcpy(dest + bytesRead, simulatedReadPtr, bytesToCopy * sizeof(T));
        bytesRead += bytesToCopy;

        if (bytesRead < readLength) {
            simulatedReadPtr = simulatedData; // Reset to start of buffer
        } else {
            simulatedReadPtr += bytesToCopy;
        }
    }
}

// Explicit instantiation for U08
template class SimulatedStream<U08>;



