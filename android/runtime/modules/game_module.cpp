#include "generated.h"
#include <stdexcept>
#ifdef SACRED_GAME_MODULE_DYNAMIC
#include <dlfcn.h>
#include <memory>
#ifdef __ANDROID__
#include <android/dlext.h>
#include <fcntl.h>
#include <filesystem>
#include <sys/stat.h>
#include <unistd.h>
#endif
#endif

namespace sacred {
namespace {
const SacredGameModule& validate_module(const SacredGameModule* module, const std::string& guest_sha256, bool client) {
#ifdef SACRED_QA
    const uint32_t qa = 1;
#else
    const uint32_t qa = 0;
#endif
    if (!module || module->abi != SACRED_GAME_MODULE_ABI) {
        throw std::runtime_error("the game module was built for another runtime version: rebuild it");
    }

    if (module->qa != qa) {
        throw std::runtime_error("the game module's QA setting differs from the runtime's: rebuild it");
    }

    if (!module->sacred_sha256 || (!guest_sha256.empty() && guest_sha256 != module->sacred_sha256)) {
        throw std::runtime_error(client ? "the game module was generated from another Sacred.exe: rebuild it"
                                        : "the server module was generated from another GameServer.exe: rebuild it");
    }

    if (!module->tables || !module->table_count || (client && !module->resolution)) {
        throw std::runtime_error("the game module's dispatch or resolution table is missing: rebuild it");
    }

    return *module;
}

#ifdef SACRED_GAME_MODULE_DYNAMIC
#ifdef __ANDROID__
struct ReadOnlyHandle {
    const int fd;
    explicit ReadOnlyHandle(int fd) : fd(fd) {}
    ReadOnlyHandle(const ReadOnlyHandle&) = delete;
    ~ReadOnlyHandle() { if (fd >= 0) close(fd); }
};

std::filesystem::path android_module_path(const std::string& profile, const char* filename) {
    const std::filesystem::path directory(profile);
    if (!directory.is_absolute() || !directory.has_filename()) {
        throw std::runtime_error("the Android game module requires an absolute app profile directory");
    }
    return (directory.parent_path() / "game-modules" / filename).lexically_normal();
}

void* open_private_module(const std::filesystem::path& path) {
    ReadOnlyHandle folder(open(path.parent_path().c_str(), O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW));
    if (folder.fd < 0) throw std::runtime_error("no app-private game module directory");

    const auto name = path.filename();
    ReadOnlyHandle module(openat(folder.fd, name.c_str(), O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK));
    if (module.fd < 0) throw std::runtime_error("cannot open the app-private game module " + name.string());

    struct stat status {};
    if (fstat(module.fd, &status) != 0 || !S_ISREG(status.st_mode) || status.st_uid != getuid() ||
        status.st_nlink != 1 || (status.st_mode & (S_IWUSR | S_IWGRP | S_IWOTH)) || status.st_size == 0) {
        throw std::runtime_error("the Android game module must be a read-only regular file owned by the app");
    }

    // Load the same file that passed the checks. The module has an explicit DT_NEEDED for this Android bootstrap.
    android_dlextinfo extension{};
    extension.flags = ANDROID_DLEXT_USE_LIBRARY_FD;
    extension.library_fd = module.fd;
    return android_dlopen_ext(path.c_str(), RTLD_NOW | RTLD_LOCAL, &extension);
}
#endif

const SacredGameModule& load_dynamic(const std::string& path, const std::string& guest_sha256, bool client) {
    const char* name = client ? "sacred_game_module" : "sacred_server_module";
#ifdef __ANDROID__
    void* raw = open_private_module(path);
#else
    // Desktop resolves the module's runtime helpers against the executable.
    void* raw = dlopen(path.c_str(), RTLD_NOW | RTLD_LOCAL);
#endif
    if (!raw) {
        const char* error = dlerror();
        throw std::runtime_error("cannot load the game module " + path + (error ? ": " + std::string(error) : ""));
    }

    std::unique_ptr<void, decltype(&dlclose)> handle(raw, dlclose);
    using Entry = const SacredGameModule* (*)();
    auto entry = reinterpret_cast<Entry>(dlsym(raw, name));
    if (!entry) throw std::runtime_error(path + " is missing " + name);

    const auto& module = validate_module(entry(), guest_sha256, client);
    handle.release(); // Generated function pointers and the resolution table are used for the life of the runtime.
    return module;
}
#endif
}

const SacredGameModule& load_game_module(
    const std::string& path, const std::string& sacred_sha256, const std::string& profile) {
#if defined(SACRED_GAME_MODULE_DYNAMIC) && defined(__ANDROID__)
    const auto expected = android_module_path(profile, "libsacred_game.so");
    if (std::filesystem::path(path).lexically_normal() != expected) {
        throw std::runtime_error("give --game-module the absolute path of the imported app-private client module");
    }
    return load_dynamic(expected.string(), sacred_sha256, true);
#else
    (void)profile;
#ifdef SACRED_GAME_MODULE_DYNAMIC
    if (path.empty()) {
        throw std::runtime_error("no game module given (--game-module PATH; the launcher builds it)");
    }
    return load_dynamic(path, sacred_sha256, true);
#else
    if (!path.empty()) {
        throw std::runtime_error("this build has its game module linked in; --game-module is not used");
    }
    return validate_module(sacred_game_module(), sacred_sha256, true);
#endif
#endif
}

#if defined(SACRED_GAME_MODULE_DYNAMIC) && defined(__ANDROID__)
const SacredGameModule& load_server_module(const std::string& profile, const std::string& server_sha256) {
    return load_dynamic(android_module_path(profile, "libsacred_server_game.so").string(), server_sha256, false);
}
#endif

void register_generated(Control& control, const SacredGameModule& module) {
    for (unsigned t = 0; t < module.table_count; ++t) {
        const SacredGeneratedTable& table = module.tables[t];
        for (unsigned i = 0; i < *table.count; ++i) {
            control.entry(table.entries[i].address, table.entries[i].function, 3, table.tag);
        }
    }
}
}
