#pragma once
#include <string>
#include <utility>
#include <vector>

// What the app needs from FFmpeg: reading tags and details, decoding formats the system can't play,
// and cutting one song out of a whole-album file. The same job ffmpeg / ffprobe do in the Mac app.
namespace isle {

using Tags = std::vector<std::pair<std::string, std::string>>;

/// {"duration":ms,"codec":"flac","sampleRate":44100,"channels":2,"bits":16,"bitRate":900000,"tags":{...}}
std::string probe(const std::string &path);

/// Writes the picture inside a music file, exactly as stored. False when there is none.
bool cover(const std::string &path, const std::string &target);

/// Decodes [start, end) seconds (end 0 = to the end of the file) into a .wav or .flac file.
void convert(const std::string &path, const std::string &target, double start, double end, const Tags &tags,
             const std::string &picture);

}  // namespace isle
