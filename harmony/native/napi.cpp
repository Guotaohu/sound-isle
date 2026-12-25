// Makes codecs.cpp callable from ArkTS. Every function works on another thread and returns a Promise.
#include <functional>
#include <napi/native_api.h>
#include <stdexcept>

#include "codecs.h"

namespace {

struct Job {
    std::function<void(Job &)> work;
    napi_async_work handle = nullptr;
    napi_deferred deferred = nullptr;
    std::string text;
    std::string error;
    enum { NOTHING, TEXT, YES, NO } result = NOTHING;
};

std::string text(napi_env env, napi_value value) {
    size_t length = 0;
    if (napi_get_value_string_utf8(env, value, nullptr, 0, &length) != napi_ok) return "";
    std::string out(length + 1, '\0');
    napi_get_value_string_utf8(env, value, &out[0], length + 1, &length);
    out.resize(length);
    return out;
}

napi_value start(napi_env env, std::function<void(Job &)> work) {
    auto *job = new Job;
    job->work = std::move(work);
    napi_value promise = nullptr, name = nullptr;
    napi_create_promise(env, &job->deferred, &promise);
    napi_create_string_utf8(env, "isle_codecs", NAPI_AUTO_LENGTH, &name);
    napi_create_async_work(env, nullptr, name,
        [](napi_env, void *data) {
            auto *job = static_cast<Job *>(data);
            try { job->work(*job); } catch (const std::exception &e) { job->error = e.what(); if (job->error.empty()) job->error = "failed"; }
        },
        [](napi_env env, napi_status, void *data) {
            auto *job = static_cast<Job *>(data);
            napi_value value = nullptr;
            if (!job->error.empty()) {
                napi_value message = nullptr;
                napi_create_string_utf8(env, job->error.c_str(), job->error.size(), &message);
                napi_create_error(env, nullptr, message, &value);
                napi_reject_deferred(env, job->deferred, value);
            } else {
                if (job->result == Job::TEXT) napi_create_string_utf8(env, job->text.c_str(), job->text.size(), &value);
                else if (job->result == Job::NOTHING) napi_get_undefined(env, &value);
                else napi_get_boolean(env, job->result == Job::YES, &value);
                napi_resolve_deferred(env, job->deferred, value);
            }
            napi_delete_async_work(env, job->handle);
            delete job;
        },
        job, &job->handle);
    napi_queue_async_work(env, job->handle);
    return promise;
}

napi_value Probe(napi_env env, napi_callback_info info) {
    size_t count = 1;
    napi_value args[1] = {};
    napi_get_cb_info(env, info, &count, args, nullptr, nullptr);
    const std::string path = text(env, args[0]);
    return start(env, [path](Job &job) { job.text = isle::probe(path); job.result = Job::TEXT; });
}

napi_value Cover(napi_env env, napi_callback_info info) {
    size_t count = 2;
    napi_value args[2] = {};
    napi_get_cb_info(env, info, &count, args, nullptr, nullptr);
    const std::string path = text(env, args[0]), target = text(env, args[1]);
    return start(env, [path, target](Job &job) { job.result = isle::cover(path, target) ? Job::YES : Job::NO; });
}

napi_value Convert(napi_env env, napi_callback_info info) {
    size_t count = 6;
    napi_value args[6] = {};
    napi_get_cb_info(env, info, &count, args, nullptr, nullptr);
    const std::string path = text(env, args[0]), target = text(env, args[1]), picture = text(env, args[5]);
    double from = 0, until = 0;
    napi_get_value_double(env, args[2], &from);
    napi_get_value_double(env, args[3], &until);
    isle::Tags tags;
    uint32_t length = 0;
    napi_get_array_length(env, args[4], &length);
    for (uint32_t i = 0; i + 1 < length; i += 2) {
        napi_value key = nullptr, value = nullptr;
        napi_get_element(env, args[4], i, &key);
        napi_get_element(env, args[4], i + 1, &value);
        tags.emplace_back(text(env, key), text(env, value));
    }
    return start(env, [=](Job &) { isle::convert(path, target, from, until, tags, picture); });
}

napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor all[] = {
        {"probe", nullptr, Probe, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"cover", nullptr, Cover, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"convert", nullptr, Convert, nullptr, nullptr, nullptr, napi_default, nullptr},
    };
    napi_define_properties(env, exports, sizeof all / sizeof all[0], all);
    return exports;
}

napi_module module = {1, 0, nullptr, Init, "isle_codecs", nullptr, {nullptr}};

}  // namespace

extern "C" __attribute__((constructor)) void RegisterIsleCodecs() { napi_module_register(&module); }
