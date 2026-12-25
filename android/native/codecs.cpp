#include "codecs.h"

#include <cerrno>
#include <cstdio>
#include <memory>
#include <stdexcept>
#include <sys/stat.h>
#include <unistd.h>

extern "C" {
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/audio_fifo.h>
#include <libavutil/channel_layout.h>
#include <libavutil/opt.h>
#include <libswresample/swresample.h>
}

namespace isle {
namespace {

/// A file Android has already opened for the app ("fd:12"): SAF hands out open files, not paths.
struct OpenFile {
    int fd;
    int64_t at;
    int64_t size;

    static int read(void *self, uint8_t *into, int length) {
        auto *file = static_cast<OpenFile *>(self);
        const ssize_t got = pread(file->fd, into, size_t(length), off_t(file->at));
        if (got <= 0) return got == 0 ? AVERROR_EOF : AVERROR(errno);
        file->at += got;
        return int(got);
    }

    static int64_t seek(void *self, int64_t offset, int whence) {
        auto *file = static_cast<OpenFile *>(self);
        if (whence & AVSEEK_SIZE) return file->size;
        const int64_t from = (whence & 3) == SEEK_CUR ? file->at : (whence & 3) == SEEK_END ? file->size : 0;
        if (from + offset < 0) return AVERROR(EINVAL);
        return file->at = from + offset;
    }
};

void release(AVIOContext *io) {
    if (!io) return;
    delete static_cast<OpenFile *>(io->opaque);
    av_freep(&io->buffer);
    avio_context_free(&io);
}

struct CloseInput {
    void operator()(AVFormatContext *c) const {
        AVIOContext *own = c->flags & AVFMT_FLAG_CUSTOM_IO ? c->pb : nullptr;
        avformat_close_input(&c);
        release(own);
    }
};
struct CloseOutput {
    void operator()(AVFormatContext *c) const {
        if (c->pb) avio_closep(&c->pb);
        avformat_free_context(c);
    }
};
struct FreeCodec { void operator()(AVCodecContext *c) const { avcodec_free_context(&c); } };
struct FreePacket { void operator()(AVPacket *p) const { av_packet_free(&p); } };
struct FreeFrame { void operator()(AVFrame *f) const { av_frame_free(&f); } };
struct FreeSwr { void operator()(SwrContext *s) const { swr_free(&s); } };
struct FreeFifo { void operator()(AVAudioFifo *f) const { av_audio_fifo_free(f); } };
using Input = std::unique_ptr<AVFormatContext, CloseInput>;
using Output = std::unique_ptr<AVFormatContext, CloseOutput>;
using Codec = std::unique_ptr<AVCodecContext, FreeCodec>;
using Packet = std::unique_ptr<AVPacket, FreePacket>;
using Frame = std::unique_ptr<AVFrame, FreeFrame>;

int check(int code, const char *what) {
    if (code < 0) {
        char text[128];
        av_strerror(code, text, sizeof text);
        throw std::runtime_error(std::string(what) + ": " + text);
    }
    return code;
}

Input open(const std::string &path) {
    AVFormatContext *raw = nullptr;
    AVIOContext *own = nullptr;
    if (path.compare(0, 3, "fd:") == 0) {
        const int fd = std::stoi(path.substr(3));
        struct stat info {};
        if (fstat(fd, &info) != 0) throw std::runtime_error("file");
        constexpr int block = 64 * 1024;
        own = avio_alloc_context(static_cast<uint8_t *>(av_malloc(block)), block, 0, new OpenFile{fd, 0, int64_t(info.st_size)},
                                 OpenFile::read, nullptr, OpenFile::seek);
        raw = avformat_alloc_context();
        raw->pb = own;
    }
    // On failure FFmpeg frees the context, but never a reader of ours.
    const int code = avformat_open_input(&raw, own ? nullptr : path.c_str(), nullptr, nullptr);
    if (code < 0) release(own);
    check(code, "open");
    Input input(raw);
    check(avformat_find_stream_info(raw, nullptr), "streams");
    return input;
}

std::string quoted(const std::string &value) {
    std::string out = "\"";
    for (unsigned char c : value) {
        if (c == '"' || c == '\\') { out += '\\'; out += char(c); }
        else if (c < 0x20) { char text[8]; snprintf(text, sizeof text, "\\u%04x", c); out += text; }
        else out += char(c);
    }
    return out + "\"";
}

/// Width and height from a JPEG's frame header, which the FLAC muxer writes next to the picture.
bool jpegSize(const std::vector<uint8_t> &data, int &width, int &height) {
    if (data.size() < 4 || data[0] != 0xFF || data[1] != 0xD8) return false;
    for (size_t i = 2; i + 9 < data.size();) {
        if (data[i] != 0xFF) return false;
        const uint8_t kind = data[i + 1];
        if (kind >= 0xC0 && kind <= 0xCF && kind != 0xC4 && kind != 0xC8 && kind != 0xCC) {
            height = data[i + 5] << 8 | data[i + 6];
            width = data[i + 7] << 8 | data[i + 8];
            return width > 0 && height > 0;
        }
        i += 2 + (data[i + 2] << 8 | data[i + 3]);
    }
    return false;
}

std::vector<uint8_t> readAll(const std::string &path) {
    std::vector<uint8_t> data;
    if (FILE *file = path.empty() ? nullptr : fopen(path.c_str(), "rb")) {
        uint8_t block[16384];
        while (size_t n = fread(block, 1, sizeof block, file)) data.insert(data.end(), block, block + n);
        fclose(file);
    }
    return data;
}

/// Takes decoded sound and writes it to the target in the frame size its encoder wants.
class Writer {
  public:
    Writer(const std::string &target, const AVCodecContext *from, bool flac, bool deep, const Tags &tags, const std::string &picture) {
        AVFormatContext *raw = nullptr;
        check(avformat_alloc_output_context2(&raw, nullptr, flac ? "flac" : "wav", target.c_str()), "output");
        file.reset(raw);
        const AVCodec *kind = avcodec_find_encoder(flac ? AV_CODEC_ID_FLAC : deep ? AV_CODEC_ID_PCM_S24LE : AV_CODEC_ID_PCM_S16LE);
        if (!kind) throw std::runtime_error("encoder missing");
        encoder.reset(avcodec_alloc_context3(kind));
        encoder->sample_rate = from->sample_rate;
        encoder->sample_fmt = deep ? AV_SAMPLE_FMT_S32 : AV_SAMPLE_FMT_S16;
        if (deep) encoder->bits_per_raw_sample = 24;
        encoder->time_base = {1, from->sample_rate};
        if (from->ch_layout.order == AV_CHANNEL_ORDER_UNSPEC) av_channel_layout_default(&encoder->ch_layout, from->ch_layout.nb_channels);
        else check(av_channel_layout_copy(&encoder->ch_layout, &from->ch_layout), "channels");
        if (raw->oformat->flags & AVFMT_GLOBALHEADER) encoder->flags |= AV_CODEC_FLAG_GLOBAL_HEADER;
        check(avcodec_open2(encoder.get(), kind, nullptr), "encoder");
        sound = avformat_new_stream(raw, nullptr);
        check(avcodec_parameters_from_context(sound->codecpar, encoder.get()), "output stream");
        sound->time_base = encoder->time_base;
        for (const auto &tag : tags) if (!tag.second.empty()) av_dict_set(&raw->metadata, tag.first.c_str(), tag.second.c_str(), 0);

        const std::vector<uint8_t> image = flac ? readAll(picture) : std::vector<uint8_t>();
        int width = 0, height = 0;
        AVStream *art = nullptr;
        if (jpegSize(image, width, height)) {
            art = avformat_new_stream(raw, nullptr);
            art->codecpar->codec_type = AVMEDIA_TYPE_VIDEO;
            art->codecpar->codec_id = AV_CODEC_ID_MJPEG;
            art->codecpar->width = width;
            art->codecpar->height = height;
            art->codecpar->format = AV_PIX_FMT_YUVJ420P;
            art->disposition = AV_DISPOSITION_ATTACHED_PIC;
            art->time_base = {1, 90000};
        }
        check(avio_open(&raw->pb, target.c_str(), AVIO_FLAG_WRITE), "create");
        check(avformat_write_header(raw, nullptr), "header");
        if (art) {
            Packet packet(av_packet_alloc());
            check(av_new_packet(packet.get(), int(image.size())), "picture");
            std::copy(image.begin(), image.end(), packet->data);
            packet->stream_index = art->index;
            packet->flags |= AV_PKT_FLAG_KEY;
            packet->pts = packet->dts = 0;
            check(av_interleaved_write_frame(raw, packet.get()), "picture");
        }

        SwrContext *s = nullptr;
        check(swr_alloc_set_opts2(&s, &encoder->ch_layout, encoder->sample_fmt, encoder->sample_rate,
                                  &encoder->ch_layout, from->sample_fmt, from->sample_rate, 0, nullptr), "resampler");
        swr.reset(s);
        check(swr_init(s), "resampler");
        fifo.reset(av_audio_fifo_alloc(encoder->sample_fmt, encoder->ch_layout.nb_channels, 8192));
        block = encoder->frame_size > 0 ? encoder->frame_size : 4096;
    }

