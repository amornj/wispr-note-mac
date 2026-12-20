#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
#ifdef _WIN32
#define WN_API __declspec(dllexport)
#else
#define WN_API __attribute__((visibility("default")))
#endif
WN_API void * wn_speech_open(const char * path);
WN_API const char * wn_speech_decode(void * handle, const float * samples, int32_t count);
WN_API void wn_speech_close(void * handle);
WN_API void wn_speech_cancel(void);
WN_API const char * wn_speech_error(void);
#ifdef __cplusplus
}
#endif
