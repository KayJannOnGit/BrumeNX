// uisim - the Gpu class on the PC. Nothing is drawn here: while a frame is captured, every command is written to a
// file (out/<name>.bin) that view.html replays with the real shaders (WebGL 2). Textures given with their pixels are
// written once (out/tex<descriptor>.bin). Halcyon (step 1): each program is known BY NAME (out/progs.json, the shaders it
// was made from), and every mesh drawn with mesh_vsh is replayed; its geometry is written ONCE (out/mesh<hash>.bin) and a
// frame only carries its uniforms and that hash (a console model at 60 frames a second would not fit through the pipe).
#include "../../src/Gpu.hpp"
#include <cstdio>
#include <cstdlib>
#include <cstring>

extern "C" {
    extern FILE *g_simOut;                 // main.cpp: open while a frame is captured
    extern const char *g_simDir;           // where the files go
}

double g_simFill[40];                     // (perf) covered pixels per ui_fsh mode, this frame (main.cpp prints them on a shot)
int    g_simQuads[40];
int    g_simMeshes = 0, g_simMeshIdx = 0, g_simProgs = 0;   // (perf) 3D draws and their indices, program changes, this frame
namespace {
    enum : uint32_t { kBindTarget = 1, kBindScreen, kUseProgram, kUniforms, kTextures, kFullscreen, kUi, kBeginUi,
                      kCubeQuads, kScissor, kBeginMesh, kMesh, kBeginOverlay, kEndOverlay, kMeshState, kMeshRef };
    void Rec(uint32_t type, uint32_t a, uint32_t b, const void *data, uint32_t bytes) {
        if (!g_simOut) return;
        const uint32_t h[4] = { type, a, b, bytes };
        fwrite(h, 4, 4, g_simOut);
        if (bytes) fwrite(data, 1, bytes, g_simOut);
    }
    uint32_t s_texGen[256];               // how many times each texture was written (the browser asks again when it grows)
    void DumpTex(uint32_t id, int w, int h, int fmt, const void *px, uint32_t bytes) {
        if (!px || !bytes) return;
        char path[512], tmp[520];
        snprintf(path, sizeof path, "%s/tex%u.bin", g_simDir, id);
        snprintf(tmp, sizeof tmp, "%s.tmp", path);
        if (FILE *f = fopen(tmp, "wb")) {
            const uint32_t hd[4] = { (uint32_t)w, (uint32_t)h, (uint32_t)fmt, bytes };
            fwrite(hd, 4, 4, f); fwrite(px, 1, bytes, f); fclose(f);
            rename(tmp, path);                 // (never half a texture)
            if (id < 256) s_texGen[id]++;
        }
    }
    struct SimBlock { void *cpu; uint32_t size; };
    const void *s_progFs[16];
    int s_progs = 0;
    int s_fmt[256];                       // the format of each placed texture (StreamTexture gives only its data)
    uint8_t *s_texCopy[256];              // a copy of the small raw textures (StreamRows patches it)
    uint32_t s_texBytes[256];
    uint32_t s_prog = 0;                  // v73: the program in use (4 = icon_fsh, the pebbles: their meshes are written)
    uint8_t s_meshUbo[0x200];             // v73: the Mesh block as the shaders see it (SetMeshUniforms may update a part)
    const char *s_vsName[16], *s_fsName[16];
    bool s_progMesh[16];                  // its meshes are replayed (made with mesh_vsh)
    uint64_t s_meshDone[512];             // the geometries already written (out/mesh<hash>.bin)
    int s_meshDoneN = 0;
}