    /// Samples [skip, skip + count) of a decoded frame.
    void add(const AVFrame *frame, int skip, int count) {
        Frame ready(av_frame_alloc());
        ready->nb_samples = count;
        ready->format = encoder->sample_fmt;
        av_channel_layout_copy(&ready->ch_layout, &encoder->ch_layout);
        check(av_frame_get_buffer(ready.get(), 0), "memory");
        const auto format = AVSampleFormat(frame->format);
        const int channels = frame->ch_layout.nb_channels;
        const bool planar = av_sample_fmt_is_planar(format);
        const int step = av_get_bytes_per_sample(format) * (planar ? 1 : channels);
        std::vector<const uint8_t *> from(planar ? channels : 1);
        for (size_t i = 0; i < from.size(); i++) from[i] = frame->extended_data[i] + ptrdiff_t(skip) * step;
        const int got = check(swr_convert(swr.get(), ready->extended_data, count, from.data(), count), "convert");
        check(av_audio_fifo_write(fifo.get(), reinterpret_cast<void **>(ready->extended_data), got), "buffer");
        while (av_audio_fifo_size(fifo.get()) >= block) encode(block);
    }

    void finish() {
        if (const int rest = av_audio_fifo_size(fifo.get())) encode(rest);
        send(nullptr);
        check(av_write_trailer(file.get()), "finish");
        check(avio_closep(&file->pb), "finish");
        if (written == 0) throw std::runtime_error("no sound");
    }

