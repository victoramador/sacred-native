#include "generated.h"
#include "android_server_window.h"
#include "../process/control.h"
#include "../win32/menu.h"
#include "../win32/registry.h"
#include "../win32/startup.h"
#include "../win32/winsock.h"
#include "../../platform/net_socket.h"
#include <algorithm>
#include <android/log.h>
#include <arpa/inet.h>
#include <atomic>
#include <jni.h>
#include <unistd.h>

namespace {
const sacred::ModuleSpec server_executable{"gameserver.exe", sacred::layout::exe,
    "8af79b0236388df47848cb98605596c00a52269ed4806094943c8aa3a00e214e"};
std::atomic<uint16_t> listening_port{0};
std::atomic<bool> server_ready{false};

uint32_t broadcast_source_ipv4() {
    const int fd = sacred::socket_open(AF_INET, SOCK_DGRAM);
    if (fd < 0) {
        return 0;
    }

    const int enable_broadcast = 1;
    sockaddr_in broadcast{};
    broadcast.sin_family = AF_INET;
    broadcast.sin_port = htons(2005);
    broadcast.sin_addr.s_addr = htonl(INADDR_BROADCAST);
    sockaddr_in source{};
    socklen_t size = sizeof source;
    // Connecting a datagram socket selects the same route as the guest's LAN announcement.
    const bool routed = ::setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &enable_broadcast, sizeof enable_broadcast) == 0 &&
                        ::connect(fd, reinterpret_cast<const sockaddr*>(&broadcast), sizeof broadcast) == 0 &&
                        ::getsockname(fd, reinterpret_cast<sockaddr*>(&source), &size) == 0;
    ::close(fd);

    const uint32_t address = ntohl(source.sin_addr.s_addr);
    if (!routed || address == INADDR_ANY || (address >> 24) == 127) {
        return 0;
    }
    return source.sin_addr.s_addr;
}

std::string java_string(JNIEnv* env, jstring value) {
    const char* text = env->GetStringUTFChars(value, nullptr);
    if (!text) {
        throw std::runtime_error("Cannot read the server's directory");
    }
    std::string result(text);
    env->ReleaseStringUTFChars(value, text);
    return result;
}

int serve(const std::string& assets, const std::string& profile) {
    using namespace sacred;
    Memory memory;
    Loader loader(memory);
    loader.map_file(assets + "/GameServer.exe", server_executable);
    loader.map_file(assets + "/tincat2.dll", sacred_modules.back());
    loader.enable_native_catalog();
    loader.bind();
    Thread thread(memory, 1, loader.tls_templates());
    Control control(memory, thread);
    for (const auto& module : loader.modules()) {
        control.module(module.name, module.base, module.image_size);
    }

#ifdef SACRED_GAME_MODULE_DYNAMIC
    const auto& generated = load_server_module(profile, server_executable.sha256);
    register_generated(control, generated);
#else
    const auto& generated = *sacred_server_module();
    if (server_executable.sha256 != generated.sacred_sha256) {
        throw GuestFault("The server code belongs to another GameServer.exe");
    }
    for (unsigned index = 0; index < generated.table_count; ++index) {
        const auto& table = generated.tables[index];
        for (unsigned row = 0; row < *table.count; ++row) {
            control.entry(table.entries[row].address, table.entries[row].function, 3, table.tag);
        }
    }
#endif

    StartupEnvironment environment;
    environment.assets = assets;
    environment.profile = profile;
    auto executable = assets + "/GameServer.exe";
    std::replace(executable.begin(), executable.end(), '/', '\\');
    environment.command_line = "\"Z:" + executable + "\" quiet";
    Startup startup(control, loader, std::move(environment));
    startup.bind();
    Registry registry(control, loader);
    registry.bind();
    Winsock network(control, loader);
    network.on_listen = [](uint16_t port) {
        listening_port = port;
        __android_log_print(ANDROID_LOG_INFO, "SacredServer", "TCP listening on %u", unsigned(port));
    };
    network.local_host_ipv4 = [address = broadcast_source_ipv4()](uint32_t source_pc) {
        // GameServer initializes the IPv4 address embedded in LAN announcements at these two lookups.
        return source_pc == 0x0049569f || source_pc == 0x004956f0 ? address : 0u;
    };
    network.bind();
    ServerWindow windows(control, loader);
    windows.on_ready = [] {
        server_ready = true;
        __android_log_print(ANDROID_LOG_INFO, "SacredServer", "Server map initialized");
    };
    windows.bind();
    Menu resources(control, loader, profile, nullptr, &startup);
    resources.bind_version();
    resources.bind_format();
    struct ThreadTeardown {
        Startup& startup;
        ~ThreadTeardown() { startup.shutdown_threads(); }
    } shutdown{startup};

    const Signature dll_entry{Convention::Stdcall, ReturnChannel::Eax, {{4}, {4}, {4}}, ""};
    const uint32_t entry = loader.initialize(thread, [&](const InitCall& call) {
        return control.invoke(call.target, dll_entry, {call.instance, call.reason, call.reserved}).integer != 0;
    });
    control.cpu.fpu_cw = 0x027f;
    x86_set_eflags(&control.cpu, 0x246);
    Control::enable_direct_calls(true);
    __android_log_print(ANDROID_LOG_INFO, "SacredServer", "CRT entry %08x", entry);
    control.invoke(entry, {Convention::Stdcall, ReturnChannel::Void, {}, ""}, {});
    return 0;
}
}

extern "C" JNIEXPORT jint JNICALL
Java_dev_sacredgold_android_HostService_runServer(JNIEnv* env, jclass, jstring assets, jstring profile) {
    listening_port = 0;
    server_ready = false;
    try {
        return serve(java_string(env, assets), java_string(env, profile));
    } catch (const sacred::ProcessExit& exit) {
        __android_log_print(ANDROID_LOG_INFO, "SacredServer", "Process exit %u", exit.code);
        return static_cast<jint>(exit.code);
    } catch (const std::exception& error) {
        __android_log_print(ANDROID_LOG_ERROR, "SacredServer", "%s", error.what());
        return 1;
    }
}

extern "C" JNIEXPORT jint JNICALL
Java_dev_sacredgold_android_HostService_serverPort(JNIEnv*, jclass) {
    return server_ready.load() ? listening_port.load() : 0;
}
