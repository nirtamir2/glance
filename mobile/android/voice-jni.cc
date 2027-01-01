#include <jni.h>
#include "../voice.h"

#define BRIDGE(ret, name) extern "C" JNIEXPORT ret JNICALL Java_com_nirtamir_glance_mobile_MainActivity_##name
BRIDGE(void, configure)(JNIEnv *env, jclass, jstring path) {
    const char *p = env->GetStringUTFChars(path, nullptr);
    if (p) {
        mobile_configure(p);
        env->ReleaseStringUTFChars(path, p);
    }
}
BRIDGE(jlong, microphone)(JNIEnv *, jclass) { return mobile_microphone(); }
BRIDGE(void, connected)(JNIEnv *, jclass, jlong token) { mobile_connected(token); }
BRIDGE(void, stop)(JNIEnv *, jclass) { gc_mobile_stop(); }
BRIDGE(void, failed)(JNIEnv *, jclass, jlong token, jboolean denied) {
    mobile_failed(token, denied ? "Allow microphone access in Settings to listen." : "Microphone unavailable. Try again.");
}
BRIDGE(void, audio)(JNIEnv *env, jclass, jlong token, jshortArray array, jint n) {
    jshort data[1600];
    if (n <= 0 || n > 1600) return;
    env->GetShortArrayRegion(array, 0, n, data);
    mobile_samples(token, data, n);
}
