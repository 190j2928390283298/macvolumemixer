#pragma once

#include <stdbool.h>
#include <stdint.h>
#include <sys/types.h>

#include "MixerEffects.h"

#ifdef __cplusplus
extern "C" {
#endif

/// One process tap + private aggregate device + real-time callback.
typedef struct MXSession MXSession;

/// Creates a session for a set of Core Audio *process object* IDs.
///
/// mutes_original == true  : "control". The app's own output is silenced while the session
///                           runs and replayed to `output_device` at the session gain.
/// mutes_original == false : "probe". The app keeps playing untouched and nothing is replayed.
///                           Used to prove that capture works before anything is muted.
///
/// Returns 0 (noErr) on success, otherwise a Core Audio OSStatus.
int32_t mx_session_create(const uint32_t *process_objects,
                          uint32_t process_count,
                          uint32_t output_device,
                          bool mutes_original,
                          MXSession **out_session);

int32_t mx_session_start(MXSession *session);
int32_t mx_session_stop(MXSession *session);
void mx_session_destroy(MXSession *session);

/// Linear gain, clamped to 0...1. Changes are ramped by the callback to avoid clicks.
void mx_session_set_gain(MXSession *session, float gain);

/// Highest output sample magnitude since the previous call.
float mx_session_take_peak(MXSession *session);

/// Applies an effect chain that belongs to this session only. Has no effect on a probe.
/// Returns false if the chain's buffers could not be allocated.
bool mx_session_set_effects(MXSession *session, const MXEffectParams *params);

/// Spectrum of this session's recent output (0...1 per band).
void mx_session_spectrum(MXSession *session, float *bands, uint32_t band_count);

/// True if any non-zero sample was captured since the previous call.
bool mx_session_take_signal(MXSession *session);

/// Executable path of a process (wrapper around proc_pidpath). Returns the length, or 0.
int32_t mx_process_path(pid_t pid, char *buffer, uint32_t size);

#ifdef __cplusplus
}
#endif
