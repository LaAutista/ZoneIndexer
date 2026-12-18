// Worker activation must select the matching retail layout and the one supported UE4SS.
#include <cassert>
#include <cstring>
#include <initializer_list>
#include <memory>
using byte = unsigned char;
template<class T> static T field(const void* object, unsigned offset) {
    T value;
    std::memcpy(&value, static_cast<const byte*>(object) + offset, sizeof value);
    return value;
}
#include "../native/technician/retail.hpp"

static void image(byte* base, unsigned stamp, unsigned size, unsigned cv, const char (&id)[25]) {
    const unsigned header = 0x100;
    std::memcpy(base, "MZ", 2);
    std::memcpy(base+60, &header, 4);
    std::memcpy(base+header, "PE\0", 4);
    std::memcpy(base+header+8, &stamp, 4);
    std::memcpy(base+header+80, &size, 4);
    std::memcpy(base+cv, id, 24);
}

int main() {
    using namespace technician_retail;
    // Only touch the headers and CodeView records.
    std::unique_ptr<byte[]> exe(new byte[0xb95c000]), ue4ss(new byte[0x13c0000]);
    byte* game=exe.get();
    byte* loader=ue4ss.get();
    image(loader,0x6acf3f1e,0x13c0000,0x111fb60,"RSDS\x8d\x17\xad\x21\x39\x46\x0e\x47\x97\x1e\xf1\x15\xb4\x92\x48\x54\x16\0\0\0");
    image(game,0x2b1aeebf,0xb954000,0x9c1a6f0,"RSDS\xf1\x08\x77\xd7\xdf\x01\x9b\x62\x4c\x4c\x44\x20\x50\x44\x42\x2e\1\0\0\0");
    assert(select(game,loader)==&steam26123434);
    assert(!select(nullptr,loader) && !select(game,nullptr));
    game[0x9c1a6f0+4]^=1;
    assert(!select(game,loader));
    image(game,0xb3c6c8b4,0xb95c000,0x9c21a70,"RSDS\x88\x00\xf5\xd3\x45\xdc\x47\xf6\x4c\x4c\x44\x20\x50\x44\x42\x2e\1\0\0\0");
    assert(select(game,loader)==&steam27328483);
    assert(steam27328483.storageManager==0xa2cf668 && steam26123434.storageManager==0xa2c85f8);
    assert(steam27328483.uiManager==0xa2cf6b0 && steam27328483.store==0x260745a);
    assert(steam27328483.createStash==0x6baf8e0 && steam27328483.destroyContainer==0x826078);
    for (const unsigned offset : {0u,0x100u,0x108u,0x150u,0x9c21a74u,0x9c21a84u}) {
        game[offset]^=1;
        assert(!select(game,loader));
        game[offset]^=1;
    }
    loader[0x111fb64]^=1;
    assert(!select(game,loader));
}
