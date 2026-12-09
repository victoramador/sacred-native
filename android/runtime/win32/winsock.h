#pragma once
#include "../process/control.h"
#include "../process/loader.h"
#include <map>
#include <mutex>

namespace sacred {
// WS2_32 (Sacred.exe) and WSOCK32 (tincat2.dll) ordinals over POSIX sockets. Guest SOCKET values map to host
// descriptors; blocking calls release the execution baton while they wait.
class Winsock {
public:
    Winsock(Control& control, const Loader& loader) : control_(control), loader_(loader) {}
    ~Winsock();
    void bind();
#ifdef SACRED_MOBILE_INPUT
    // Inspect the client's existing TCP sockets. The address is packed most-significant octet first.
    bool has_connected_ipv4_peer(uint32_t address, uint16_t port);
#endif
    std::function<void(uint16_t)> on_listen;
    std::function<void(uint16_t)> on_listener_closed;
    // Optional IPv4 address in network byte order for a guest local-host lookup.
    std::function<uint32_t(uint32_t source_pc)> local_host_ipv4;

private:
    Control& control_;
    const Loader& loader_;
    std::mutex sockets_mutex_;
    std::map<uint32_t, int> sockets_;
    std::map<uint32_t, uint16_t> listeners_;
    uint32_t next_socket_ = 0x100;
    uint32_t hostent_ = 0, ntoa_ = 0;
    int host(uint32_t socket);
    uint32_t fail(int error);
    template <class F> auto blocking(F f) -> decltype(f());
};
}
