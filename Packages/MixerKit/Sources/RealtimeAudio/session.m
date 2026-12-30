/*
 * Lifetime of one tap session. Written in Objective-C on purpose: some SDKs route
 * CATapDescription through a Swift overlay whose symbols do not exist on macOS 14.
 */
#import <Foundation/Foundation.h>
#import <CoreAudio/CoreAudio.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <CoreAudio/CATapDescription.h>
#include <libproc.h>
#include <stddef.h>
#include <unistd.h>

#include "MixerAudio.h"
#include "render.h"

struct MXSession {
    AudioObjectID tap;
    AudioObjectID aggregate;
    AudioDeviceIOProcID proc;
    bool running;
    double sample_rate;
    MXChain *chain;
    MXRender render;
};

static AudioObjectPropertyAddress mx_address(AudioObjectPropertySelector selector,
                                             AudioObjectPropertyScope scope)
{
    AudioObjectPropertyAddress a = { selector, scope, kAudioObjectPropertyElementMain };
    return a;
}

static uint32_t mx_stream_count(AudioObjectID device, AudioObjectPropertyScope scope)
{
    AudioObjectPropertyAddress a = mx_address(kAudioDevicePropertyStreams, scope);
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(device, &a, 0, NULL, &size) != noErr) return 0;
    return size / (UInt32)sizeof(AudioStreamID);
}

/* Run only the tap's input streams, so a headset microphone is never opened. */
static OSStatus mx_enable_only_tap_inputs(AudioObjectID aggregate, AudioDeviceIOProcID proc,
                                          uint32_t tap_streams)
{
    uint32_t count = mx_stream_count(aggregate, kAudioObjectPropertyScopeInput);
    if (count <= tap_streams) return noErr;

    UInt32 size = (UInt32)(offsetof(AudioHardwareIOProcStreamUsage, mStreamIsOn) + count * sizeof(UInt32));
    AudioHardwareIOProcStreamUsage *usage = calloc(1, size);
    if (usage == NULL) return kAudioHardwareUnspecifiedError;
    usage->mIOProc = (void *)proc;
    usage->mNumberStreams = count;
    for (uint32_t i = 0; i < count; i++) usage->mStreamIsOn[i] = (i >= count - tap_streams) ? 1 : 0;

    AudioObjectPropertyAddress a = mx_address(kAudioDevicePropertyIOProcStreamUsage,
                                              kAudioObjectPropertyScopeInput);
    OSStatus status = AudioObjectSetPropertyData(aggregate, &a, 0, NULL, size, usage);
    free(usage);
    return status;
}

int32_t mx_session_create(const uint32_t *process_objects, uint32_t process_count,
                          uint32_t output_device, bool mutes_original, MXSession **out_session)
{
    if (process_objects == NULL || process_count == 0 || out_session == NULL) {
        return kAudioHardwareIllegalOperationError;
    }
    *out_session = NULL;

    @autoreleasepool {
        CFStringRef uid_ref = NULL;
        UInt32 size = sizeof uid_ref;
        AudioObjectPropertyAddress uid_address =
            mx_address(kAudioDevicePropertyDeviceUID, kAudioObjectPropertyScopeGlobal);
        OSStatus status = AudioObjectGetPropertyData(output_device, &uid_address, 0, NULL, &size, &uid_ref);
        if (status != noErr) return status;
        if (uid_ref == NULL) return kAudioHardwareBadDeviceError;
        NSString *output_uid = CFBridgingRelease(uid_ref);

        MXSession *s = calloc(1, sizeof *s);
        if (s == NULL) return kAudioHardwareUnspecifiedError;
        s->tap = kAudioObjectUnknown;
        s->aggregate = kAudioObjectUnknown;

        NSMutableArray<NSNumber *> *processes = [NSMutableArray arrayWithCapacity:process_count];
        for (uint32_t i = 0; i < process_count; i++) [processes addObject:@(process_objects[i])];

        CATapDescription *description = [[CATapDescription alloc] initStereoMixdownOfProcesses:processes];
        NSUUID *uuid = [NSUUID UUID];
        [description setUUID:uuid];
        [description setName:@"Volume Mixer tap"];
        [description setPrivate:YES];
        [description setMuteBehavior:(mutes_original ? CATapMutedWhenTapped : CATapUnmuted)];

        status = AudioHardwareCreateProcessTap(description, &s->tap);
        if (status != noErr) { mx_session_destroy(s); return status; }

        AudioStreamBasicDescription format = {0};
        size = sizeof format;
        AudioObjectPropertyAddress format_address =
            mx_address(kAudioTapPropertyFormat, kAudioObjectPropertyScopeGlobal);
        status = AudioObjectGetPropertyData(s->tap, &format_address, 0, NULL, &size, &format);
        if (status != noErr) { mx_session_destroy(s); return status; }
        if (format.mFormatID != kAudioFormatLinearPCM || !(format.mFormatFlags & kAudioFormatFlagIsFloat)
            || format.mBitsPerChannel != 32) {
            mx_session_destroy(s);
            return kAudioDeviceUnsupportedFormatError;
        }
        uint32_t tap_buffers = (format.mFormatFlags & kAudioFormatFlagIsNonInterleaved)
            ? format.mChannelsPerFrame : 1;

        NSDictionary *aggregate = @{
            @(kAudioAggregateDeviceNameKey): @"Volume Mixer",
            @(kAudioAggregateDeviceUIDKey):
                [@"com.volumemixer.aggregate." stringByAppendingString:uuid.UUIDString],
            @(kAudioAggregateDeviceMainSubDeviceKey): output_uid,
            @(kAudioAggregateDeviceIsPrivateKey): @YES,
            @(kAudioAggregateDeviceIsStackedKey): @NO,
            @(kAudioAggregateDeviceTapAutoStartKey): @YES,
            @(kAudioAggregateDeviceSubDeviceListKey): @[ @{ @(kAudioSubDeviceUIDKey): output_uid } ],
            @(kAudioAggregateDeviceTapListKey): @[ @{
                @(kAudioSubTapUIDKey): uuid.UUIDString,
                @(kAudioSubTapDriftCompensationKey): @YES,
            } ],
        };
        status = AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)aggregate, &s->aggregate);
        if (status != noErr) { mx_session_destroy(s); return status; }

        /* The streams of a new aggregate can take a moment to appear. */
        uint32_t expected_inputs = mx_stream_count(output_device, kAudioObjectPropertyScopeInput) + tap_buffers;
        bool ready = false;
        for (int attempt = 0; attempt < 200 && !ready; attempt++) {
            ready = mx_stream_count(s->aggregate, kAudioObjectPropertyScopeInput) >= expected_inputs
                && mx_stream_count(s->aggregate, kAudioObjectPropertyScopeOutput) > 0;
            if (!ready) usleep(10000);
        }
        if (!ready) { mx_session_destroy(s); return kAudioHardwareNotReadyError; }

        UInt32 stereo[2] = { 1, 2 };
        size = sizeof stereo;
        AudioObjectPropertyAddress stereo_address =
            mx_address(kAudioDevicePropertyPreferredChannelsForStereo, kAudioObjectPropertyScopeOutput);
        if (AudioObjectGetPropertyData(output_device, &stereo_address, 0, NULL, &size, stereo) != noErr
            || stereo[0] == 0 || stereo[1] == 0) {
            stereo[0] = 1;
            stereo[1] = 2;
        }

        Float64 rate = 48000.0;
        size = sizeof rate;
        AudioObjectPropertyAddress rate_address =
            mx_address(kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal);
        AudioObjectGetPropertyData(s->aggregate, &rate_address, 0, NULL, &size, &rate);

        s->sample_rate = rate;
        mx_render_init(&s->render, rate, tap_buffers, stereo[0] - 1, stereo[1] - 1, mutes_original);

        status = AudioDeviceCreateIOProcID(s->aggregate, mx_ioproc, &s->render, &s->proc);
        if (status != noErr) { mx_session_destroy(s); return status; }

        status = mx_enable_only_tap_inputs(s->aggregate, s->proc, tap_buffers);
        if (status != noErr) { mx_session_destroy(s); return status; }

        *out_session = s;
    }
    return noErr;
}

