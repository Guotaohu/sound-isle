// The same functions as on the phone, from a command line, for test.mjs. Files are read as Android hands them over.
#include <cstdio>
#include <fcntl.h>
#include <string>
#include <cstdlib>
#include <cstring>
#include <stdexcept>
#include "codecs.h"

static std::string opened(const char *path) { return "fd:" + std::to_string(open(path, O_RDONLY)); }

int main(int argc, char **argv) {
    try {
        if (argc == 3 && !strcmp(argv[1], "probe")) { puts(isle::probe(opened(argv[2])).c_str()); return 0; }
        if (argc == 4 && !strcmp(argv[1], "cover")) return isle::cover(opened(argv[2]), argv[3]) ? 0 : 2;
        if (argc >= 7 && !strcmp(argv[1], "convert")) {
            isle::Tags tags;
            for (int i = 7; i + 1 < argc; i += 2) tags.emplace_back(argv[i], argv[i + 1]);
            isle::convert(opened(argv[2]), argv[3], atof(argv[4]), atof(argv[5]), tags, argv[6]);
            return 0;
        }
    } catch (const std::exception &e) { fprintf(stderr, "%s\n", e.what()); }
    return 1;
}
