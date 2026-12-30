/* Minimal stand-ins so render.c can be compiled and tested on any OS. */
#pragma once
#include <stddef.h>
#include <stdint.h>

typedef int32_t OSStatus;
typedef uint32_t UInt32;
typedef uint32_t AudioObjectID;
typedef struct { double mSampleTime; } AudioTimeStamp;
typedef struct { UInt32 mNumberChannels; UInt32 mDataByteSize; void *mData; } AudioBuffer;
typedef struct { UInt32 mNumberBuffers; AudioBuffer mBuffers[4]; } AudioBufferList;
