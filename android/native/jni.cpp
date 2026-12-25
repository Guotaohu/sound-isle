// Makes codecs.cpp callable from Kotlin (library/Codecs.kt). Text goes across as UTF-8 bytes, because JNI's own
// strings can't carry every character. Files come in as open file descriptors and are closed by the caller.
#include <jni.h>
#include <stdexcept>

#include "codecs.h"

namespace {

std::string bytes(JNIEnv *env, jbyteArray value) {
    if (!value) return "";
    std::string out(size_t(env->GetArrayLength(value)), '\0');
    env->GetByteArrayRegion(value, 0, jsize(out.size()), reinterpret_cast<jbyte *>(&out[0]));
    return out;
}

jbyteArray bytes(JNIEnv *env, const std::string &value) {
    jbyteArray out = env->NewByteArray(jsize(value.size()));
    if (out) env->SetByteArrayRegion(out, 0, jsize(value.size()), reinterpret_cast<const jbyte *>(value.data()));
    return out;
}

void fail(JNIEnv *env, const char *what) { env->ThrowNew(env->FindClass("java/io/IOException"), what); }

}  // namespace

extern "C" JNIEXPORT jbyteArray JNICALL
Java_com_guotaohu_soundisle_library_Codecs_probe(JNIEnv *env, jobject, jint fd) {
    try { return bytes(env, isle::probe("fd:" + std::to_string(fd))); }
    catch (const std::exception &e) { fail(env, e.what()); return nullptr; }
}

extern "C" JNIEXPORT jboolean JNICALL
Java_com_guotaohu_soundisle_library_Codecs_cover(JNIEnv *env, jobject, jint fd, jbyteArray target) {
    try { return isle::cover("fd:" + std::to_string(fd), bytes(env, target)) ? JNI_TRUE : JNI_FALSE; }
    catch (const std::exception &e) { fail(env, e.what()); return JNI_FALSE; }
}

extern "C" JNIEXPORT void JNICALL
Java_com_guotaohu_soundisle_library_Codecs_convert(JNIEnv *env, jobject, jint fd, jbyteArray target, jdouble start,
                                                   jdouble end, jobjectArray tags, jbyteArray picture) {
    try {
        isle::Tags list;
        const jsize count = env->GetArrayLength(tags);
        for (jsize i = 0; i + 1 < count; i += 2) {
            auto key = static_cast<jbyteArray>(env->GetObjectArrayElement(tags, i));
            auto value = static_cast<jbyteArray>(env->GetObjectArrayElement(tags, i + 1));
            list.emplace_back(bytes(env, key), bytes(env, value));
            env->DeleteLocalRef(key);
            env->DeleteLocalRef(value);
        }
        isle::convert("fd:" + std::to_string(fd), bytes(env, target), start, end, list, bytes(env, picture));
    } catch (const std::exception &e) { fail(env, e.what()); }
}
