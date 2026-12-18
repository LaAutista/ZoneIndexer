#include <cassert>
#include <cstring>
#include "../native/technician/stash.hpp"

int main() {
    constexpr unsigned long long store = 0x100000, first = store + 0x4db070, next = 0xc00000;
    unsigned live = 0x38000807;
    auto read = [&](unsigned long long at, void* out, unsigned size) {
        if (at == first && size == sizeof(next)) std::memcpy(out, &next, size);
        else if ((at == next + 0x18 + 7 * 0x1d0 || at == first + 0x18) && size == sizeof(live))
            std::memcpy(out, &live, size);
        else return false;
        return true;
    };
    auto id = [&](unsigned candidate) { return personalStashRecord(candidate, reinterpret_cast<void*>(store), read); };
    assert(id(live) == live);
    assert(!id(0) && !id(0x40000000) && !id(0x38000000));
    assert(!id(0x38001007) && !id(0x38020000) && !id(0x38000808));
    assert(!personalStashRecord(live, nullptr, read));
    live = 0x38000000;
    assert(id(live) == live && !id(0x38000807));
}
