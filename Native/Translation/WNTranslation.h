#pragma once
#ifdef __cplusplus
extern "C" {
#endif
#ifdef _WIN32
#define WN_MT_API __declspec(dllexport)
#else
#define WN_MT_API __attribute__((visibility("default")))
#endif
WN_MT_API void * wn_translation_open(const char * path);
WN_MT_API const char * wn_translation_run(void * handle, const char * text, int to_english);
WN_MT_API void wn_translation_close(void * handle);
WN_MT_API void wn_translation_cancel(void);
WN_MT_API const char * wn_translation_error(void);
#ifdef __cplusplus
}
#endif