  private:
    void encode(int count) {
        Frame frame(av_frame_alloc());
        frame->nb_samples = count;
        frame->format = encoder->sample_fmt;
        frame->sample_rate = encoder->sample_rate;
        av_channel_layout_copy(&frame->ch_layout, &encoder->ch_layout);
        check(av_frame_get_buffer(frame.get(), 0), "memory");
        av_audio_fifo_read(fifo.get(), reinterpret_cast<void **>(frame->extended_data), count);
        frame->pts = written;
        written += count;
        send(frame.get());
    }

    void send(const AVFrame *frame) {
        check(avcodec_send_frame(encoder.get(), frame), "encode");
        Packet packet(av_packet_alloc());
        while (avcodec_receive_packet(encoder.get(), packet.get()) >= 0) {
            av_packet_rescale_ts(packet.get(), encoder->time_base, sound->time_base);
            packet->stream_index = sound->index;
            check(av_interleaved_write_frame(file.get(), packet.get()), "write");
        }
    }

    Output file;
    Codec encoder;
    std::unique_ptr<SwrContext, FreeSwr> swr;
    std::unique_ptr<AVAudioFifo, FreeFifo> fifo;
    AVStream *sound = nullptr;
    int block = 4096;
    int64_t written = 0;
};

}  // namespace

std::string probe(const std::string &path) {
    Input input = open(path);
    const int at = check(av_find_best_stream(input.get(), AVMEDIA_TYPE_AUDIO, -1, -1, nullptr, 0), "no audio");
    const AVStream *stream = input->streams[at];
    const AVCodecParameters *p = stream->codecpar;
    const int bits = p->bits_per_raw_sample ? p->bits_per_raw_sample : p->bits_per_coded_sample;
    const int64_t rate = p->bit_rate ? p->bit_rate : input->bit_rate;
    std::string out = "{\"duration\":" + std::to_string(input->duration > 0 ? input->duration / 1000 : 0) +
        ",\"codec\":" + quoted(avcodec_get_name(p->codec_id)) + ",\"sampleRate\":" + std::to_string(p->sample_rate) +
        ",\"channels\":" + std::to_string(p->ch_layout.nb_channels) + ",\"bits\":" + std::to_string(bits) +
        ",\"bitRate\":" + std::to_string(rate) + ",\"tags\":{";
    bool first = true;
    // Ogg keeps its tags with the stream, everything else with the file.
    for (const AVDictionary *tags : {input->metadata, stream->metadata}) {
        const AVDictionaryEntry *tag = nullptr;
        while ((tag = av_dict_iterate(tags, tag))) {
            out += (first ? "" : ",") + quoted(tag->key) + ":" + quoted(tag->value);
            first = false;
        }
    }
    return out + "}}";
}

bool cover(const std::string &path, const std::string &target) {
    Input input = open(path);
    for (unsigned i = 0; i < input->nb_streams; i++) {
        const AVStream *stream = input->streams[i];
        if (!(stream->disposition & AV_DISPOSITION_ATTACHED_PIC) || stream->attached_pic.size <= 0) continue;
        FILE *file = fopen(target.c_str(), "wb");
        if (!file) return false;
        const size_t size = size_t(stream->attached_pic.size);
        const bool whole = fwrite(stream->attached_pic.data, 1, size, file) == size;
        return fclose(file) == 0 && whole;
    }
    return false;
}

void convert(const std::string &path, const std::string &target, double start, double end, const Tags &tags,
             const std::string &picture) {
    Input input = open(path);
    const int at = check(av_find_best_stream(input.get(), AVMEDIA_TYPE_AUDIO, -1, -1, nullptr, 0), "no audio");
    AVStream *stream = input->streams[at];
    const AVCodec *kind = avcodec_find_decoder(stream->codecpar->codec_id);
    if (!kind) throw std::runtime_error("decoder missing");
    Codec decoder(avcodec_alloc_context3(kind));
    check(avcodec_parameters_to_context(decoder.get(), stream->codecpar), "decoder");
    decoder->pkt_timebase = stream->time_base;
    check(avcodec_open2(decoder.get(), kind, nullptr), "decoder");

    const int rate = stream->codecpar->sample_rate;
    const int64_t zero = stream->start_time == AV_NOPTS_VALUE ? 0 : stream->start_time;
    const int64_t from = int64_t(start * rate + 0.5);
    const int64_t until = end > 0 ? int64_t(end * rate + 0.5) : INT64_MAX;
    if (from > 0) {
        // A little early: some decoders need a moment to settle. What comes before the start is dropped.
        const int64_t ts = zero + av_rescale_q(std::max<int64_t>(0, from - rate / 2), {1, rate}, stream->time_base);
        check(av_seek_frame(input.get(), at, ts, AVSEEK_FLAG_BACKWARD), "seek");
    }

    std::unique_ptr<Writer> writer;
    Packet packet(av_packet_alloc());
    Frame frame(av_frame_alloc());
    int64_t place = -1;
    bool done = false;
    auto drain = [&] {
        while (!done && avcodec_receive_frame(decoder.get(), frame.get()) >= 0) {
            if (!writer) {
                const auto format = av_get_packed_sample_fmt(AVSampleFormat(frame->format));
                const bool flac = target.size() > 5 && target.compare(target.size() - 5, 5, ".flac") == 0;
                const bool deep = format == AV_SAMPLE_FMT_S32 || (stream->codecpar->bits_per_raw_sample > 16);
                writer = std::make_unique<Writer>(target, decoder.get(), flac, deep, tags, picture);
            }
            // Count samples from the first timestamp; later timestamps in some formats are rounded.
            if (place < 0) {
                place = frame->best_effort_timestamp == AV_NOPTS_VALUE ? 0
                    : std::max<int64_t>(0, av_rescale_q(frame->best_effort_timestamp - zero, stream->time_base, {1, rate}));
            }
            const int64_t skip = std::max<int64_t>(0, from - place);
            const int64_t stop = std::min<int64_t>(frame->nb_samples, until - place);
            if (stop > skip) writer->add(frame.get(), int(skip), int(stop - skip));
            place += frame->nb_samples;
            done = place >= until;
            av_frame_unref(frame.get());
        }
    };
    while (!done && av_read_frame(input.get(), packet.get()) >= 0) {
        // A damaged packet is skipped, like a player would.
        if (packet->stream_index == at && avcodec_send_packet(decoder.get(), packet.get()) >= 0) drain();
        av_packet_unref(packet.get());
    }
    if (!done) {
        avcodec_send_packet(decoder.get(), nullptr);
        drain();
    }
    if (!writer) throw std::runtime_error("no sound");
    writer->finish();
}

}  // namespace isle
