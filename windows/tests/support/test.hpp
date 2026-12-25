#pragma once
// Smallest possible test helper. A test is a main() that returns DONE("name").
#include "core/models.hpp"
#include <cstdio>
#include <fstream>
#include <stdexcept>
#include <string>

inline int failures = 0;
#define CHECK(test) do { if (!(test)) { std::fprintf(stderr,"%s:%d: %s\n",__FILE__,__LINE__,#test); ++failures; } } while (false)
#define DONE(name) (std::printf("%s: %s\n",failures ? "FAILED" : "OK",name), failures ? 1 : 0)

// Reads the folder written by raw_art.py.
struct RawArt : glow::ArtSource {
    std::string folder;
    explicit RawArt(std::string f) : folder(std::move(f)) {}
    glow::Image load(int id) override {
        std::ifstream in(folder+"/"+std::to_string(id)+".bgra",std::ios::binary);
        std::int32_t size[2]{};
        in.read(reinterpret_cast<char*>(size),8);
        if (!in) throw std::runtime_error("no picture "+std::to_string(id));
        glow::Image out(size[0],size[1]);
        in.read(reinterpret_cast<char*>(out.px.data()),std::streamsize(out.px.size()*4));
        if (!in) throw std::runtime_error("short picture "+std::to_string(id));
        return out;
    }
};