// tools/uisim/build.sh makes this table from shaders.h (each translation unit has its own copy of the arrays: they are
// matched by their bytes, not their address)
struct SimShader { const void *p; unsigned n; const char *name; };
extern const SimShader g_simShaders[];
namespace {
    const char *ShaderName(const void *p, uint32_t n) {
        for (const SimShader *s = g_simShaders; s->p; s++)
            if (s->n == n && !memcmp(s->p, p, n)) return s->name;
        return nullptr;
    }
    void WriteAtomic(const char *name, const void *a, uint32_t an, const void *b, uint32_t bn, const void *c, uint32_t cn) {
        char path[512], tmp[520];
        snprintf(path, sizeof path, "%s/%s", g_simDir, name);
        snprintf(tmp, sizeof tmp, "%s.tmp", path);
        if (FILE *f = fopen(tmp, "wb")) {
            if (an) fwrite(a, 1, an, f);
            if (bn) fwrite(b, 1, bn, f);
            if (cn) fwrite(c, 1, cn, f);
            fclose(f); rename(tmp, path);          // (the browser never reads half a file)
        }
    }
    void WritePrograms() {
        char js[4096]; int o = snprintf(js, sizeof js, "[");
        for (int i = 0; i < s_progs && i < 16 && o < (int)sizeof js - 128; i++)
            o += snprintf(js + o, sizeof js - o, "%s{\"vs\":\"%s\",\"fs\":\"%s\"}", i ? "," : "",
                          s_vsName[i] ? s_vsName[i] : "", s_fsName[i] ? s_fsName[i] : "");
        o += snprintf(js + o, sizeof js - o, "]\n");
        WriteAtomic("progs.json", js, (uint32_t)o, nullptr, 0, nullptr, 0);
    }
    uint64_t Fnv(uint64_t h, const void *d, uint32_t n) {
        const uint8_t *p = (const uint8_t *)d;
        for (uint32_t i = 0; i < n; i++) { h ^= p[i]; h *= 1099511628211ull; }
        return h;
    }
}

extern "C" {
    void *dkMemBlockGetCpuAddr(DkMemBlock mb) { return mb ? ((SimBlock *)mb)->cpu : nullptr; }
    DkGpuAddr dkMemBlockGetGpuAddr(DkMemBlock mb) { return mb ? (DkGpuAddr)(uintptr_t)((SimBlock *)mb)->cpu : 0; }
    uint32_t dkMemBlockGetSize(DkMemBlock mb) { return mb ? ((SimBlock *)mb)->size : 0; }
}