int32_t mx_session_start(MXSession *s)
{
    if (s == NULL) return kAudioHardwareIllegalOperationError;
    if (s->running) return noErr;
    OSStatus status = AudioDeviceStart(s->aggregate, s->proc);
    s->running = status == noErr;
    return status;
}

int32_t mx_session_stop(MXSession *s)
{
    if (s == NULL || !s->running) return noErr;
    OSStatus status = AudioDeviceStop(s->aggregate, s->proc);
    s->running = false;
    return status;
}

void mx_session_destroy(MXSession *s)
{
    if (s == NULL) return;
    mx_session_stop(s);
    if (s->proc != NULL) AudioDeviceDestroyIOProcID(s->aggregate, s->proc);
    if (s->aggregate != kAudioObjectUnknown) AudioHardwareDestroyAggregateDevice(s->aggregate);
    if (s->tap != kAudioObjectUnknown) AudioHardwareDestroyProcessTap(s->tap);
    mx_chain_destroy(s->chain);     /* after the IOProc is gone */
    free(s);
}

void mx_session_set_gain(MXSession *s, float gain)
{
    if (s != NULL) mx_render_set_gain(&s->render, gain, !s->running);
}

bool mx_session_set_effects(MXSession *s, const MXEffectParams *params)
{
    if (s == NULL || params == NULL) return false;
    bool wanted = false;
    for (int i = 0; i < MX_FX_COUNT; i++) wanted = wanted || (params->enabled[i] && !params->bypass);

    if (s->chain == NULL) {
        if (!wanted) return true;              /* don't allocate buffers nobody will use */
        s->chain = mx_chain_create(s->sample_rate);
        if (s->chain == NULL) return false;
        mx_chain_set_params(s->chain, params);
        atomic_store(&s->render.chain, s->chain);
    } else {
        mx_chain_set_params(s->chain, params);
    }
    return true;
}

void mx_session_spectrum(MXSession *s, float *bands, uint32_t band_count)
{
    if (s == NULL) return;
    float samples[1024];
    mx_render_copy_scope(&s->render, samples, 1024);
    mx_spectrum(samples, 1024, s->sample_rate, bands, band_count);
}

float mx_session_take_peak(MXSession *s) { return s != NULL ? mx_render_take_peak(&s->render) : 0.0f; }

bool mx_session_take_signal(MXSession *s) { return s != NULL && mx_render_take_signal(&s->render); }

int32_t mx_process_path(pid_t pid, char *buffer, uint32_t size)
{
    if (buffer == NULL || size == 0) return 0;
    buffer[0] = '\0';
    int length = proc_pidpath(pid, buffer, size);
    return length > 0 ? length : 0;
}