namespace brume {
    bool Gpu::Init(NWindow *) { m_w = 1280; m_h = 720; m_docked = false; return true; }
    void Gpu::Shutdown() {}
    void Gpu::CheckMode() {}
    bool Gpu::MakeTarget(Target &t, int w, int h, uint32_t id) { t.w = w; t.h = h; t.descriptorId = id; return true; }
    bool Gpu::MakeTexture(Target &t, int w, int h, DkImageFormat fmt, uint32_t bpp, const void *px, uint32_t id) {
        t.w = w; t.h = h; t.descriptorId = id;
        if (id < 256) s_fmt[id] = (int)fmt;
        DumpTex(id, w, h, (int)fmt, px, (uint32_t)w * (uint32_t)h * bpp);
        return true;
    }
    bool Gpu::MakeTextureRaw(Target &t, int w, int h, DkImageFormat fmt, const void *data, uint32_t bytes, uint32_t id, uint32_t) {
        t.w = w; t.h = h; t.descriptorId = id;
        if (id < 256) s_fmt[id] = (int)fmt;
        if (id < 256 && data && bytes <= (1u << 20)) {       // (a small one is kept: rows may be streamed into it)
            free(s_texCopy[id]); s_texCopy[id] = (uint8_t *)malloc(bytes);
            if (s_texCopy[id]) { memcpy(s_texCopy[id], data, bytes); s_texBytes[id] = bytes; }
        }
        DumpTex(id, w, h, (int)fmt, data, bytes);
        return true;
    }
    uint32_t Gpu::ImageBytes(int w, int h, DkImageFormat, uint32_t, uint32_t *align) const { if (align) *align = 512; return (uint32_t)(w * h * 4); }
    uint32_t Gpu::ReserveImage(uint32_t bytes, uint32_t) { const uint32_t o = m_imgUsed; m_imgUsed += bytes; return o; }
    bool Gpu::PlaceTexture(Target &t, uint32_t, int w, int h, DkImageFormat fmt, uint32_t, uint32_t id) {
        t.w = w; t.h = h; t.descriptorId = id;
        if (id < 256) s_fmt[id] = (int)fmt;
        if (id < 256 && fmt == DkImageFormat_RGB_BC1) {           // (Halcyon's pages: an empty BC1 sheet, filled by StreamRows)
            const uint32_t bytes = (uint32_t)w * (uint32_t)h / 2;
            free(s_texCopy[id]); s_texCopy[id] = (uint8_t *)calloc(bytes, 1);
            if (s_texCopy[id]) { s_texBytes[id] = bytes; DumpTex(id, w, h, (int)fmt, s_texCopy[id], bytes); }
        }
        return true;
    }
    bool Gpu::StreamTexture(const Target &t, const void *data, uint32_t bytes, uint32_t) {
        DumpTex(t.descriptorId, t.w, t.h, t.descriptorId < 256 ? s_fmt[t.descriptorId] : 0, data, bytes);
        return true;
    }
    // (BC1 rows sent into a texture: patched into a copy of it, written again - Halcyon's labels)
    bool Gpu::StreamRows(const Target &t, const void *data, uint32_t y, uint32_t rows) {
        const uint32_t id = t.descriptorId;
        if (id >= 256 || !s_texCopy[id] || !data || (y & 3) || (rows & 3)) return true;
        const uint32_t rowBytes = ((uint32_t)t.w / 4) * 8, off = (y / 4) * rowBytes, n = (rows / 4) * rowBytes;
        if (off + n > s_texBytes[id]) return true;
        memcpy(s_texCopy[id] + off, data, n);
        DumpTex(id, t.w, t.h, s_fmt[id], s_texCopy[id], s_texBytes[id]);
        return true;
    }
    bool Gpu::UploadNow(const Target &t, const void *data, uint32_t bytes, uint32_t) {
        DumpTex(t.descriptorId, t.w, t.h, t.descriptorId < 256 ? s_fmt[t.descriptorId] : 0, data, bytes);
        return true;
    }
    bool Gpu::UploadRowsNow(const Target &, const void *, uint32_t, uint32_t) { return true; }
    DkMemBlock Gpu::MakeBuffer(uint32_t size) {
        SimBlock *b = (SimBlock *)calloc(1, sizeof(SimBlock));
        b->cpu = calloc(1, size ? size : 1); b->size = size;
        return (DkMemBlock)b;
    }
    bool Gpu::MakeProgram(Program &p, const void *vs, uint32_t vsSize, const void *fs, uint32_t fsSize) {
        // Brume makes its programs in a fixed order in onBoot: 0 haze, 1 glass, 2 ui, 3 mesh, 4 icon, 5 box, 6 cubequad,
        // then (v74) 7 verre, the settings icons' glass (Assets::Load), 8 glassbg, 9 glasscube, (v99) 10 uilite, 11 uisurf;
        // Halcyon in its own order: progs.json tells view.html which shaders each number is
        if (s_progs < 16) {
            s_progFs[s_progs] = fs;
            s_vsName[s_progs] = vs ? ShaderName(vs, vsSize) : nullptr;
            s_fsName[s_progs] = fs ? ShaderName(fs, fsSize) : nullptr;
            s_progMesh[s_progs] = s_vsName[s_progs] ? !strcmp(s_vsName[s_progs], "mesh_vsh") : (s_progs >= 3 && s_progs <= 5);
        }
        memset(&p.vs, 0, sizeof p.vs);
        uint32_t idx = (uint32_t)s_progs++;
        memcpy(&p.fs, &idx, sizeof idx);   // (the shader object only carries its number here)
        p.ok = true;
        WritePrograms();
        return true;
    }
    DkCmdBuf Gpu::Begin() { m_meshDrawn = false; return nullptr; }
    void Gpu::BindScreen() { Rec(kBindScreen, 0, 0, nullptr, 0); }
    void Gpu::BindTarget(Target &t) { const uint32_t wh[2] = { (uint32_t)t.w, (uint32_t)t.h }; Rec(kBindTarget, t.descriptorId, 0, wh, 8); }
    void Gpu::SetScissor(int x, int y, int w, int h) { const int32_t r[4] = { x, y, w, h }; Rec(kScissor, 0, 0, r, 16); }
    void Gpu::UseProgram(const Program &p) { g_simProgs++; uint32_t idx; memcpy(&idx, &p.fs, sizeof idx); s_prog = idx; m_prog = &p; Rec(kUseProgram, idx, 0, nullptr, 0); }
    void Gpu::SetUniforms(const void *data, uint32_t size) { Rec(kUniforms, 0, 0, data, size); }
    // the ids, then each one's generation (view.html: a new generation = fetch it again)
    void Gpu::BindTexture(const Target &t) { const uint32_t id[2] = { t.descriptorId, t.descriptorId < 256 ? s_texGen[t.descriptorId] : 0 }; Rec(kTextures, 1, 0, id, 8); }
    void Gpu::BindTextures(const Target *const *ts, int n, bool repeat) {
        uint32_t ids[16] = {};
        const int m = n < 8 ? n : 8;
        for (int i = 0; i < m; i++) { ids[i] = ts[i] ? ts[i]->descriptorId : 0; ids[m + i] = ids[i] < 256 ? s_texGen[ids[i]] : 0; }
        Rec(kTextures, (uint32_t)n, repeat ? 1 : 0, ids, (uint32_t)(8 * m));
    }
    void Gpu::Barrier() {}
    void Gpu::DrawFullscreen() { Rec(kFullscreen, 0, 0, nullptr, 0); }
    void Gpu::DrawCubeQuads() { Rec(kCubeQuads, 0, 0, nullptr, 0); }
    void Gpu::BeginUi() { Rec(kBeginUi, 0, 0, nullptr, 0); }
    void Gpu::DrawUi(const UiVtx *v, uint32_t count) {
        if (!count) return;
        Rec(kUi, count, 0, v, count * (uint32_t)sizeof(UiVtx));
        // (perf) the pixels each interface quad covers, by mode: what the GPU will shade (the console's « interface » time)
        for (uint32_t i = 0; i + 5 < count; i += 6) {
            float x0 = v[i].x, y0 = v[i].y, x1 = v[i + 2].x, y1 = v[i + 2].y;
            if (x0 > x1) { const float t = x0; x0 = x1; x1 = t; }
            if (y0 > y1) { const float t = y0; y0 = y1; y1 = t; }
            x0 = x0 < 0 ? 0 : x0; y0 = y0 < 0 ? 0 : y0; x1 = x1 > 1280 ? 1280 : x1; y1 = y1 > 720 ? 720 : y1;
            const int m = (int)(v[i].mode + 0.5f);
            if (x1 > x0 && y1 > y0 && m >= 0 && m < 40) { g_simFill[m] += (double)(x1 - x0) * (y1 - y0); g_simQuads[m]++; }
        }
    }
    void Gpu::BeginMesh() { m_meshDrawn = true; Rec(kBeginMesh, 0, 0, nullptr, 0); }
    void Gpu::SetMeshUniforms(const void *data, uint32_t size, uint32_t offset) {
        // (as Gpu.cpp: `size` bytes taken at data + offset, written at offset)
        if (offset < sizeof s_meshUbo) memcpy(s_meshUbo + offset, (const uint8_t *)data + offset, size < sizeof s_meshUbo - offset ? size : sizeof s_meshUbo - offset);
    }
    void Gpu::SetMeshState(bool cullBack, bool blend, bool frontCW) { Rec(kMeshState, (cullBack ? 1u : 0u) | (frontCW ? 2u : 0u), blend ? 1 : 0, nullptr, 0); }
    // A mesh drawn with mesh_vsh (the pebbles, the consoles, the boxes, Halcyon's 3D): its Mesh block and the hash of its
    // geometry (vertices 32 bytes each, u32 indices), the geometry itself written once to out/mesh<hash>.bin; the other
    // meshes only leave a mark (view.html counts them)
    void Gpu::DrawMesh(DkGpuAddr vtx, uint32_t vtxBytes, DkGpuAddr idx, uint32_t idxCount) {
        g_simMeshes++; g_simMeshIdx += (int)idxCount;
        if (s_prog >= 16 || !s_progMesh[s_prog] || !vtx || !idx || !g_simOut) { Rec(kMesh, 0, 0, nullptr, 0); return; }
        const void *v = (const void *)(uintptr_t)vtx, *ix = (const void *)(uintptr_t)idx;   // (in the sim a GPU address is the CPU pointer)
        const uint32_t ib = idxCount * 4;
        uint64_t h = Fnv(Fnv(14695981039346656037ull, v, vtxBytes), ix, ib);
        h ^= (uint64_t)vtxBytes << 32 ^ idxCount;
        bool known = false;
        for (int i = 0; i < s_meshDoneN && !known; i++) known = s_meshDone[i] == h;
        if (!known) {
            char name[64]; snprintf(name, sizeof name, "mesh%016llx.bin", (unsigned long long)h);
            const uint32_t hd[4] = { vtxBytes, idxCount, 0, 0 };
            WriteAtomic(name, hd, 16, v, vtxBytes, ix, ib);
            if (s_meshDoneN < 512) s_meshDone[s_meshDoneN++] = h; else s_meshDoneN = 0;
        }
        uint8_t rec[sizeof s_meshUbo + 8];
        memcpy(rec, s_meshUbo, sizeof s_meshUbo);
        memcpy(rec + sizeof s_meshUbo, &h, 8);
        Rec(kMeshRef, vtxBytes, idxCount, rec, sizeof rec);
    }
    void Gpu::BeginOverlay() { Rec(kBeginOverlay, 0, 0, nullptr, 0); }
    void Gpu::EndOverlay() { Rec(kEndOverlay, 0, 0, nullptr, 0); }
    bool Gpu::Probe(const char *) { return false; }
    void Gpu::End() {}
    void Gpu::Mark(int) {}
    void Gpu::MarkConsole(int) {}
} // namespace brume
